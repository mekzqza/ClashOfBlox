--!strict
-- [[
-- เป็นตัวส่งสัญญานเริ่ม raid และจบ raid ให้กับ UI
-- และเป็นคนส่งสัญญานให้วาง Unit และ Spell battleController
-- ]]
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UnitConfig = require(ReplicatedStorage.Shared.UnitConfig)
local GameEum = require(ReplicatedStorage.Shared.GameEnum)
local Events = require(ReplicatedStorage.Shared.Events)
local EventBus = require(ReplicatedStorage.SystemsShared.EventBus)
local Ui = require(ReplicatedStorage.Utils.Ui)

export type TroopCardField = {
	UnitEnum: number,
	TroopCount: number,
	TroopLevel: number,
}

type TroopCard = TroopCardField & { Button: TextButton, Outline: UIStroke, Count: TextLabel, X: number }

local CONFIG = {
	-- ครึ่ง cell คือ 2 studs เว้นขอบไว้กัน unit เบียดเข้า cell ข้าง
	MAX_DEPLOY_OFFSET = 1.5,

	CARD = Vector2.new(84, 100),
	GAP = 9,
	RAISED = 12, -- การ์ดที่เลือกอยู่สูงกว่าเพื่อน
	SIDE = 154, -- ที่ของปุ่มสองข้าง (RaidHudVisualize)
}

local InraidController = {}
InraidController.__index = InraidController
function InraidController.new()
	local self = setmetatable({}, InraidController)
	self._inraid = false
	self._cards = {} :: { [number]: TroopCard } -- key = UnitEnum
	self._selected = nil :: TroopCard?

	-- Ui
	self._canvas = nil
	self._tray = nil

	--dependencry
	self._BattleController = nil
	return self
end

function InraidController:SetDependencies(locator)
	self._BattleController = locator:Get("BattleController")
end

local function colorOf(unitEnum: number): Color3
	if UnitConfig.IsHero(unitEnum) then
		return Ui.COLORS.Gold
	end
	return if UnitConfig.SpellOf(unitEnum) then Ui.COLORS.Orange else Ui.COLORS.Aethers
end

-- การ์ดที่เลือกอยู่ยกขึ้นและมีขอบทอง การ์ดที่วางหมดแล้วเป็นสีเทา
function InraidController:_drawCard(card: TroopCard)
	local isSelected, isEmpty = card == self._selected, card.TroopCount <= 0
	card.Button.Position = UDim2.fromOffset(card.X, if isSelected then 2 else 2 + CONFIG.RAISED)
	card.Outline.Color = if isSelected then Ui.COLORS.Gold else Ui.COLORS.Ink
	card.Outline.Thickness = if isSelected then 4 else 2
	card.Count.Text = `x{card.TroopCount}`
	Ui.paint(card.Button, if isEmpty then Ui.COLORS.Off else colorOf(card.UnitEnum))
end

function InraidController:_select(card: TroopCard)
	local previous: TroopCard? = self._selected
	self._selected = card
	if previous then
		self:_drawCard(previous)
	end
	self:_drawCard(card)
end

function InraidController:RegisterUnitCard(unit: TroopCardField, index: number)
	local unitType = GameEum:GetUnitTypeById(unit.UnitEnum)
	local size = CONFIG.CARD
	local button, face = Ui.button(self._tray, colorOf(unit.UnitEnum), 12, {
		Name = "Troopcard", -- บทเรียน (TutorialVisualize) ชี้การ์ดจากชื่อนี้
		LayoutOrder = index,
		Size = UDim2.fromOffset(size.X, size.Y),
	})
	local photo = Ui.photo(face, { Position = UDim2.fromOffset(5, 5), Size = UDim2.new(1, -10, 0, 68) })
	photo.Frame.BackgroundColor3 = colorOf(unit.UnitEnum):Lerp(Ui.COLORS.White, 0.72)
	Ui.setPhoto(photo, Ui.picture("Units", unitType, unit.TroopLevel))
	local count = Ui.label(face, {
		Name = "Count",
		Position = UDim2.fromOffset(9, 7),
		Size = UDim2.new(1, -18, 0, 20),
		TextSize = 20,
		TextXAlignment = Enum.TextXAlignment.Left,
	}, 2)
	Ui.levelStar(face, 26, { Position = UDim2.fromOffset(4, 48) })(unit.TroopLevel)
	local name = GameEum.Display(unitType)
	Ui.label(face, {
		Name = "UnitName",
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 3, 1, -4),
		Size = UDim2.new(1, -6, 0, 15),
		Text = name,
		TextSize = Ui.fittingSize(name, 14, size.X - 8),
	}, 1.5)

	local card: TroopCard = {
		UnitEnum = unit.UnitEnum,
		TroopCount = unit.TroopCount,
		TroopLevel = unit.TroopLevel,
		Button = button,
		Outline = button:FindFirstChild("Outline") :: UIStroke,
		Count = count,
		X = 4 + (index - 1) * (size.X + CONFIG.GAP),
	}
	self._cards[unit.UnitEnum] = card
	self:_drawCard(card)
	button.Activated:Connect(function()
		self:_select(card)
	end)
