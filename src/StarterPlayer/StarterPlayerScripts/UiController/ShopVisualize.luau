--!strict
-- ร้านขายตึก: หมวดละหนึ่งแท็บ ตึกละหนึ่งการ์ด; แตะการ์ด = เลือกที่วาง (BuildingController)
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local BaseStats = require(ReplicatedStorage.Shared.BaseStats)
local BuildingConfig = require(ReplicatedStorage.Shared.BuildingConfig)
local GameEnum = require(ReplicatedStorage.Shared.GameEnum)
local TownHallConfig = require(ReplicatedStorage.Shared.TownHallConfig)
local Events = require(ReplicatedStorage.Shared.Events)
local EventBus = require(ReplicatedStorage.SystemsShared.EventBus)
local Ui = require(ReplicatedStorage.Utils.Ui)

type Tab = { Name: string, Color: Color3, Categories: { string } }
local TABS: { Tab } = {
	{ Name = "Resources", Color = Ui.COLORS.Blue, Categories = { "Resources" } },
	{ Name = "Army", Color = Ui.COLORS.Aethers, Categories = { "Army" } },
	{ Name = "Defence", Color = Ui.COLORS.Orange, Categories = { "Defence", "Wall" } },
	{ Name = "Traps", Color = Ui.COLORS.Red, Categories = { "Trap" } },
	{ Name = "Decorations", Color = Ui.COLORS.Gems, Categories = { "Decoration" } },
}

local ShopVisualize = {}
ShopVisualize.__index = ShopVisualize
function ShopVisualize.new()
	local self = setmetatable({}, ShopVisualize)
	self._PlayerDataController = nil
	self._tab = TABS[1].Name
	return self
end

function ShopVisualize:SetDependencies(locator)
	self._PlayerDataController = locator:Get("PlayerDataController")
end

function ShopVisualize:_card(buildingType: string, color: Color3): Ui.Card
	local buildings = self._PlayerDataController:Get("PlayerBuildings") or {}
	local nexusLevel = BaseStats.LevelOf(buildings, "Nexus")
	local count, maxCount = BaseStats.Count(buildings, buildingType), TownHallConfig.MaxCount(buildingType, nexusLevel)
	local nexusNeeded = TownHallConfig.NexusNeeded(buildingType, count + 1, 1)
	local data: any = BuildingConfig:GetBuildingData(buildingType, 1)
	local cost: any = BuildingConfig:GetUpgradeCost(GameEnum:GetBuildingTypeIdByName(buildingType), 1)
	local offer = Ui.buy(nil, cost.Resource, cost.Amount, function()
		Ui.closeWindow()
		EventBus:Emit(Events.LOCAL_TEST_BUILDING, buildingType)
	end)

	local card: Ui.Card = {
		Name = buildingType,
		Title = GameEnum.Display(buildingType),
		Picture = Ui.picture("Structure", buildingType, 1),
		Color = color,
		Count = if maxCount > 0 then `{count}/{maxCount}` else nil,
		Badge = if data.UpgradeTime > 0 then Ui.time(data.UpgradeTime) else nil,
		Info = data.Description,
		Amounts = offer.Amounts,
		WhyNot = offer.WhyNot,
		OnClick = offer.OnClick,
	}
	if not nexusNeeded then
		card.Amounts = { { Text = "All built" } }
		card.WhyNot = "You can't build more of these"
		card.IsOff = true
	elseif nexusNeeded > nexusLevel then
		card.Amounts = { { Icon = "Lock", Text = `Nexus {nexusNeeded}` } }
		card.WhyNot = `You need a level {nexusNeeded} Nexus first`
		card.IsOff = true
	end
	return card
end

-- การ์ดของหมวดนี้ ที่สร้างได้ตอนนี้มาก่อน
function ShopVisualize:_cards(categories: { string }, color: Color3): { Ui.Card }
	local open: { Ui.Card }, closed: { Ui.Card } = {}, {}
	for buildingEnum = 1, GameEnum.BUILDINGS do
		local buildingType = GameEnum:GetBuildingTypeById(buildingEnum)
		local isForSale = buildingType ~= "Nexus" and TownHallConfig.NexusNeeded(buildingType, 1, 1) ~= nil
		if isForSale and table.find(categories, BuildingConfig:GetCategoryByEnum(buildingEnum) :: any) then
			local card = self:_card(buildingType, color)
			table.insert(if card.IsOff then closed else open, card)
		end
	end
	return table.move(closed, 1, #closed, #open + 1, open)
end

-- ซื้อได้ตอนนี้กี่ชนิด; ของตกแต่งไม่นับ จุดแดงไว้บอกสิ่งที่ช่วยฐานได้จริง
function ShopVisualize:_buyable(tab: Tab): number
	local count = 0
	if tab.Name ~= "Decorations" then
		for _, card in self:_cards(tab.Categories, tab.Color) do
			count += if card.WhyNot then 0 else 1
		end
	end
	return count
end

function ShopVisualize:_rows(): { Ui.Row }
	local names: { string }, shown: { Ui.Card } = {}, {}
	for index, tab in TABS do
		names[index] = tab.Name
		if tab.Name == self._tab then
			shown = self:_cards(tab.Categories, tab.Color)
		end
	end
	local tabs = Ui.tabs(names, self._tab, function(name)
		self._tab = name
	end)
	for index, tab in tabs.Tabs :: { Ui.Tab } do
		tab.Badge = self:_buyable(TABS[index])
		tab.Name = if tab.Text == "Army" then "ArmyTab" else nil -- ปุ่มเมนูชื่อ Army แล้ว
	end
	return { tabs, { Cards = shown } }
end

function ShopVisualize:Start()
	local window = Ui.window("Shop", function()
		return self:_rows()
	end)
	Ui.menuButton("BuildingShop", function()
		local count = 0
		for _, tab in TABS do
			count += self:_buyable(tab)
		end
		return "Shop", count
	end, window.Toggle)
	-- วางกำแพงไปหนึ่งชิ้น: ยังซื้อได้อีกก็ให้วางต่อเลย
	EventBus:On(Events.LOCAL_WALL_PLACED, function(buildingType: string)
		if not self:_card(buildingType, Ui.COLORS.Blue).WhyNot then
			EventBus:Emit(Events.LOCAL_TEST_BUILDING, buildingType)
		end
	end)
end

return ShopVisualize.new()
