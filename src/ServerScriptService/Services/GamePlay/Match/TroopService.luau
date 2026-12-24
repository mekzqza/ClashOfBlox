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

-- nil = ไม่มีทหารชนิดหรือ level นี้ หรือ SummonAltar ยังต่ำไป และบอกผู้เล่นแล้ว
function TroopService:_unlockedData(player: Player, unitEnum: number, level: number): UnitConfig.UnitLevelData?
	local unitData = UnitConfig:GetUnitLevelDataByEnum(unitEnum, level)
	if not unitData then
		self:_refuse(player, "That's the limit")
		return nil
	end
	local altarNeeded = Army.AltarNeeded(unitEnum, level)
	if altarNeeded > BaseStats.LevelOf(self:_buildings(player), "SummonAltar") then
		self:_refuse(player, `You need a level {altarNeeded} Summon Altar first`)
		return nil
	end
	return unitData
end

function TroopService:Train(player: Player, unitEnum: number)
	local unitData = self:_unlockedData(player, unitEnum, self:_level(player, unitEnum))
	if not unitData then
		return
	end
	local troops: { Army.Troop } = self._PlayerDataService:Get(player, "Troops")
	if Army.Space(troops) + UnitConfig.SpaceOf(unitEnum) > BaseStats.ArmySpace(self:_buildings(player)) then
		self:_refuse(player, "Your army is full")
		return
	end
	if not self._PlayerDataService:Spend(player, Army.RESOURCE, unitData.TrainCost) then
		return
	end

	local last = troops[#troops]
	local startAt = if last then math.max(os.time(), last.DoneAt) else os.time()
	table.insert(troops, { UnitEnum = unitEnum, DoneAt = startAt + unitData.TrainTime })
	self:Sync(player)
end

-- ทีละชนิด: ระหว่างนั้นทหารยังรบได้ที่ level เดิม
function TroopService:Upgrade(player: Player, unitEnum: number)
	local now = os.time()
	for _, entry in self._PlayerDataService:Get(player, "TroopLevels") :: Army.TroopLevels do
		if entry.DoneAt > now then
			self:_refuse(player, "Another troop is being upgraded")
			return
		end
	end
	local level = (self:_level(player, unitEnum) :: number) + 1
	local unitData = self:_unlockedData(player, unitEnum, level)
	if unitData and self._PlayerDataService:Spend(player, Army.RESOURCE, unitData.UpgradeCost) then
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

-- ทหารที่พร้อมรบตอนนี้ ในรูปที่ใช้เริ่ม raid
function TroopService:GetArmy(player: Player): { { UnitEnum: number, TroopCount: number, TroopLevel: number } }
	local army = {}
	for unitEnum, count in Army.CountReady(self._PlayerDataService:Get(player, "Troops") or {}, os.time()) do
		table.insert(army, { UnitEnum = unitEnum, TroopCount = count, TroopLevel = self:_level(player, unitEnum) })
	end
	table.sort(army, function(a, b)
		return a.UnitEnum < b.UnitEnum
	end)
	return army
end

-- ใช้ทหารไปหนึ่งตัว ยังไม่บอก client: วางรัวๆ ใน raid จะได้ไม่ส่งทั้งกองทัพทุกครั้ง เรียก Sync ตอนจบ
function TroopService:Use(player: Player, unitEnum: number): boolean
	local troops: { Army.Troop } = self._PlayerDataService:Get(player, "Troops") or {}
	for index, troop in troops do
		if troop.UnitEnum == unitEnum and troop.DoneAt <= os.time() then
			table.remove(troops, index)
			return true
		end
	end
	return false
end

function TroopService:Sync(player: Player)
	self._PlayerDataService:Set(player, "Troops", self._PlayerDataService:Get(player, "Troops"))
end

function TroopService:Init()
	if not guard:MarkInitialized() then
		return
	end

	self._PlayerDataService = ServiceLocator:Get("PlayerDataService")
end

function TroopService:Start()
	if not guard:MarkStarted() then
		return
	end

	EventBus:On(Events.C2S_TROOP_ACTION, function(data)
		if not self._PlayerDataService:IsDataLoaded(data.Player) then
			return
		elseif data.Action == "Train" then
			self:Train(data.Player, data.UnitEnum)
		elseif data.Action == "Upgrade" then
			self:Upgrade(data.Player, data.UnitEnum)
		elseif data.Action == "FinishNow" then
			self:FinishNow(data.Player, data.UnitEnum)
		end
	end)
end

return TroopService
