--!strict
--[[
    ตึกของผู้เล่น: วาง ย้าย อัปเกรด ก่อสร้างเสร็จ
    server เป็นคนตัดสินทุกอย่างแล้วเขียนลงเซฟ PlayerDataService ส่งส่วนที่เปลี่ยนไปให้ client วาดตาม
]]
local Players = game:GetService("Players")
local ServerScriptService = game:GetService("ServerScriptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServiceLocator = require(ServerScriptService.Utils.ServiceLocator)
local Events = require(ReplicatedStorage.Shared.Events)
local EventBus = require(ReplicatedStorage.SystemsShared.EventBus)
local BaseStats = require(ReplicatedStorage.Shared.BaseStats)
local BuildingConfig = require(ReplicatedStorage.Shared.BuildingConfig)
local GameEnum = require(ReplicatedStorage.Shared.GameEnum)
local TownHallConfig = require(ReplicatedStorage.Shared.TownHallConfig)

local IdempotentGuard = require(ServerScriptService.Utils.IdempotentGuard)
local guard = IdempotentGuard.new("BuildingService")

local FIELD = BaseStats.FIELD

local BuildingService = {}
BuildingService.__index = BuildingService
function BuildingService.new()
	local self = setmetatable({}, BuildingService)
	self._PlayerDataService = nil
	self._GridService = nil
	self._ResourceService = nil
	return self
end

-- ตารางจริงในเซฟ อ่านได้อย่างเดียว แก้ผ่าน _save เท่านั้น client จะได้รู้ด้วย
function BuildingService:_buildings(player: Player): BaseStats.Buildings
	return self._PlayerDataService:Get(player, "PlayerBuildings") or {}
end

function BuildingService:_save(player: Player, buildingId: string, record: BaseStats.Record?)
	self._PlayerDataService:Set(player, `PlayerBuildings.{buildingId}`, record)
end

function BuildingService:_refuse(player: Player, reason: string)
	EventBus:Emit(Events.S2C_NOTICE, { Player = player, Text = reason })
end

-- อยู่ในเขตและไม่ทับตึกอื่น (ignoreBuildingId = ตึกที่กำลังย้าย)
function BuildingService:_canOccupy(
	player: Player,
	gridx: number,
	gridz: number,
	buildingEnum: number,
	ignoreBuildingId: string?
): boolean
	local size = BuildingConfig:GetBuildingDimensionByEnum(buildingEnum)
	if not size or not self._GridService:IsInZone(player, gridx, gridz, size.Length, size.Width) then
		return false
	end

	for id, other in self:_buildings(player) do
		local otherSize = BuildingConfig:GetBuildingDimensionByEnum(other[FIELD.BuildingEnum])
		if
			id ~= ignoreBuildingId
			and otherSize
			and gridx < other[FIELD.Gridx] + otherSize.Length
			and other[FIELD.Gridx] < gridx + size.Length
			and gridz < other[FIELD.Gridz] + otherSize.Width
			and other[FIELD.Gridz] < gridz + size.Width
		then
			return false
		end
	end
	return true
end

-- กติการ่วมของการสร้างและอัปเกรด: Nexus, ช่าง, เงิน (หักเป็นขั้นสุดท้าย หลังผ่านทุกเงื่อนไขแล้ว)
-- count = จำนวนตึกชนิดนี้ที่จะมี; คืนเวลาที่จะเสร็จ, nil = ไม่ได้ และบอกผู้เล่นแล้ว
function BuildingService:_startWork(player: Player, buildingEnum: number, count: number, level: number): number?
	local buildings = self:_buildings(player)
	local data = BuildingConfig:GetBuildingDataByEnum(buildingEnum, level)
	local cost = BuildingConfig:GetUpgradeCost(buildingEnum, level)
	local nexusNeeded = TownHallConfig.NexusNeeded(GameEnum:GetBuildingTypeById(buildingEnum), count, level)
	if not data or not cost or not nexusNeeded then
		self:_refuse(player, "That's the limit")
		return nil
	end
	if nexusNeeded > BaseStats.LevelOf(buildings, "Nexus") then
		self:_refuse(player, `You need a level {nexusNeeded} Nexus first`)
		return nil
	end
	if BaseStats.BusyBuilders(buildings) >= BaseStats.Builders(buildings) then
		self:_refuse(player, "All builders are busy")
		return nil
	end
	if not self._PlayerDataService:Spend(player, cost.Resource, cost.Amount) then
		return nil
	end
	return os.time() + data.UpgradeTime
end

function BuildingService:Place(player: Player, gridx: number, gridz: number, buildingEnum: number)
	self:FinishDue(player)
	if not self:_canOccupy(player, gridx, gridz, buildingEnum) then
		self:_refuse(player, "You can't build there")
		return
	end
	local count = BaseStats.Count(self:_buildings(player), GameEnum:GetBuildingTypeById(buildingEnum))
	local endTime = self:_startWork(player, buildingEnum, count + 1, 1)
	if not endTime then
		return
	end

	-- BuildingCount เดินหน้าอย่างเดียว id จึงไม่ซ้ำแม้ตึกเก่าถูกเอาออก
	local number = (self._PlayerDataService:Get(player, "BuildingCount") :: any) + 1
	self._PlayerDataService:Set(player, "BuildingCount", number)
	self:_save(player, `n{number}`, { gridx, gridz, buildingEnum, 0, endTime, 0 })
end

-- ระหว่างอัปเกรดตึกยังเป็น level เดิม แต่ป้อมไม่ยิงและเหมืองไม่ผลิต
function BuildingService:Upgrade(player: Player, buildingId: string)
	self:FinishDue(player)
	local record: BaseStats.Record? = self:_buildings(player)[buildingId]
	if not record or record[FIELD.EndTime] ~= 0 then
		return
	end
	local endTime = self:_startWork(player, record[FIELD.BuildingEnum], 1, record[FIELD.BuildingLevel] + 1)
	if not endTime then
		return
	end

	local mine = BaseStats.Mine(record, os.time())
	if mine then
		self._ResourceService:Collect(player, mine.CollectorType) -- ของที่ค้างอยู่จะได้ไม่หาย
	end
	local upgrading: BaseStats.Record = table.clone(self:_buildings(player)[buildingId] :: any)
	upgrading[FIELD.EndTime] = endTime
	self:_save(player, buildingId, upgrading)
end

function BuildingService:FinishNow(player: Player, buildingId: string)
	local record: BaseStats.Record? = self:_buildings(player)[buildingId]
	if not record or record[FIELD.EndTime] == 0 then
		return
	end
	local now = os.time()
	if self._PlayerDataService:Spend(player, "Gems", BaseStats.FinishPrice(record[FIELD.EndTime] - now)) then
		local due = table.clone(record)
		due[FIELD.EndTime] = now
		self:_save(player, buildingId, BaseStats.Finish(due, now))
	end
end

function BuildingService:Move(player: Player, buildingId: string, gridx: number, gridz: number)
	local record = self:_buildings(player)[buildingId]
	if not record then
		return
	end
	local moved = table.clone(record)
	if self:_canOccupy(player, gridx, gridz, record[FIELD.BuildingEnum], buildingId) then
		moved[FIELD.Gridx] = gridx
		moved[FIELD.Gridz] = gridz
	else
		self:_refuse(player, "You can't move it there")
	end
	-- เซฟแม้ไม่ได้ย้าย: client ได้ตำแหน่งจริงกลับไป ตึกที่ลากไปแล้วจะเด้งกลับ
	self:_save(player, buildingId, moved)
end

-- จบงานก่อสร้างที่ครบเวลาแล้ว รวมที่เสร็จระหว่างเจ้าของออฟไลน์
function BuildingService:FinishDue(player: Player)
	local now = os.time()
	for buildingId, record in self:_buildings(player) :: BaseStats.Buildings do
		local finished = BaseStats.Finish(record, now)
		if finished then
			self:_save(player, buildingId, finished)
		elseif (record[FIELD.EndTime] or 0) == 0 and (record[FIELD.LastCollectedTime] or 0) == 0 then
			-- ตึกตั้งต้นของผู้เล่นใหม่ (หรือเซฟเก่าที่ยังไม่มีสองช่องนี้): เริ่มนับการผลิตตั้งแต่ตอนนี้
			local started = table.clone(record)
			started[FIELD.EndTime] = 0
			started[FIELD.LastCollectedTime] = now
			self:_save(player, buildingId, started)
		end
	end
end

function BuildingService:Init()
	if not guard:MarkInitialized() then
		return
	end

	self._PlayerDataService = ServiceLocator:Get("PlayerDataService")
	self._GridService = ServiceLocator:Get("GridService")
	self._ResourceService = ServiceLocator:Get("ResourceService")
end

function BuildingService:Start()
	if not guard:MarkStarted() then
		return
	end

	EventBus:On(Events.C2S_PLAYER_REQUEST_PLACE, function(data)
		self:Place(data.Player, data.Gridx, data.Gridz, data.BuildingEnum)
	end)

	EventBus:On(Events.C2S_UPDATE_BUILDING_POSITION, function(data)
		self:Move(data.Player, data.BuildingId, data.Gridx, data.Gridz)
	end)

	EventBus:On(Events.C2S_BUILDING_ACTION, function(data)
		if data.Action == "Upgrade" then
			self:Upgrade(data.Player, data.BuildingId)
		elseif data.Action == "FinishNow" then
			self:FinishNow(data.Player, data.BuildingId)
		end
	end)

	task.spawn(function()
		while true do
			task.wait(1)
			for _, player in Players:GetPlayers() do
				task.spawn(self.FinishDue, self, player) -- แยกเธรด: เซฟหนึ่งเสียต้องไม่หยุดงานของคนอื่น
			end
		end
	end)
end

return BuildingService
