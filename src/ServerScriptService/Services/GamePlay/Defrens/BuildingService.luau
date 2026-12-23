--!strict
--[[
    ตึกของผู้เล่น: วาง ย้าย ก่อสร้างเสร็จ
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

local IdempotentGuard = require(ServerScriptService.Utils.IdempotentGuard)
local guard = IdempotentGuard.new("BuildingService")

local FIELD = BaseStats.FIELD

local BuildingService = {}
BuildingService.__index = BuildingService
function BuildingService.new()
	local self = setmetatable({}, BuildingService)
	self._PlayerDataService = nil
	self._GridService = nil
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

function BuildingService:Place(player: Player, gridx: number, gridz: number, buildingEnum: number)
	self:FinishDue(player)
	local save: any = self._PlayerDataService:GetAll(player)
	local levelData = BuildingConfig:GetBuildingDataByEnum(buildingEnum, 1)
	local cost = BuildingConfig:GetUpgradeCost(buildingEnum, 1)
	if not save or not levelData or not cost or BuildingConfig:GetCategoryByEnum(buildingEnum) == "Obstacle" then
		warn(`[BuildingService] {player.Name} asked for building {buildingEnum}, which is not for sale`)
		return
	end

	if not self:_canOccupy(player, gridx, gridz, buildingEnum) then
		self:_refuse(player, "You can't build there")
		return
	end
	if BaseStats.BusyBuilders(self:_buildings(player)) >= save.BuilderHutSlot then
		self:_refuse(player, "All builders are busy")
		return
	end
	-- หักเงินเป็นขั้นสุดท้าย หลังผ่านทุกเงื่อนไขแล้ว
	if not self._PlayerDataService:Spend(player, cost.Resource, cost.Amount) then
		return
	end

	-- BuildingCount เดินหน้าอย่างเดียว id จึงไม่ซ้ำแม้ตึกเก่าถูกเอาออก
	local number = save.BuildingCount + 1
	self._PlayerDataService:Set(player, "BuildingCount", number)
	self:_save(player, `n{number}`, { gridx, gridz, buildingEnum, 0, os.time() + levelData.UpgradeTime, 0 })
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
		local endTime = record[FIELD.EndTime]
		if endTime ~= 0 and now >= endTime then
			local finished = table.clone(record)
			finished[FIELD.BuildingLevel] = record[FIELD.BuildingLevel] + 1
			finished[FIELD.EndTime] = 0
			finished[FIELD.LastCollectedTime] = endTime -- เริ่มผลิตตั้งแต่วินาทีที่เสร็จ
			self:_save(player, buildingId, finished)
		elseif endTime == 0 and record[FIELD.LastCollectedTime] == 0 then
			-- ตึกตั้งต้นของผู้เล่นใหม่: เริ่มนับการผลิตตั้งแต่เข้าเกมครั้งแรก
			local started = table.clone(record)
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
