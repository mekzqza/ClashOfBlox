--!strict
-- เส้นขาวบนพื้นรอบตึกในฐานเรา = เขตที่คนบุกวางทหารไม่ได้ ช่องโหว่กลางฐานจึงเห็นได้ก่อนโดนตี
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local BaseStats = require(ReplicatedStorage.Shared.BaseStats)
local Events = require(ReplicatedStorage.Shared.Events)
local Simulation = require(ReplicatedStorage.Shared.Simulation)
local EventBus = require(ReplicatedStorage.SystemsShared.EventBus)
local Zones = require(ReplicatedStorage.Utils.Zones)

local LOOK: Zones.Look = { Color = Color3.new(1, 1, 1), LineWidth = 0.6 }

local BaseOutlineController = {}
BaseOutlineController.__index = BaseOutlineController
function BaseOutlineController.new()
	local self = setmetatable({}, BaseOutlineController)
	self._PlayerDataController = nil
	self._GridController = nil
	self._home = nil :: Folder? -- nil = ยังไม่รู้ว่าฐานเราอยู่ตรงไหน
	self._lines = nil :: any
	self._isQueued = false
	return self
end

function BaseOutlineController:SetDependencies(locator)
	self._PlayerDataController = locator:Get("PlayerDataController")
	self._GridController = locator:Get("GridController")
end

function BaseOutlineController:_draw()
	local buildings: BaseStats.Buildings? = self._PlayerDataController:Get("PlayerBuildings")
	if buildings and self._home then
		local raided = BaseStats.AsRaided(buildings, workspace:GetServerTimeNow())
		Zones.draw(self._lines, self._GridController, Simulation.Load(raided).NoDrop, LOOK)
	end
end

function BaseOutlineController:Start()
	self._lines = Instance.new("Folder")
	self._lines.Name = "BaseOutline"

	EventBus:On(Events.LOCAL_FOLDER_READY, function(data)
		self._home = data.Folder
		self._lines:ClearAllChildren()
		self._lines.Parent = data.Folder
		self:_draw()
	end)
	EventBus:On(Events.LOCAL_DATA_CHANGED, function(change)
		if string.find(change.Key, "^PlayerBuildings") and not self._isQueued then
			self._isQueued = true
			task.defer(
				function() -- กำแพงทั้งแถวมาทีละหลัง วาดทีเดียวพอ
					self._isQueued = false
					self:_draw()
				end
			)
		end
	end)
	EventBus:On(Events.LOCAL_MODE_CHANGED, function(mode)
		self._lines.Parent = if mode == "OwnHome" then self._home else nil
	end)
end

return BaseOutlineController.new()
