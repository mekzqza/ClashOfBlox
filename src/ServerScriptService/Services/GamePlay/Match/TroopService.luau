--!strict
--[[
    กองทัพของผู้เล่น: ฝึกทีละตัวต่อคิวกัน และอัปเกรดทีละชนิด เก็บแค่ว่าแต่ละอย่างเสร็จเมื่อไหร่
    ไม่มีตัวจับเวลา: เลย DoneAt แล้ว = เสร็จ จึงเดินต่อได้แม้เจ้าของออฟไลน์
]]

local ServerScriptService = game:GetService("ServerScriptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local IdempotentGuard = require(ServerScriptService.Utils.IdempotentGuard)
local ServiceLocator = require(ServerScriptService.Utils.ServiceLocator)

local Army = require(ReplicatedStorage.Shared.Army)
local BaseStats = require(ReplicatedStorage.Shared.BaseStats)
local GameEnum = require(ReplicatedStorage.Shared.GameEnum)
local UnitConfig = require(ReplicatedStorage.Shared.UnitConfig)
local Events = require(ReplicatedStorage.Shared.Events)
local EventBus = require(ReplicatedStorage.SystemsShared.EventBus)
local guard = IdempotentGuard.new("TroopService")

local TroopService = {}
TroopService.__index = TroopService
function TroopService.new()
	local self = setmetatable({}, TroopService)
	self._PlayerDataService = nil
	self._ResourceService = nil
	return self
end

function TroopService:_refuse(player: Player, reason: string)
	EventBus:Emit(Events.S2C_NOTICE, { Player = player, Text = reason })
end

function TroopService:_buildings(player: Player): BaseStats.Buildings
	return self._PlayerDataService:Get(player, "PlayerBuildings") :: any
end

function TroopService:_level(player: Player, unitEnum: number): number
	return Army.LevelOf(self._PlayerDataService:Get(player, "TroopLevels") or {}, unitEnum, os.time())
end

-- มีทหารชนิดนี้ (level 1) หรืออัปเกรดมาถึง level นี้ได้หรือยัง; ยัง = บอกผู้เล่นว่าขาดตึกไหน
function TroopService:IsUnlocked(player: Player, unitEnum: number, level: number): boolean
	local buildingType, needed = Army.Lacks(self:_buildings(player), unitEnum, level)
	if buildingType then
		self:_refuse(player, `You need a level {needed} {GameEnum.Display(buildingType)} first`)
	end
	return buildingType == nil
end

-- ฝึกตามลำดับ ตัวที่ไม่มีที่ให้ก็ข้ามไป นอกนั้นหยุดที่ตัวแรกที่ฝึกไม่ได้; บอกเหตุผล จ่าย และส่งให้ client ครั้งเดียว
function TroopService:Train(player: Player, units: { number })
	local data: any = self._PlayerDataService
	local troops: { Army.Troop } = table.clone(data:Get(player, "Troops"))
	local buildings: BaseStats.Buildings = self:_buildings(player)
	local money: number = data:Get(player, Army.RESOURCE)
	local last = troops[#troops]
	local doneAt = if last then math.max(os.time(), last.DoneAt) else os.time()
	local cost, whyNot = 0, nil :: string?
	for _, unitEnum in units do
		if UnitConfig.IsHero(unitEnum) then
			break -- มีอยู่แล้วตัวเดียว
		end
		local unitData = Army.LevelData(unitEnum, self:_level(player, unitEnum), buildings)
		if not unitData or not self:IsUnlocked(player, unitEnum, 1) then
			break
		end
		local noRoom = Army.NoRoom(troops, buildings, unitEnum)
		if noRoom then
			whyNot = whyNot or noRoom
			continue
		elseif cost + unitData.TrainCost > money then
			whyNot = `Not enough {Army.RESOURCE}`
			break
		end
		cost += unitData.TrainCost
		doneAt += unitData.TrainTime
		table.insert(troops, { UnitEnum = unitEnum, DoneAt = doneAt, Paid = unitData.TrainCost })
	end
	if cost > 0 and data:Spend(player, Army.RESOURCE, cost) then
		data:Set(player, "Troops", troops)
	end
	if whyNot then
		self:_refuse(player, whyNot)
	end
end

function TroopService:SaveArmy(player: Player, slot: number)
	local saved = Army.ToSave(self._PlayerDataService:Get(player, "Troops"))
	if next(saved) == nil then
		self:_refuse(player, "Train some troops first")
		return
	end
	self._PlayerDataService:Set(player, `Armies.a{slot}`, saved)
end

function TroopService:TrainArmy(player: Player, slot: number)
	local saved = self._PlayerDataService:Get(player, "Armies")[`a{slot}`]
	if saved then
		self:Train(player, Army.Missing(saved, self._PlayerDataService:Get(player, "Troops")))
	end
end

-- ยกเลิกตัวท้ายสุดของชนิดนี้ที่ยังฝึกไม่เสร็จ: ได้เงินคืน และคิวข้างหลังขยับขึ้นมา
function TroopService:Cancel(player: Player, unitEnum: number)
	local now = os.time()
	local troops: { Army.Troop } = self._PlayerDataService:Get(player, "Troops")
	for index = #troops, 1, -1 do
		local troop = troops[index]
		if troop.DoneAt <= now then
			return -- ที่เหลือข้างหน้าฝึกเสร็จหมดแล้ว
		elseif troop.UnitEnum ~= unitEnum then
			continue
		end
		local before = troops[index - 1]
		local saved = troop.DoneAt - math.max(now, if before then before.DoneAt else 0)
		table.remove(troops, index)
		for later = index, #troops do
			troops[later].DoneAt -= saved
		end
		self:Sync(player)

		local paid = troop.Paid or 0
		local returned = self._ResourceService:Add(player, Army.RESOURCE, paid)
		if returned < paid then
			self:_refuse(player, `Your storage is full, you got {returned} {Army.RESOURCE} back`)
		end
		return
	end
end

-- Rune Lab ทำทีละชนิด ค่ายฮีโร่ทีละตัว: ระหว่างนั้นยังรบได้ที่ level เดิม
function TroopService:Upgrade(player: Player, unitEnum: number)
	local now, isHero = os.time(), UnitConfig.IsHero(unitEnum)
	for unitType, entry in self._PlayerDataService:Get(player, "TroopLevels") :: Army.TroopLevels do
		if entry.DoneAt > now and UnitConfig.IsHero(GameEnum:GetUnitTypeIdByName(unitType)) == isHero then
			self:_refuse(player, if isHero then "Another hero is being upgraded" else "Your Rune Lab is busy")
			return
		end
	end
	local level = (self:_level(player, unitEnum) :: number) + 1
	local unitData = Army.LevelData(unitEnum, level, self:_buildings(player))
	if not unitData then
		self:_refuse(player, "That's the limit")
	elseif
		self:IsUnlocked(player, unitEnum, level)
		and self._PlayerDataService:Spend(player, Army.RESOURCE, unitData.UpgradeCost)
	then
		self:_setLevel(player, unitEnum, level, now + unitData.UpgradeTime)
	end
end

function TroopService:FinishNow(player: Player, unitEnum: number)
	local now = os.time()
	local doneAt = Army.UpgradeDoneAt(self._PlayerDataService:Get(player, "TroopLevels"), unitEnum, now)
	if doneAt ~= 0 and self._PlayerDataService:Spend(player, "Gems", BaseStats.FinishPrice(doneAt - now)) then
		self:_setLevel(player, unitEnum, (self:_level(player, unitEnum) :: number) + 1, now)
	end
end

function TroopService:_setLevel(player: Player, unitEnum: number, level: number, doneAt: number)
	self._PlayerDataService:Set(
		player,
		`TroopLevels.{GameEnum:GetUnitTypeById(unitEnum)}`,
		{ Level = level, DoneAt = doneAt }
	)
end

-- 0 = พร้อมรบ
function TroopService:_heroReadyAt(player: Player, unitEnum: number): number
	local readyAt = (self._PlayerDataService:Get(player, "HeroReadyAt") or {})[GameEnum:GetUnitTypeById(unitEnum)]
	return if readyAt and readyAt > os.time() then readyAt else 0
end

function TroopService:_isHeroReady(player: Player, unitEnum: number): boolean
	return not Army.Lacks(self:_buildings(player) or {}, unitEnum, 1) and self:_heroReadyAt(player, unitEnum) == 0
end

function TroopService:Recover(player: Player, unitEnum: number)
	local readyAt: number = self:_heroReadyAt(player, unitEnum)
	if readyAt ~= 0 and self._PlayerDataService:Spend(player, "Gems", BaseStats.FinishPrice(readyAt - os.time())) then
		self._PlayerDataService:Set(player, `HeroReadyAt.{GameEnum:GetUnitTypeById(unitEnum)}`, 0)
	end
end

-- ทหาร เวทมนตร์ และฮีโร่ที่พร้อมรบตอนนี้ ในรูปที่ใช้เริ่ม raid
function TroopService:GetArmy(player: Player): { { UnitEnum: number, TroopCount: number, TroopLevel: number } }
	local ready = Army.CountReady(self._PlayerDataService:Get(player, "Troops") or {}, os.time())
	local army = {}
	for _, unitEnum in UnitConfig.ALL do
		local isReadyHero = UnitConfig.IsHero(unitEnum) and self:_isHeroReady(player, unitEnum)
		local count = if isReadyHero then 1 else ready[unitEnum]
		if count then
			table.insert(army, { UnitEnum = unitEnum, TroopCount = count, TroopLevel = self:_level(player, unitEnum) })
		end
	end
	return army
end

-- ใช้ทหารไปหนึ่งตัว ยังไม่บอก client: วางรัวๆ ใน raid จะได้ไม่ส่งทั้งกองทัพทุกครั้ง เรียก Sync ตอนจบ
function TroopService:Use(player: Player, unitEnum: number): boolean
	if UnitConfig.IsHero(unitEnum) then
		if not self:_isHeroReady(player, unitEnum) then
			return false
		end
		local unitData = UnitConfig:GetUnitLevelDataByEnum(unitEnum, self:_level(player, unitEnum)) :: any
		self._PlayerDataService:Set(
			player,
			`HeroReadyAt.{GameEnum:GetUnitTypeById(unitEnum)}`,
			os.time() + unitData.RecoverTime
		)
		return true
	end

	local troops: { Army.Troop } = self._PlayerDataService:Get(player, "Troops") or {}
	for index, troop in troops do
		if troop.UnitEnum == unitEnum and troop.DoneAt <= os.time() then
			table.remove(troops, index)
			return true
		end
	end
	return false
end

-- เอาทหารที่ฝึกเองและพร้อมแล้วไปให้คนอื่น; false = มีไม่ครบ ไม่เอาไปเลยสักตัว
function TroopService:Take(player: Player, unitEnum: number, count: number): boolean
	local left: { Army.Troop } = {}
	local taken = 0
	for _, troop in self._PlayerDataService:Get(player, "Troops") or {} :: { Army.Troop } do
		if taken < count and troop.UnitEnum == unitEnum and troop.DoneAt <= os.time() and not troop.IsGift then
			taken += 1
		else
			table.insert(left, troop)
		end
	end
	return taken == count and self._PlayerDataService:Set(player, "Troops", left)
end

-- ให้ไม่สำเร็จ ได้ทหารคืน
function TroopService:PutBack(player: Player, unitEnum: number, count: number)
	local troops: { Army.Troop }? = self._PlayerDataService:Get(player, "Troops")
	if troops then
		for _ = 1, count do
			table.insert(troops, 1, { UnitEnum = unitEnum, DoneAt = 0 })
		end
		self:Sync(player)
	end
end

function TroopService:Sync(player: Player)
	self._PlayerDataService:Set(player, "Troops", self._PlayerDataService:Get(player, "Troops"))
end

function TroopService:Init()
	if not guard:MarkInitialized() then
		return
	end

	self._PlayerDataService = ServiceLocator:Get("PlayerDataService")
	self._ResourceService = ServiceLocator:Get("ResourceService")
end

function TroopService:Start()
	if not guard:MarkStarted() then
		return
	end

	EventBus:On(Events.C2S_TROOP_ACTION, function(data)
		if not self._PlayerDataService:IsDataLoaded(data.Player) then
			return
		elseif data.Action == "Train" then
			self:Train(data.Player, { data.UnitEnum })
		elseif data.Action == "Cancel" then
			self:Cancel(data.Player, data.UnitEnum)
		elseif data.Action == "Dismiss" then
			self:Take(data.Player, data.UnitEnum, 1) -- ไม่ได้อะไรคืน
		elseif data.Action == "Upgrade" then
			self:Upgrade(data.Player, data.UnitEnum)
		elseif data.Action == "FinishNow" then
			self:FinishNow(data.Player, data.UnitEnum)
		elseif data.Action == "Recover" then
			self:Recover(data.Player, data.UnitEnum)
		end
	end)

	EventBus:On(Events.C2S_ARMY_ACTION, function(data)
		if data.Slot < 1 or data.Slot > Army.SLOTS or not self._PlayerDataService:IsDataLoaded(data.Player) then
			return
		elseif data.Action == "Save" then
			self:SaveArmy(data.Player, data.Slot)
		elseif data.Action == "Train" then
			self:TrainArmy(data.Player, data.Slot)
		end
	end)
end

return TroopService
