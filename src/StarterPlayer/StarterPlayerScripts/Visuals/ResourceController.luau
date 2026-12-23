--!strict
-- เหมืองในฐานของเรา: ไอคอนบอกว่ามีของให้เก็บ และคลิกเพื่อเก็บ (จำนวนที่ได้จริง server เป็นคนคิด)
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Events = require(ReplicatedStorage.Shared.Events)
local EventBus = require(ReplicatedStorage.SystemsShared.EventBus)
local BaseStats = require(ReplicatedStorage.Shared.BaseStats)

local CONFIG = {
	ICON = "BillboardGui", -- อยู่ในโมเดลเหมือง
	ICON_FULL_PERCENT = 10, -- โชว์ไอคอนเมื่อมีของอย่างน้อยเท่านี้ของความจุ
}

local ResourceController = {}
ResourceController.__index = ResourceController
function ResourceController.new()
	local self = setmetatable({}, ResourceController)
	self._PlayerDataController = nil
	self._BuildingStore = nil
	return self
end

function ResourceController:SetDependencies(locator)
	self._PlayerDataController = locator:Get("PlayerDataController")
	self._BuildingStore = locator:Get("BuildingStore")
end

function ResourceController:_refreshIcons()
	local now = workspace:GetServerTimeNow()
	local buildings: BaseStats.Buildings = self._PlayerDataController:Get("PlayerBuildings") or {}
	for buildingId, record in buildings do
		local mine = BaseStats.Mine(record, now)
		local building = mine and self._BuildingStore:GetBuildingData(buildingId)
		local model = building and building.BuildingModel
		local icon = model and model:FindFirstChild(CONFIG.ICON, true)
		if mine and icon then
			icon.Enabled = mine.Amount * 100 >= mine.Capacity * CONFIG.ICON_FULL_PERCENT
		end
	end
end

function ResourceController:Start()
	EventBus:On(Events.LOCAL_PLAYER_CLICK_BUILDING, function(buildingId: string)
		local record = self._PlayerDataController:Get(`PlayerBuildings.{buildingId}`)
		local mine = record and BaseStats.Mine(record, workspace:GetServerTimeNow())
		if mine and mine.Amount > 0 then
			EventBus:Emit(Events.C2S_PLAYER_CLICK_COLLECTOR, { CollectorType = mine.CollectorType })
		end
	end)

	task.spawn(function()
		while true do
			self:_refreshIcons()
			task.wait(1)
		end
	end)
end

return ResourceController.new()
