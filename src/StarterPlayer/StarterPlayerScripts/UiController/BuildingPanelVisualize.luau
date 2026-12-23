--!strict
-- แถบของตึกที่เลือกอยู่: level ถัดไปได้อะไรเพิ่ม ปุ่มอัปเกรด และปุ่มจ่าย Gems ให้เสร็จทันที
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")
local Events = require(ReplicatedStorage.Shared.Events)
local EventBus = require(ReplicatedStorage.SystemsShared.EventBus)
local BaseStats = require(ReplicatedStorage.Shared.BaseStats)
local BuildingConfig = require(ReplicatedStorage.Shared.BuildingConfig)
local GameEnum = require(ReplicatedStorage.Shared.GameEnum)
local TownHallConfig = require(ReplicatedStorage.Shared.TownHallConfig)
local Ui = require(ReplicatedStorage.Utils.Ui)

local FIELD = BaseStats.FIELD
local STATS = {
	{ Key = "MaxHp", Name = "HP" },
	{ Key = "Damage", Name = "damage" },
	{ Key = "ProductionRate", Name = "per second" },
	{ Key = "Capacity", Name = "storage" },
	{ Key = "ArmySpace", Name = "troops" },
}

local BuildingPanelVisualize = {}
BuildingPanelVisualize.__index = BuildingPanelVisualize
function BuildingPanelVisualize.new()
	local self = setmetatable({}, BuildingPanelVisualize)
	self._PlayerDataController = nil
	self._selected = nil :: any -- BuildingId
	return self
end

function BuildingPanelVisualize:SetDependencies(locator)
	self._PlayerDataController = locator:Get("PlayerDataController")
end

local function ask(buildingId: string, action: string): () -> ()
	return function()
		EventBus:Emit(Events.C2S_BUILDING_ACTION, { BuildingId = buildingId, Action = action })
	end
end

-- เช่น "400 > 500 HP, 50 > 60 damage"
local function describeChange(now: any, nextLevel: any): string
	local parts = {}
	for _, stat in STATS do
		local before, after = now[stat.Key], nextLevel[stat.Key]
		if after and before ~= after then
			table.insert(parts, `{Ui.number(before or 0)} > {Ui.number(after)} {stat.Name}`)
		end
	end
	return table.concat(parts, ", ")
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
	if record[FIELD.EndTime] ~= 0 then
		local left = record[FIELD.EndTime] - workspace:GetServerTimeNow()
		local price = BaseStats.FinishPrice(left)
		return {
			Text = `{buildingType}: level {level + 1} ready in {Ui.time(left)}`,
			Buttons = {
				{
					Text = `Finish now: {price} Gems`,
					Enabled = (self._PlayerDataController:Get("Gems") or 0) >= price,
					OnClick = ask(buildingId, "FinishNow"),
				},
			},
		}
	end

	local title = `{buildingType}, level {level}`
	local now = BuildingConfig:GetBuildingDataByEnum(buildingEnum, level)
	local nextLevel = BuildingConfig:GetBuildingDataByEnum(buildingEnum, level + 1)
	local cost = BuildingConfig:GetUpgradeCost(buildingEnum, level + 1)
	local nexusNeeded = TownHallConfig.NexusNeeded(buildingType, 1, level + 1)
	if not now or not nextLevel or not cost or not nexusNeeded then
		return { Text = `{title} (highest level)\n{if now then now.Description or "" else ""}` }
	end

	local buildings: any = self._PlayerDataController:Get("PlayerBuildings")
	local isUnlocked = nexusNeeded <= BaseStats.LevelOf(buildings, "Nexus")
	return {
		Text = `{title}\n{describeChange(now, nextLevel)}`,
		Buttons = {
			{
				Text = if isUnlocked
					then `Upgrade: {Ui.number(cost.Amount)} {cost.Resource}, {Ui.time(nextLevel.UpgradeTime)}`
					else `Needs Nexus level {nexusNeeded}`,
				Enabled = isUnlocked and (self._PlayerDataController:Get(cost.Resource) or 0) >= cost.Amount,
				OnClick = ask(buildingId, "Upgrade"),
			},
		},
	}
end

function BuildingPanelVisualize:_select(buildingId: any)
	self._selected = buildingId
	Ui.refresh()
end

function BuildingPanelVisualize:Start()
	local bar = Ui.bar("BuildingPanel", function()
		return self:_row()
	end)

	-- ไม่ให้ทับกรอบชื่อตึกที่ทำไว้ใน Studio ถ้ากรอบนั้นอยู่ครึ่งล่างของจอ
	local info = Players.LocalPlayer:WaitForChild("PlayerGui"):WaitForChild("MainDisPlay"):WaitForChild("MainInfoFrame")

	EventBus:On(Events.LOCAL_PLAYER_CLICK_BUILDING, function(buildingId: any)
		local top = info.AbsolutePosition.Y
		if top > workspace.CurrentCamera.ViewportSize.Y / 2 then
			bar.Position = UDim2.new(0.5, 0, 0, top - 8)
		end
		self:_select(buildingId)
	end)
	-- nil = คลิกไม่โดนตึก
	EventBus:On(Events.LOCAL_MOVE_BUILDING, function(buildingId: string?)
		if not buildingId then
			self:_select(nil)
		end
	end)
	EventBus:On(Events.C2S_REQUEST_FINDING_RAID, function()
		self:_select(nil)
	end)
end

return BuildingPanelVisualize.new()
