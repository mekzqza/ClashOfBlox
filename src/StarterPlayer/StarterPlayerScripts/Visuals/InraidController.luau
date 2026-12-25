--!strict
-- [[
-- เป็นตัวส่งสัญญานเริ่ม raid และจบ raid ให้กับ UI
-- และเป็นคนส่งสัญญานให้วาง Unit และ Spell battleController
-- ]]
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Kit = require(ReplicatedStorage.Shared.Kit)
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

-- มี Skill = การ์ดสกิลของฮีโร่ UnitEnum ที่ลงสนามไปแล้ว (TroopCount = 0, TroopLevel = level ของสกิล)
type TroopCard = TroopCardField & {
	Skill: string?,
	Button: TextButton,
	Outline: UIStroke,
	Count: TextLabel,
}

local CONFIG = {
	-- ครึ่ง cell คือ 2 studs เว้นขอบไว้กัน unit เบียดเข้า cell ข้าง
	MAX_DEPLOY_OFFSET = 1.5,

	CARD = Vector2.new(84, 100),
	GAP = 9,
	RAISED = 12, -- การ์ดที่เลือกอยู่สูงกว่าเพื่อน
	SIDE = 154, -- ที่ของปุ่มสองข้าง (RaidHudVisualize)
	SKILL_CHECK = 0.2, -- วินาที; การ์ดสกิลเป็นสีเทาเมื่อฮีโร่ล้ม
}

local InraidController = {}
InraidController.__index = InraidController
function InraidController.new()
	local self = setmetatable({}, InraidController)
	self._inraid = false
	self._cards = {} :: { TroopCard } -- เรียงตามที่เห็น
	self._kits = {} :: Kit.Kits
	self._skillThread = nil :: thread?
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

local function colorOf(unitEnum: number, skill: string?): Color3
	if skill then
		return Ui.COLORS.Green
	elseif UnitConfig.IsHero(unitEnum) then
		return Ui.COLORS.Gold
	end
	return if UnitConfig.SpellOf(unitEnum) then Ui.COLORS.Orange else Ui.COLORS.Aethers
end

-- การ์ดที่เลือกอยู่ยกขึ้นและมีขอบทอง การ์ดที่วางหมดหรือใช้ไม่ได้แล้วเป็นสีเทา
function InraidController:_drawCard(card: TroopCard)
	local isSelected = card == self._selected
	local isReady: boolean = if card.Skill then self._BattleController:CanUseSkill(card.Skill) else card.TroopCount > 0
	local index = table.find(self._cards, card) :: number
	card.Button.Position =
		UDim2.fromOffset(4 + (index - 1) * (CONFIG.CARD.X + CONFIG.GAP), if isSelected then 2 else 2 + CONFIG.RAISED)
	card.Outline.Color = if isSelected then Ui.COLORS.Gold else Ui.COLORS.Ink
	card.Outline.Thickness = if isSelected then 4 else 2
	card.Count.Text = if not card.Skill then `x{card.TroopCount}` elseif isReady then "Ready" else ""
	Ui.paint(card.Button, if isReady then colorOf(card.UnitEnum, card.Skill) else Ui.COLORS.Off)
end

-- จัดที่ใหม่หลังจำนวนการ์ดเปลี่ยน
function InraidController:_arrange()
	local width = #self._cards * (CONFIG.CARD.X + CONFIG.GAP) - CONFIG.GAP + 8
	self._tray.Size = UDim2.new(0, width, 1, 0)
	self._tray.Parent.CanvasSize = UDim2.fromOffset(width, 0)
	for _, card in self._cards do
		self:_drawCard(card)
	end
end

function InraidController:_select(card: TroopCard)
	local previous: TroopCard? = self._selected
	self._selected = card
	if previous then
		self:_drawCard(previous)
	end
	self:_drawCard(card)
end

-- skill = การ์ดสกิลชื่อนี้ แทนการ์ดทหาร
function InraidController:RegisterUnitCard(unit: TroopCardField, index: number, skill: string?)
	local unitType = GameEum:GetUnitTypeById(unit.UnitEnum)
	local size, color = CONFIG.CARD, colorOf(unit.UnitEnum, skill)
	local button, face = Ui.button(self._tray, color, 12, {
		Name = skill or "Troopcard", -- บทเรียน (TutorialVisualize) ชี้การ์ดทหารจากชื่อนี้
		Size = UDim2.fromOffset(size.X, size.Y),
	})
	local photo = Ui.photo(face, { Position = UDim2.fromOffset(5, 5), Size = UDim2.fromOffset(size.X - 10, 68) })
	photo.Frame.BackgroundColor3 = color:Lerp(Ui.COLORS.White, 0.72)
	Ui.setPhoto(
		photo,
		if skill then Ui.skill(skill, unit.TroopLevel) else Ui.picture("Units", unitType, unit.TroopLevel)
	)
	local count = Ui.label(face, {
		Name = "Count",
		Position = UDim2.fromOffset(9, 7),
		Size = UDim2.new(1, -18, 0, 20),
		TextSize = 20,
		TextXAlignment = Enum.TextXAlignment.Left,
	}, 2)
	Ui.levelStar(face, 26, { Position = UDim2.fromOffset(4, 48) })(unit.TroopLevel)
	local name = GameEum.Display(skill or unitType)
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
		Skill = skill,
		Button = button,
		Outline = button:FindFirstChild("Outline") :: UIStroke,
		Count = count,
	}
	table.insert(self._cards, index, card)
	button.Activated:Connect(function()
		if skill then
			EventBus:Emit(Events.LOCAL_USE_SKILL, skill)
			self:_drawCard(card)
		else
			self:_select(card)
		end
	end)
end

-- ฮีโร่ลงสนามแล้ว: การ์ดของมันกลายเป็นการ์ดสกิล อันละใบ
function InraidController:_showSkills(card: TroopCard)
	local kit: Kit.Kit? = self._kits[GameEum:GetUnitTypeById(card.UnitEnum)]
	if not kit or #kit.Skills == 0 then
		return
	end
	local index = table.find(self._cards, card) :: number
	table.remove(self._cards, index)
	card.Button:Destroy()
	self._selected = nil
	for order, skill in kit.Skills do
		local field = { UnitEnum = card.UnitEnum, TroopCount = 0, TroopLevel = skill.Level }
		self:RegisterUnitCard(field, index + order - 1, skill.Name)
	end
	self:_arrange()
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
	local skillThread: thread? = self._skillThread
	if skillThread then
		task.cancel(skillThread)
		self._skillThread = nil
	end
	Ui.setShown(self._canvas, false)
end

function InraidController:_raidStart(troops: { TroopCardField }, kits: Kit.Kits?)
	self:RaidEnd() -- เปลี่ยนคู่ต่อสู้: การ์ดชุดเก่ายังอยู่
	self._inraid = true
	self._kits = kits or {}
	for index, unit in troops do
		self:RegisterUnitCard(unit, index)
	end
	self:_arrange()
	Ui.setShown(self._canvas, true)
	self._skillThread = task.spawn(function()
		while true do
			task.wait(CONFIG.SKILL_CHECK)
			for _, card in self._cards do
				if card.Skill then
					self:_drawCard(card)
				end
			end
		end
	end)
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
	EventBus:On(Events.LOCAL_RAID_FOUND, function(data: { Troops: { TroopCardField }, Kits: Kit.Kits? })
		self:_raidStart(data.Troops, data.Kits)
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
		if UnitConfig.IsHero(card.UnitEnum) then
			self:_showSkills(card)
		end
	end)
end

return InraidController.new()
