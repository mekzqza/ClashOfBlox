--!strict
-- แถบของตึกที่เลือกอยู่: ปุ่มของตึกนั้น และการ์ดข้อมูล (level ถัดไปได้อะไรเพิ่ม) ที่ปุ่ม Info เปิดปิด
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
local MOST_AT_ONCE = 125 -- อัปเกรดกำแพงครั้งเดียวได้เท่านี้: Others ของ C2S_BUILDING_ACTION บวกหลังที่แตะ
-- ตึกของกองทัพมีปุ่มเปิดหน้าต่างของมัน (TroopTrainingVisualize)
local ARMY_BUTTONS: { [string]: string } = {
	SummonAltar = "Train",
	SpellForge = "Train",
	HeroCamp = "Heroes",
	ArmyCamp = "Troops",
	SkillShrine = "Skills",
	RuneLab = "Research",
}

local BuildingPanelVisualize = {}
BuildingPanelVisualize.__index = BuildingPanelVisualize
function BuildingPanelVisualize.new()
	local self = setmetatable({}, BuildingPanelVisualize)
	self._PlayerDataController = nil
	self._BuildingController = nil
	self._selected = nil :: any -- BuildingId
	self._isInfoOpen = false -- เปิดค้างไว้ได้ แตะตึกอื่นก็ยังเปิดอยู่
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

-- กำลังเลือกที่วางกำแพงใหม่ count ชิ้น
local function newWalls(count: number): Ui.Row
	local cost: any = BuildingConfig:GetUpgradeCost(GameEnum:GetBuildingTypeIdByName("Wall"), 1)
	return {
		Title = if count == 1 then "New wall" else `{count} new walls`,
		Text = "Tap the grass where the row should end.",
		Amounts = { { Icon = cost.Resource, Text = Ui.number(count * cost.Amount) } },
	}
end

-- อัปเกรดหลังนี้พร้อมกับทุกหลังใน ids ที่ level เท่ากัน เท่าที่เงินพอ; nil = ได้แค่หลังเดียว
local function upgradeMany(buildings: BaseStats.Buildings, buildingId: string, ids: { [string]: any }): Ui.Button?
	local record = buildings[buildingId]
	local cost: any = BuildingConfig:GetUpgradeCost(record[FIELD.BuildingEnum], record[FIELD.BuildingLevel] + 1)
	local most = math.min(Ui.money[cost.Resource] // cost.Amount, MOST_AT_ONCE)
	local others: { string } = {}
	for id in ids do
		local other = buildings[id]
		if
			id ~= buildingId
			and #others + 1 < most
			and other
			and other[FIELD.BuildingEnum] == record[FIELD.BuildingEnum]
			and other[FIELD.BuildingLevel] == record[FIELD.BuildingLevel]
		then
			table.insert(others, id)
		end
	end
	if #others == 0 then
		return nil
	end
	local count = #others + 1
	local button = Ui.buy(`Upgrade {count}`, cost.Resource, count * cost.Amount, function()
		EventBus:Emit(Events.C2S_BUILDING_ACTION, { BuildingId = buildingId, Action = "Upgrade", Others = others })
	end)
	button.Icon = "Upgrade many"
	return button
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
		local moonstones: number? = BuildingConfig:GetBuildingDataByEnum(buildingEnum, 1).Moonstones
		local clear = ask(buildingId, "Clear")
		return {
			Picture = picture,
			Title = GameEnum.Display(buildingType),
			Text = if moonstones
				then "Dig it up, it's free. Your Skill Shrine needs Moonstones. A new one grows every 4 hours."
				else "Clear it for XP and maybe some Gems",
			Buttons = {
				if moonstones
					then { Text = "Dig", Amounts = { { Icon = "Moonstones", Text = `+{moonstones}` } }, OnClick = clear }
					else Ui.buy("Clear", price.Resource, price.Amount, clear),
			},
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
			then `Nexus {nexusNeeded}`
			else nil,
		OnUpgrade = ask(buildingId, "Upgrade"),
		OnFinishNow = ask(buildingId, "FinishNow"),
	})

	local buttons: { Ui.Button } = row.Buttons or {}
	local armyButton = ARMY_BUTTONS[buildingType]
	if armyButton then
		table.insert(buttons, 1, {
			Text = armyButton,
			OnClick = function()
				EventBus:Emit(Events.LOCAL_TOGGLE_UI, armyButton)
			end,
		})
	end
	if category == "Wall" then
		self:_addWallButtons(row, buttons, buildings, buildingId)
	end
	row.Buttons = buttons
	row.Text = (BuildingConfig:GetBuildingDataByEnum(buildingEnum, math.max(level, 1)) :: any).Description
	return row
end

-- แถบของกำแพง: เลือกทั้งแถว และอัปเกรดหลายชิ้นในครั้งเดียว
function BuildingPanelVisualize:_addWallButtons(
	row: Ui.Row,
	buttons: { Ui.Button },
	buildings: BaseStats.Buildings,
	buildingId: string
)
	local upgrade = buttons[#buttons]
	local canUpgrade = upgrade ~= nil and not upgrade.WhyNot
	local selected: { [string]: true } = self._BuildingController:GetRow()
	if selected[buildingId] then
		local count = 0
		for _ in selected do
			count += 1
		end
		row.Title = `Row of {count} walls`
		if canUpgrade then
			buttons[#buttons] = upgradeMany(buildings, buildingId, selected) or upgrade
		end
		table.insert(buttons, 1, {
			Text = "Turn",
			OnClick = function()
				self._BuildingController:TurnRow(buildingId)
			end,
		})
		return
	end
	local many = if canUpgrade then upgradeMany(buildings, buildingId, buildings) else nil
	if many then
		buttons[#buttons] = many
		table.insert(buttons, upgrade)
	end
	if #BaseStats.WallRow(buildings, buildingId) > 1 then
		table.insert(buttons, 1, {
			Text = "Select row",
			OnClick = function()
				self._BuildingController:SelectRow(buildingId)
			end,
		})
	end
end

-- ปุ่ม Info เปิดปิดการ์ดข้อมูล; แถบเวลาของงานที่ทำอยู่เห็นเสมอ
function BuildingPanelVisualize:_addInfo(row: Ui.Row)
	local buttons: { Ui.Button } = row.Buttons or {}
	table.insert(buttons, 1, {
		Text = "Info",
		OnClick = function()
			self._isInfoOpen = not self._isInfoOpen
			Ui.refresh()
		end,
	})
	for _, button in buttons do
		button.Icon = button.Icon or button.Text
	end
	row.Buttons = buttons
	if not self._isInfoOpen then
		row.Picture, row.Text, row.Amounts = nil, nil, nil
	end
end

function BuildingPanelVisualize:_select(buildingId: any)
	self._selected = buildingId
	Ui.refresh()
end

function BuildingPanelVisualize:Start()
	Ui.actionBar("BuildingPanel", WIDTH, function()
		local newCount: number = self._BuildingController:CountNewWalls()
		if newCount > 0 then
			return newWalls(newCount)
		end
		local row = self:_row()
		if row then
			self:_addInfo(row)
		end
		return row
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
