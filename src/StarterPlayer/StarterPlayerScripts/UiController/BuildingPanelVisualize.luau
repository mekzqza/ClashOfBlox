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
local WIDTH = 510 -- พอดีระหว่างปุ่ม Army กับปุ่ม Shop
-- ตึกของกองทัพมีปุ่มเปิดหน้าต่างกองทัพ (TroopTrainingVisualize)
local ARMY_BUTTONS: { [string]: string } = { SummonAltar = "Train", SpellForge = "Train", HeroCamp = "Heroes" }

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
	local buildings: BaseStats.Buildings = self._PlayerDataController:Get("PlayerBuildings") or {}
	local record: BaseStats.Record? = buildings[buildingId]
	if not record then
		return nil
	end

	local buildingEnum, level = record[FIELD.BuildingEnum], record[FIELD.BuildingLevel]
	local buildingType, category =
		GameEnum:GetBuildingTypeById(buildingEnum), BuildingConfig:GetCategoryByEnum(buildingEnum)
	local picture = Ui.picture("Structure", buildingType, level)
	if category == "Obstacle" then
		local price = BuildingConfig:GetUpgradeCost(buildingEnum, 1) :: any
		return {
			Picture = picture,
			Title = GameEnum.Display(buildingType),
			Text = "Clear it for XP and maybe some Gems",
			Buttons = { Ui.buy("Clear", price.Resource, price.Amount, ask(buildingId, "Clear")) },
		}
	end

	local cost = BuildingConfig:GetUpgradeCost(buildingEnum, level + 1)
	local nexusNeeded = TownHallConfig.NexusNeeded(buildingType, 1, level + 1)
	local now: any = BuildingConfig:GetBuildingDataByEnum(buildingEnum, level)
	local row: Ui.Row = upgradeRow({
		Name = GameEnum.Display(buildingType),
		Picture = picture,
		Text = now and now.Description,
		Level = level,
		Now = now,
		Next = if nexusNeeded then BuildingConfig:GetBuildingDataByEnum(buildingEnum, level + 1) else nil,
		DoneAt = record[FIELD.EndTime],
		Resource = if cost then cost.Resource else "",
		Needs = if nexusNeeded and nexusNeeded > BaseStats.LevelOf(buildings, "Nexus")
			then `Nexus level {nexusNeeded}`
			else nil,
		OnUpgrade = ask(buildingId, "Upgrade"),
		OnFinishNow = ask(buildingId, "FinishNow"),
	})

	local buttons: { Ui.Button } = row.Buttons or {}
	local armyButton = ARMY_BUTTONS[buildingType]
	if armyButton then
		table.insert(buttons, 1, {
			Text = armyButton,
			Color = Ui.COLORS.Blue,
			OnClick = function()
				EventBus:Emit(Events.LOCAL_TOGGLE_UI, armyButton)
			end,
		})
	end
	if category == "Wall" then
		if #BaseStats.WallRow(buildings, buildingId) > 1 then
			table.insert(buttons, 1, {
				Text = "Move row",
				Color = Ui.COLORS.Blue,
				OnClick = function()
					self._BuildingController:SelectRow(buildingId)
				end,
			})
		end
		local upgrade = buttons[#buttons]
		if upgrade and upgrade.Text == "Upgrade" and not upgrade.WhyNot then
			table.insert(buttons, { Text = "Upgrade all", OnClick = ask(buildingId, "UpgradeAll") })
		end
	end
	row.Buttons = buttons
	return row
end

function BuildingPanelVisualize:_select(buildingId: any)
	self._selected = buildingId
	Ui.refresh()
end

function BuildingPanelVisualize:Start()
	Ui.panel("BuildingPanel", WIDTH, function()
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
