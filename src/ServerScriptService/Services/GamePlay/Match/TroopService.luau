--!strict
--[[
    กองทัพของผู้เล่น ฝึกทีละตัวต่อคิวกัน เก็บแค่ว่าแต่ละตัวเสร็จเมื่อไหร่
    ไม่มีตัวจับเวลา: เลย DoneAt แล้ว = พร้อมรบ จึงฝึกต่อได้แม้เจ้าของออฟไลน์
]]

local ServerScriptService = game:GetService("ServerScriptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local IdempotentGuard = require(ServerScriptService.Utils.IdempotentGuard)
local ServiceLocator = require(ServerScriptService.Utils.ServiceLocator)

local Army = require(ReplicatedStorage.Shared.Army)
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

function TroopService:Train(player: Player, unitEnum: number)
	local unitData = UnitConfig:GetUnitLevelDataByEnum(unitEnum, Army.TROOP_LEVEL)
	local troops = self._PlayerDataService:Get(player, "Troops") :: { Army.Troop }?
	local balance = self._PlayerDataService:Get(player, Army.RESOURCE) :: number
	if not unitData or not troops then
		warn(`[TroopService] {player.Name} cannot train unit {unitEnum}`)
		return
	end
	if #troops >= Army.MAX_TROOPS then
		warn(`[TroopService] {player.Name}'s army is full`)
		return
	end
	if balance < unitData.TrainCost then
		warn(`[TroopService] {player.Name} cannot afford unit {unitEnum}`)
		return
	end
	if not self._PlayerDataService:Increment(player, Army.RESOURCE, -unitData.TrainCost) then
		return
	end

	local last = troops[#troops]
	local startAt = if last then math.max(os.time(), last.DoneAt) else os.time()
	table.insert(troops, { UnitEnum = unitEnum, DoneAt = startAt + unitData.TrainTime })
	self:Sync(player)
end

-- ทหารที่พร้อมรบตอนนี้ ในรูปที่ใช้เริ่ม raid
function TroopService:GetArmy(player: Player): { { UnitEnum: number, TroopCount: number, TroopLevel: number } }
	local army = {}
	for unitEnum, count in Army.CountReady(self._PlayerDataService:Get(player, "Troops") or {}, os.time()) do
		table.insert(army, { UnitEnum = unitEnum, TroopCount = count, TroopLevel = Army.TROOP_LEVEL })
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

	EventBus:On(Events.LOCAL_PLAYER_TRAIN_TROOP, function(data)
		self:Train(data.Player, data.UnitEnum)
	end)
end

return TroopService
