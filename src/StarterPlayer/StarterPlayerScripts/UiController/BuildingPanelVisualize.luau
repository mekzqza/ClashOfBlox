--!strict
-- แถบของตึกที่เลือกอยู่: level ถัดไปได้อะไรเพิ่ม ปุ่มอัปเกรด และปุ่มจ่าย Gems ให้เสร็จทันที
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Events = require(ReplicatedStorage.Shared.Events)
local EventBus = require(ReplicatedStorage.SystemsShared.EventBus)
local BaseStats = require(ReplicatedStorage.Shared.BaseStats)
local BuildingConfig = require(ReplicatedStorage.Shared.BuildingConfig)
local GameEnum = require(ReplicatedStorage.Shared.GameEnum)
local TownHallConfig = require(ReplicatedStorage.Shared.TownHallConfig)
local Ui = require(ReplicatedStorage.Utils.Ui)
local upgradeRow = require(ReplicatedStorage.Utils.UpgradeRow)

local FIELD = BaseStats.FIELD
local BuildingPanelVisualize = {}
BuildingPanelVisualize.__index = BuildingPanelVisualize
function BuildingPanelVisualize.new()
	local self = setmetatable({}, BuildingPanelVisualize)
	self._PlayerDataController = nil
	self._BuildingController = nil
	self._selected = nil :: any -- BuildingId
	return self
end

function BuildingPanelVisualize:SetDependencies(locator)
	self._PlayerDataController = locator:Get("PlayerDataController")
	self._BuildingController = locator:Get("BuildingController")
end

local function ask(buildingId: string, action: string): () -> ()
	return function()
		EventBus:Emit(Events.C2S_BUILDING_ACTION, { BuildingId = buildingId, Action = action })
	end
end

-- nil = ไม่มีตึกที่เลือกอยู่
function BuildingPanelVisualize:_row(): Ui.Row?
	local buildingId: any = self._selected
	if not buildingId then
		return nil
	end
	local record: BaseStats.Record? = self._PlayerDataController:Get(`PlayerBuildings.{buildingId}`)
	if not record then
		return nil
	end

	local buildingEnum, level = record[FIELD.BuildingEnum], record[FIELD.BuildingLevel]
	local buildingType = GameEnum:GetBuildingTypeById(buildingEnum)
	local picture: Ui.Picture = {
		Folder = ReplicatedStorage:WaitForChild("Assets"):WaitForChild("Structure"):FindFirstChild(buildingType),
		Level = level,
		Icon = "🏠",
	}
	if BuildingConfig:GetCategoryByEnum(buildingEnum) == "Obstacle" then
		local price = BuildingConfig:GetUpgradeCost(buildingEnum, 1) :: any
		return {
			Picture = picture,
			Text = `{GameEnum.Display(buildingType)}\nClear it for XP and maybe some Gems`,
			Buttons = {
				{
					Text = `Clear: {price.Amount} {price.Resource}`,
					Enabled = (self._PlayerDataController:Get(price.Resource) or 0) >= price.Amount,
					OnClick = ask(buildingId, "Clear"),
				},
			},
		}
	end

	local cost = BuildingConfig:GetUpgradeCost(buildingEnum, level + 1)
	local nexusNeeded = TownHallConfig.NexusNeeded(buildingType, 1, level + 1)
	local nexusLevel = BaseStats.LevelOf(self._PlayerDataController:Get("PlayerBuildings") :: any, "Nexus")
	local row: Ui.Row = upgradeRow({
		Name = GameEnum.Display(buildingType),
		Picture = picture,
		Level = level,
		Now = BuildingConfig:GetBuildingDataByEnum(buildingEnum, level),
		Next = if nexusNeeded then BuildingConfig:GetBuildingDataByEnum(buildingEnum, level + 1) else nil,
		DoneAt = record[FIELD.EndTime],
		Resource = if cost then cost.Resource else "",
		Needs = if nexusNeeded and nexusNeeded > nexusLevel then `Nexus level {nexusNeeded}` else nil,
		OnUpgrade = ask(buildingId, "Upgrade"),
		OnFinishNow = ask(buildingId, "FinishNow"),
	}, self._PlayerDataController)

	if BuildingConfig:GetCategoryByEnum(buildingEnum) == "Wall" then
		local buttons: { Ui.Button } = row.Buttons or {}
		if buttons[1] and buttons[1].Enabled then
			table.insert(buttons, { Text = "All of this level", OnClick = ask(buildingId, "UpgradeAll") })
		end
		if #BaseStats.WallRow(self._PlayerDataController:Get("PlayerBuildings") :: any, buildingId) > 1 then
			table.insert(buttons, {
				Text = "Move row",
				OnClick = function()
					self._BuildingController:SelectRow(buildingId)
				end,
			})
		end
		row.Buttons = buttons
	end
	return row
end

function BuildingPanelVisualize:_select(buildingId: any)
	self._selected = buildingId
	Ui.refresh()
end

function BuildingPanelVisualize:Start()
	Ui.bar("BuildingPanel", function()
		return self:_row()
	end)

	EventBus:On(Events.LOCAL_PLAYER_CLICK_BUILDING, function(buildingId: any)
		self:_select(buildingId)
	end)
	-- nil = คลิกไม่โดนตึก
	EventBus:On(Events.LOCAL_MOVE_BUILDING, function(buildingId: string?)
		if not buildingId then
			self:_select(nil)
		end
	end)
	EventBus:On(Events.LOCAL_MODE_CHANGED, function()
		self:_select(nil)
	end)
end

return BuildingPanelVisualize.new()
