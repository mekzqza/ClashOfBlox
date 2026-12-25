--!strict
-- กระเป๋าของผู้เล่น: ไอเทมทุกชิ้นในเกมอยู่ทางซ้าย ชิ้นที่แตะกับทุกคนที่ใส่ได้อยู่ทางขวา
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local GameEnum = require(ReplicatedStorage.Shared.GameEnum)
local ItemConfig = require(ReplicatedStorage.Shared.ItemConfig)
local ItemUi = require(ReplicatedStorage.Utils.ItemUi)
local Ui = require(ReplicatedStorage.Utils.Ui)
local UnitPage = require(ReplicatedStorage.Utils.UnitPage)

local LEFT = 330 -- การ์ดเล็กแถวละสี่ใบ
local RIGHT = Ui.rowWidth(UnitPage.WIDTH) - LEFT - 10

local BagVisualize = {}
BagVisualize.__index = BagVisualize
function BagVisualize.new()
	local self = setmetatable({}, BagVisualize)
	self._PlayerDataController = nil
	self._picked = nil :: string? -- nil = เลือกให้เอง
	return self
end

function BagVisualize:SetDependencies(locator)
	self._PlayerDataController = locator:Get("PlayerDataController")
end

function BagVisualize:_save(): any
	return self._PlayerDataController:GetAll() or {}
end

-- ชิ้นที่มีแต่ยังไม่มีใครใส่
function BagVisualize:_unused(): { string }
	local owned: ItemConfig.Owned = self:_save().Items or {}
	local names: { string } = {}
	for _, name in ItemConfig.ALL do
		if owned[name] and not owned[name].On then
			table.insert(names, name)
		end
	end
	return names
end

function BagVisualize:_wear(name: string, unitEnum: number)
	self._picked = name -- ใส่แล้วยังดูชิ้นเดิมต่อ
	ItemUi.Wear(name, unitEnum)
end

-- ทุกคนที่ผู้เล่นมีแล้วและใส่ชิ้นนี้ได้; มุมบนขวา = ของที่ช่องนั้นตอนนี้ ซึ่งจะกลับมาอยู่ในกระเป๋า
function BagVisualize:_wearerCards(save: any, name: string): { Ui.Card }
	local cards: { Ui.Card } = {}
	for _, unitEnum in UnitPage.UNITS do
		local unitType, level = GameEnum:GetUnitTypeById(unitEnum), UnitPage.LevelOf(save, unitEnum)
		local slot = ItemConfig.SlotOf(unitType, name)
		if slot and not UnitPage.Missing(save, unitEnum, 1) then
			local isOn = save.Items[name].On == unitType
			table.insert(cards, {
				Name = `Give {unitType}`,
				Shape = "Small",
				Title = GameEnum.Display(unitType),
				Picture = Ui.picture("Units", unitType, level),
				Color = if isOn then Ui.COLORS.Green else Ui.COLORS.Crystals,
				Level = level,
				Badge = if isOn then "On" else nil,
				Icon = if isOn then nil else ItemConfig.WornBy(save.Items, unitType)[slot],
				OnClick = function()
					self:_wear(name, if isOn then 0 else unitEnum)
				end,
			})
		end
	end
	return cards
end

function BagVisualize:_rows(): { Ui.Row }
	local save = self:_save()
	local owned: ItemConfig.Owned = save.Items or {}
	local first: string? = self:_unused()[1]
	local found = 0
	for _, name in ItemConfig.ALL do
		if owned[name] then
			found += 1
			first = first or name
		end
	end
	local picked: string = self._picked or first or ItemConfig.ALL[1]
	local cards: { Ui.Card } = {}
	for _, name in ItemConfig.ALL do
		table.insert(
			cards,
			ItemUi.Card(save, name, nil, name == picked, function()
				self._picked = name
				Ui.refresh()
			end)
		)
	end
	local left: { Ui.Row } = {
		{
			IsTitle = true,
			IsSmall = true,
			Title = "Found",
			Amounts = { { Icon = "Items", Text = `{found}/{#ItemConfig.ALL}` } },
		},
		{ Cards = cards, Well = "" },
	}

	local item = owned[picked]
	local takeOff: Ui.Button = {
		Text = "Unequip",
		Color = Ui.COLORS.Red,
		OnClick = function()
			self:_wear(picked, 0)
		end,
	}
	local right: { Ui.Row } = { ItemUi.Row(save, picked, if item and item.On then { takeOff } else {}) }
	if item then
		local wearers: { Ui.Card } = self:_wearerCards(save, picked)
		table.insert(right, { IsTitle = true, IsSmall = true, Title = "Who gets it?" })
		table.insert(right, { Cards = wearers, Well = "" })
		for _, card in wearers do
			if card.Icon then
				table.insert(right, {
					IsTitle = true,
					Text = "The small picture is the item they use now. It goes back into your bag.",
				})
				break
			end
		end
	end
	return { { Columns = { { Width = LEFT, Rows = left }, { Width = RIGHT, Rows = right } } } }
end

function BagVisualize:Start()
	-- ชื่อต้องไม่ซ้ำกับปุ่ม "Bag": บทเรียน (TutorialVisualize) หาปุ่มจากชื่อ
	local window = Ui.window("Your Bag", function()
		return self:_rows()
	end, nil, UnitPage.WIDTH)
	Ui.menuButton("Bag", function()
		return "Bag", #self:_unused()
	end, function()
		self._picked = nil
		window.Toggle()
	end)
end

return BagVisualize.new()
