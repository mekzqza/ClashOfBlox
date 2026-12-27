--!strict
--[[
    บันทึกการรบฝั่ง server: ฐานตอนที่เจอ + ทหารที่วางทีละตัว
    client บอกแค่ "วางตัวไหน ช่องไหน tick ไหน" ไม่ได้ส่งผลการรบมา → server เล่นซ้ำเพื่อหาผลเองได้
]]

local Players = game:GetService("Players")
local ServerScriptService = game:GetService("ServerScriptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local IdempotentGuard = require(ServerScriptService.Utils.IdempotentGuard)
local ServiceLocator = require(ServerScriptService.Utils.ServiceLocator)

local GameEnum = require(ReplicatedStorage.Shared.GameEnum)
local Kit = require(ReplicatedStorage.Shared.Kit)
local PlayerLevel = require(ReplicatedStorage.Shared.PlayerLevel)
local RaidConfig = require(ReplicatedStorage.Shared.RaidConfig)
local Simulation = require(ReplicatedStorage.Shared.Simulation)
local SkillConfig = require(ReplicatedStorage.Shared.SkillConfig)

local Events = require(ReplicatedStorage.Shared.Events)
local EventBus = require(ReplicatedStorage.SystemsShared.EventBus)
local guard = IdempotentGuard.new("BattleService")

export type TroopEntry = { UnitEnum: number, TroopCount: number, TroopLevel: number }

-- รูปแบบเดียวกับในเซฟ: { Gridx, Gridz, BuildingEnum, BuildingLevel, EndTime, LastCollectedTime }
export type BuildingRecord = { number }

export type MatchData = {
	Buildings: { [string]: BuildingRecord }, -- ฐานตอนเริ่ม ไว้เล่นย้อนหลัง (State เปลี่ยนไประหว่างรบ)
	Guards: { Simulation.Guard },
	Kits: Kit.Kits, -- ไอเทมและสกิลของคนตี ณ ตอนที่เจอฐานนี้
	TroopCount: number, -- ทั้งกองทัพ รวมที่ไม่ได้วาง
	State: Simulation.State, -- ฐาน ณ ตอนที่ส่งให้ client เจ้าของย้ายตึกทีหลังไม่มีผล
	Troops: { [number]: TroopEntry }, -- key = UnitEnum, TroopCount = ที่ยังไม่ได้วาง
	Deployments: { Simulation.Deployment },
	NotBefore: number, -- เริ่มก่อนเวลานี้ไม่ได้ = ตอนที่ raid ก่อนหน้าจบตามเวลาในเกม
	StartTime: number?, -- os.clock ตอนวางทหารตัวแรก
	EndTick: number?, -- nil = ยังรบอยู่
	Target: RaidConfig.Target,
	Result: Simulation.Result?, -- ผลที่ server คิดเอง; nil = ยังคิดไม่เสร็จ
}

local CONFIG = {
	-- เน็ตกระตุกตอนวางตัวแรกทำให้ตัวถัดๆ ไปดูเหมือนมาก่อนเวลา ปรับขึ้นถ้าผู้เล่นปกติโดนปฏิเสธ
	EARLY_SECONDS = 3,
	REPLAY_BUDGET = 0.004, -- วินาทีต่อเฟรมที่ยอมให้การเล่นซ้ำใช้
}

local BattleService = {}
BattleService.__index = BattleService
function BattleService.new()
	local self = setmetatable({}, BattleService)
	self._PlayerInmatch = {} :: { [Player]: MatchData }
	self._raidFreeAt = {} :: { [Player]: number }

	-- Dependencies
	self._ResourceService = nil
	self._TroopService = nil
	self._KitService = nil
	self._ExperienceService = nil
	self._PlayerDataService = nil
	self._TrophyService = nil
	self._WarService = nil
	return self
end

-- ต่อคิวจาก raid ก่อนหน้า: EARLY_SECONDS จึงใช้ได้ครั้งเดียว ไม่ใช่ได้ฟรีทุก raid แล้วยิงรัวๆ เอารางวัล
local function startTime(match: MatchData): number
	return match.StartTime or math.max(os.clock(), match.NotBefore)
end

-- tick มากสุดที่ client เล่นไปถึงได้จริง ณ ตอนนี้ (กันเร่งแมตช์ทั้งนาทีให้จบทันที)
-- ponytail: เช็คแค่ฝั่งเร็วเกิน; ฝั่งช้าแยกไม่ออกจากเครื่องที่ fps ต่ำ ถ้ามีคนหยุดเวลาคิดค่อยเพิ่มเส้นตาย
local function latestTick(match: MatchData): number
	local elapsed = os.clock() - startTime(match)
	return math.clamp((elapsed + CONFIG.EARLY_SECONDS) * Simulation.TICKS_PER_SECOND // 1, 0, Simulation.MATCH_TICKS)
end

local function lastDeployTick(match: MatchData): number
	local last = match.Deployments[#match.Deployments]
	return if last then last.Tick else 0
end

local function isPossible(match: MatchData, tick: number): boolean
	return tick >= lastDeployTick(match) and tick <= latestTick(match)
end

function BattleService:RegisterMatch(
	player: Player,
	buildings: { [string]: BuildingRecord },
	troops: { TroopEntry },
	target: RaidConfig.Target,
	guards: { Simulation.Guard },
	kits: Kit.Kits
)
	self:_abandon(player)
	local state = Simulation.Load(buildings, guards, kits)
	if target.UserId == RaidConfig.COMPUTER then
		Simulation.CloseInside(state)
	end
	local troopsByEnum: { [number]: TroopEntry } = {}
	local total = 0
	for _, troop in troops do
		troopsByEnum[troop.UnitEnum] = table.clone(troop)
		total += troop.TroopCount
	end
	state.TroopsLeft = total

	self._PlayerInmatch[player] = {
		Buildings = buildings,
		Guards = guards,
		Kits = kits,
		TroopCount = total,
		State = state,
		Troops = troopsByEnum,
		Deployments = {},
		NotBefore = self._raidFreeAt[player] or 0,
		Target = target,
	}
end

function BattleService:IsRaiding(player: Player): boolean
	local match: MatchData? = self._PlayerInmatch[player]
	return match ~= nil and not match.EndTick
end

-- ทิ้งการตีในสงครามไปกลางคัน = เสียสิทธิ์ครั้งนั้น (raid ธรรมดาหักถ้วยไว้ตั้งแต่เริ่มแล้ว)
function BattleService:_abandon(player: Player)
	local match: MatchData? = self._PlayerInmatch[player]
	self._PlayerInmatch[player] = nil
	if match and match.Target.War and match.StartTime and not match.EndTick then
		self._WarService:Report(player, match.Target, 0, 0)
	end
end

-- ยังไม่เช็คว่าช่องว่างไหม: ช่องของตึกที่พังไปแล้ววางได้ ซึ่งจะรู้ก็ตอนเล่นซ้ำถึง tick นั้น
function BattleService:DeployTroop(player: Player, unitEnum: number, gridx: number, gridz: number, tick: number)
	local match: MatchData? = self._PlayerInmatch[player]
	if not match or match.EndTick then
		warn(`[BattleService] {player.Name} deployed a troop outside a raid`)
		return
	end

	local troop = match.Troops[unitEnum]
	if not troop or troop.TroopCount <= 0 then
		warn(`[BattleService] {player.Name} has no unit {unitEnum} left to deploy`)
		return
	end
	if not isPossible(match, tick) then
		warn(`[BattleService] {player.Name} deployed at impossible tick {tick}`)
		return
	end

	if not self._TroopService:Use(player, unitEnum) then
		warn(`[BattleService] {player.Name} no longer owns unit {unitEnum}`)
		return
	end

	if not match.StartTime then
		self:_begin(player, match.Target)
	end
	match.StartTime = startTime(match)
	troop.TroopCount -= 1
	table.insert(match.Deployments, {
		Tick = tick,
		UnitEnum = unitEnum,
		UnitLevel = troop.TroopLevel,
		Position = { GridX = gridx, GridZ = gridz },
	})
end

-- ฮีโร่ที่วางไปแล้วใช้สกิลที่พกมา ครั้งเดียวต่อ raid (ยังยืนอยู่ไหม รู้ตอนเล่นซ้ำ)
function BattleService:UseSkill(player: Player, name: string, tick: number)
	local match: MatchData? = self._PlayerInmatch[player]
	local caster = SkillConfig.CasterOf(name)
	local kit = if match and caster then match.Kits[caster] else nil
	if not match or not kit or match.EndTick or not isPossible(match, tick) then
		warn(`[BattleService] {player.Name} can't use a skill now`)
		return
	end
	local isCarried, isDeployed = false, false
	for _, skill in kit.Skills do
		isCarried = isCarried or skill.Name == name
	end
	for _, deployment in match.Deployments do
		if deployment.Skill == name then
			return
		end
		isDeployed = isDeployed or deployment.UnitEnum == GameEnum:GetUnitTypeIdByName(caster :: string)
	end
	if isCarried and isDeployed then
		table.insert(match.Deployments, { Tick = tick, Skill = name } :: any)
	end
end

-- ทหารตัวแรกลงสนาม: ถอยไม่ได้แล้ว
function BattleService:_begin(player: Player, target: RaidConfig.Target)
	if target.War or target.UserId == RaidConfig.COMPUTER then
		return -- ไม่มีถ้วยเดิมพัน และไม่เสียโล่ตัวเอง
	end
	local data = self._PlayerDataService
	-- หักถ้วยเดิมพันตั้งแต่เริ่ม ชนะค่อยคืน: ออกจากเกมกลางคันจึงเท่ากับแพ้
	data:Increment(player, "Trophies", -target.Lose)
	data:Set(player, "ShieldUntil", 0) -- ไปตีคนอื่น = ทิ้งโล่ตัวเอง

	if target.RevengeId then
		local log: { any } = table.clone((data:Get(player, "RaidLog") or {}) :: any)
		for index, entry in log do
			if entry.Id == target.RevengeId then
				log[index] = table.clone(entry)
				log[index].IsAvenged = true
			end
		end
		data:Set(player, "RaidLog", log :: any)
	end
end

-- เล่นซ้ำทั้งแมตช์ โดยแบ่งทำหลายเฟรม server จะได้ไม่ค้าง
-- คนตีออกจากเกมก่อนเสร็จ: คิดที่เหลือให้จบเดี๋ยวนั้น รางวัลจะได้ทันลงเซฟก่อนมันปิด
local function replay(player: Player, match: MatchData, endTick: number): Simulation.Result
	local thread = coroutine.running()
	local isPaused, isLeaving = false, false
	local function wake()
		if isPaused then
			isPaused = false
			task.spawn(thread)
		end
	end
	local closing = EventBus:On(Events.LOCAL_SAVE_CLOSING, function(who: Player)
		if who == player then
			isLeaving = true
			wake()
		end
	end)

	local frameStart = os.clock()
	local result = Simulation.runMathc(match.State, match.Deployments, endTick, function()
		if not isLeaving and os.clock() - frameStart >= CONFIG.REPLAY_BUDGET then
			isPaused = true
			task.delay(0, wake)
			coroutine.yield()
			frameStart = os.clock()
		end
	end)
	closing:Disconnect()
	return result
end

function BattleService:EndRaid(player: Player, tick: number)
	local match: MatchData? = self._PlayerInmatch[player]
	if not match or match.EndTick then
		return
	end
	if #match.Deployments == 0 then
		self._PlayerInmatch[player] = nil -- แค่ดูฐานแล้วออก
		return
	end

	local endTick = math.clamp(tick, lastDeployTick(match), latestTick(match))
	match.EndTick = endTick
	self._TroopService:Sync(player)
	self._PlayerDataService:Increment(player, "Raids", 1)
	self._raidFreeAt[player] = startTime(match) + endTick / Simulation.TICKS_PER_SECOND

	local result = replay(player, match, endTick)
	match.Result = result
	print(
		`[BattleService] {player.Name} raid: {result.Stars} stars, {result.DestroyedPercent}% destroyed, {result.Reason} at tick {match.State.Tick}, {#match.Deployments} troops`
	)
	self:_settle(player, match, match.Target, result)
end

function BattleService:_settle(player: Player, match: MatchData, target: RaidConfig.Target, result: Simulation.Result)
	self._ExperienceService:Add(player, result.Stars * PlayerLevel.XP_PER_STAR)
	if target.War then
		self._WarService:Report(player, target, result.Stars, result.DestroyedPercent)
		return
	end
	local reward: RaidConfig.Reward = RaidConfig.Reward(target, result)
	self:PayLoot(player, reward.Total :: any)
	self._KitService:Reward(player, reward)
	if target.UserId == RaidConfig.COMPUTER then
		return -- ถ้วยไม่เปลี่ยน และไม่มีเจ้าของฐานให้แจ้ง
	end
	if result.Stars > 0 then
		self._PlayerDataService:Increment(player, "Trophies", target.Lose + reward.Trophies)
	end
	local trophies: number? = self._PlayerDataService:Get(player, "Trophies")
	if trophies then -- nil = เซฟปิดไประหว่างคิดผล
		self._TrophyService:Submit(player.UserId, trophies)
	end

	-- ฝั่งคนโดนตี: ถ้วยที่คนหนึ่งได้คืออีกคนเสีย
	self._TrophyService:Submit(target.UserId, math.max(target.Trophies - reward.Trophies, 0))
	local loot = {}
	for _, buildingId in result.Destroyed do
		loot[buildingId] = target.Loot[buildingId]
	end
	task.spawn(function()
		local isSent = self._PlayerDataService:SendMail(target.UserId, {
			Kind = "Raid",
			Time = os.time(),
			UserId = player.UserId,
			Name = player.Name,
			Stars = result.Stars,
			Percent = result.DestroyedPercent,
			Loot = loot,
			Trophies = -reward.Trophies,
			-- ทุกอย่างที่ Simulation.runMathc ต้องใช้เพื่อให้ได้การรบเดิม
			Replay = {
				Version = Simulation.VERSION,
				Buildings = match.Buildings,
				Guards = match.Guards,
				Kits = match.Kits,
				Deployments = match.Deployments,
				EndTick = match.EndTick,
				TroopCount = match.TroopCount,
			},
		})
		if not isSent then
			warn(`[BattleService] could not tell {target.UserId} about the raid of {player.Name}`)
		end
	end)
end

function BattleService:PayLoot(player: Player, loot: { [string]: number })
	local isFull = false
	for resource, amount in loot do
		isFull = self._ResourceService:Add(player, resource, amount) < amount or isFull
	end
	if isFull then
		EventBus:Emit(Events.S2C_NOTICE, { Player = player, Text = "Storage full, some loot was left behind" })
	end
end

function BattleService:Init()
	if not guard:MarkInitialized() then
		return
	end

	self._ResourceService = ServiceLocator:Get("ResourceService")
	self._TroopService = ServiceLocator:Get("TroopService")
	self._KitService = ServiceLocator:Get("KitService")
	self._ExperienceService = ServiceLocator:Get("ExperienceService")
	self._PlayerDataService = ServiceLocator:Get("PlayerDataService")
	self._TrophyService = ServiceLocator:Get("TrophyService")
	self._WarService = ServiceLocator:Get("WarService")
end

function BattleService:Start()
	if not guard:MarkStarted() then
		return
	end

	-- ใช้ข้อมูลก้อนเดียวกับที่ส่งให้ client → สองฝั่งเริ่มจากฐานเดียวกันแน่นอน
	EventBus:On(Events.S2C_FOUND_RAID_TARGET, function(data)
		self:RegisterMatch(data.Player, data.Buildings, data.Troops, data.Target, data.Guards, data.Kits)
	end)

	EventBus:On(Events.C2S_DEPLOY_TROOP, function(data)
		self:DeployTroop(data.Player, data.UnitEnum, data.Gridx, data.Gridz, data.Tick)
	end)

	EventBus:On(Events.C2S_USE_SKILL, function(data)
		self:UseSkill(data.Player, data.Skill, data.Tick)
	end)

	EventBus:On(Events.C2S_RAID_ENDED, function(data)
		self:EndRaid(data.Player, data.Tick)
	end)

	Players.PlayerRemoving:Connect(function(player: Player)
		self:_abandon(player)
		self._raidFreeAt[player] = nil
	end)
end

return BattleService