end

-- ทหารที่ยังไม่ได้วาง รวมทุกการ์ด
function InraidController:_troopsLeft(): number
	local total = 0
	for _, card in self._cards do
		total += card.TroopCount
	end
	return total
end

function InraidController:RaidEnd()
	self._inraid = false
	self._selected = nil
	for _, card in self._cards do
		card.Button:Destroy()
	end
	self._cards = {}
	Ui.setShown(self._canvas, false)
end

function InraidController:_raidStart(troops: { TroopCardField })
	self:RaidEnd() -- เปลี่ยนคู่ต่อสู้: การ์ดชุดเก่ายังอยู่
	self._inraid = true
	for index, unit in troops do
		self:RegisterUnitCard(unit, index)
	end
	local width = #troops * (CONFIG.CARD.X + CONFIG.GAP) - CONFIG.GAP + 8
	self._tray.Size = UDim2.new(0, width, 1, 0)
	self._tray.Parent.CanvasSize = UDim2.fromOffset(width, 0)
	Ui.setShown(self._canvas, true)
end

function InraidController:Init()
	self._canvas = Ui.screen("Troops", 6)
	Ui.setShown(self._canvas, false)
	local list = Ui.new("ScrollingFrame", self._canvas, {
		Name = "List",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -8),
		Size = UDim2.new(1, -2 * CONFIG.SIDE, 0, CONFIG.CARD.Y + CONFIG.RAISED + 10),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 5,
		ScrollBarImageColor3 = Ui.COLORS.White,
		ScrollingDirection = Enum.ScrollingDirection.X,
	})
	-- อยู่กลางเมื่อมีการ์ดน้อย เลื่อนได้เมื่อมีเยอะ
	self._tray = Ui.new("Frame", list, {
		Name = "Tray",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0),
		BackgroundTransparency = 1,
	})
end

function InraidController:Start()
	EventBus:On(Events.LOCAL_RAID_ENDED, function()
		self:RaidEnd()
	end)
	EventBus:On(Events.LOCAL_RAID_FOUND, function(data: { Troops: { TroopCardField } })
		self:_raidStart(data.Troops)
	end)

	EventBus:On(Events.LOCAL_GROUND_TAP, function(hitPosition)
		local card: TroopCard? = self._selected
		if not self._inraid or not card or card.TroopCount <= 0 then
			return
		end

		local gridX, gridZ = self._BattleController:GetFootPrintStart(hitPosition, 1, 1)
		if not self._BattleController:CanDeploy(gridX, gridZ, card.UnitEnum) then
			Ui.toast("Drop troops further away from buildings and walls")
			self._BattleController:FlashNoDropZone()
			return
		end
		local cellCenter = self._BattleController:GridCoordsToWorld(gridX, gridZ, 1, 1)
		local offset = Vector3.new(
			math.clamp(hitPosition.X - cellCenter.X, -CONFIG.MAX_DEPLOY_OFFSET, CONFIG.MAX_DEPLOY_OFFSET),
			0,
			math.clamp(hitPosition.Z - cellCenter.Z, -CONFIG.MAX_DEPLOY_OFFSET, CONFIG.MAX_DEPLOY_OFFSET)
		)

		card.TroopCount -= 1
		self:_drawCard(card)
		EventBus:Emit(Events.LOCAL_DEPLOY_UNIT, {
			UnitEnum = card.UnitEnum,
			UnitLevel = card.TroopLevel,
			GirdPosition = { GridX = gridX, GridZ = gridZ },
			Offset = offset,
			TroopsLeft = self:_troopsLeft(),
		})
	end)
end

return InraidController.new()
