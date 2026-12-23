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

local RaidConfig = require(ReplicatedStorage.Shared.RaidConfig)
local Simulation = require(ReplicatedStorage.Shared.Simulation)

local Events = require(ReplicatedStorage.Shared.Events)
local EventBus = require(ReplicatedStorage.SystemsShared.EventBus)
local guard = IdempotentGuard.new("BattleService")

export type TroopEntry = { UnitEnum: number, TroopCount: number, TroopLevel: number }

export type BuildingEntry = {
	BuildingId: string,
	Gridx: number,
	Gridz: number,
	BuildingEnum: number,
	BuildingLevel: number,
	EndTime: number,
	LastCollectedTime: number,
}

export type MatchData = {
	State: Simulation.State, -- ฐาน ณ ตอนที่ส่งให้ client เจ้าของย้ายตึกทีหลังไม่มีผล
	Troops: { [number]: TroopEntry }, -- key = UnitEnum, TroopCount = ที่ยังไม่ได้วาง
	Deployments: { Simulation.Deployment },
	NotBefore: number, -- เริ่มก่อนเวลานี้ไม่ได้ = ตอนที่ raid ก่อนหน้าจบตามเวลาในเกม
	StartTime: number?, -- os.clock ตอนวางทหารตัวแรก
	EndTick: number?, -- nil = ยังรบอยู่
	IsPractice: boolean, -- ซ้อมกับฐานตัวเอง ไม่มีรางวัลและไม่เสียทหาร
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
	self._PlayerDataService = nil
	self._TroopService = nil
	return self
end

-- ต่อคิวจาก raid ก่อนหน้า: EARLY_SECONDS จึงใช้ได้ครั้งเดียว ไม่ใช่ได้ฟรีทุก raid แล้วยิงรัวๆ เอารางวัล
local function startTime(match: MatchData): number
	return match.StartTime or math.max(os.clock(), match.NotBefore)
end

-- tick มากสุดที่ client เล่นไปถึงได้จริง ณ ตอนนี้ (กันเร่งแมตช์ 20 วินาทีให้จบทันที)
-- ponytail: เช็คแค่ฝั่งเร็วเกิน; ฝั่งช้าแยกไม่ออกจากเครื่องที่ fps ต่ำ ถ้ามีคนหยุดเวลาคิดค่อยเพิ่มเส้นตาย
local function latestTick(match: MatchData): number
	local elapsed = os.clock() - startTime(match)
	return math.clamp((elapsed + CONFIG.EARLY_SECONDS) * Simulation.TICKS_PER_SECOND // 1, 0, Simulation.MATCH_TICKS)
end

local function lastDeployTick(match: MatchData): number
	local last = match.Deployments[#match.Deployments]
	return if last then last.Tick else 0
end

function BattleService:RegisterMatch(
	player: Player,
	buildings: { BuildingEntry },
	troops: { TroopEntry },
	isPractice: boolean
)
	local buildingStates: { Simulation.BuildingState } = {}
	for _, entry in buildings do
		-- nil = ตึกที่ยังสร้างไม่เสร็จ ฝั่ง client ก็ข้ามเหมือนกัน
		local building = Simulation.RegisterBuilding(
			entry.BuildingId,
			entry.Gridx,
			entry.Gridz,
			entry.BuildingEnum,
			entry.BuildingLevel,
			entry.EndTime,
			entry.LastCollectedTime
		)
		if building then
			table.insert(buildingStates, building)
		end
	end

	local state = Simulation.NewState(buildingStates)
	local troopsByEnum: { [number]: TroopEntry } = {}
	local total = 0
	for _, troop in troops do
		troopsByEnum[troop.UnitEnum] = table.clone(troop)
		total += troop.TroopCount
	end
	state.TroopsLeft = total

	self._PlayerInmatch[player] = {
		State = state,
		Troops = troopsByEnum,
		Deployments = {},
		NotBefore = self._raidFreeAt[player] or 0,
		IsPractice = isPractice,
	}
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
	if tick < lastDeployTick(match) or tick > latestTick(match) then
		warn(`[BattleService] {player.Name} deployed at impossible tick {tick}`)
		return
	end

	if not match.IsPractice and not self._TroopService:Use(player, unitEnum) then
		warn(`[BattleService] {player.Name} no longer owns unit {unitEnum}`)
		return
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

-- เล่นซ้ำทั้งแมตช์ โดยแบ่งทำหลายเฟรม server จะได้ไม่ค้าง
local function replay(match: MatchData, endTick: number): Simulation.Result
	local frameStart = os.clock()
	return Simulation.runMathc(match.State, match.Deployments, endTick, function()
		if os.clock() - frameStart >= CONFIG.REPLAY_BUDGET then
			task.wait()
			frameStart = os.clock()
		end
	end)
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
	self._raidFreeAt[player] = startTime(match) + endTick / Simulation.TICKS_PER_SECOND

	local result = replay(match, endTick)
	match.Result = result
	print(
		`[BattleService] {player.Name} raid: {result.Stars} stars, {result.DestroyedPercent}% destroyed, {result.Reason} at tick {match.State.Tick}, {#match.Deployments} troops`
	)
	if not match.IsPractice then
		self:_payLoot(player, result.Stars)
	end
end

function BattleService:_payLoot(player: Player, stars: number)
	if stars <= 0 then
		return
	end
	for _, loot in RaidConfig.LOOT_PER_STAR do
		-- replay ใช้หลายเฟรม ผู้เล่นอาจออกไปแล้ว
		if not self._PlayerDataService:Increment(player, loot.Resource, loot.Amount * stars) then
			warn(`[BattleService] could not pay {player.Name} raid loot: {loot.Amount * stars} {loot.Resource}`)
		end
	end
end

function BattleService:Init()
	if not guard:MarkInitialized() then
		return
	end

	self._PlayerDataService = ServiceLocator:Get("PlayerDataService")
	if not self._PlayerDataService then
		warn("[BattleService] ❌ ERROR: PlayerDataService not found in ServiceLocator")
		return
	end
	self._TroopService = ServiceLocator:Get("TroopService")
end

function BattleService:Start()
	if not guard:MarkStarted() then
		return
	end

	-- ใช้ข้อมูลก้อนเดียวกับที่ส่งให้ client → สองฝั่งเริ่มจากฐานเดียวกันแน่นอน
	EventBus:On(Events.S2C_FOUND_RAID_TARGET, function(data)
		self:RegisterMatch(data.Player, data.Buildings, data.Troops, data.IsPractice)
	end)

	EventBus:On(Events.LOCAL_PLAYER_DEPLOY_TROOP, function(data)
		self:DeployTroop(data.Player, data.UnitEnum, data.Gridx, data.Gridz, data.Tick)
	end)

	EventBus:On(Events.LOCAL_PLAYER_RAID_END, function(data)
		self:EndRaid(data.Player, data.Tick)
	end)

	Players.PlayerRemoving:Connect(function(player: Player)
		self._PlayerInmatch[player] = nil
		self._raidFreeAt[player] = nil
	end)
end

return BattleService
