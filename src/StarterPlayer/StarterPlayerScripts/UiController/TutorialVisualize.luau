--!strict
-- บทเรียนช่วงแรก: บอกสิ่งที่ควรทำถัดไปทีละอย่าง และชี้ปุ่มที่ต้องกด
-- ไม่มีใครเก็บว่าถึงขั้นไหนแล้ว: ขั้นปัจจุบันคือขั้นแรกที่เซฟบอกว่ายังไม่ได้ทำ คนเล่นมานานจึงไม่เห็นเลย
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local BaseStats = require(ReplicatedStorage.Shared.BaseStats)
local Events = require(ReplicatedStorage.Shared.Events)
local EventBus = require(ReplicatedStorage.SystemsShared.EventBus)
local RaidConfig = require(ReplicatedStorage.Shared.RaidConfig)
local Sounds = require(ReplicatedStorage.Utils.Sounds)
local Ui = require(ReplicatedStorage.Utils.Ui)

type Step = {
	Text: string,
	Targets: { string }, -- ชื่อปุ่มตามลำดับที่ต้องกด: ชี้อันท้ายสุดที่เห็นอยู่บนจอ
	IsDone: (save: any) -> boolean,
	IsRaid: boolean?, -- ให้เห็นระหว่าง raid ด้วย
}

local ARMY_SIZE = 15 -- พอให้ raid แรกชนะฐานของคอมพิวเตอร์แน่ๆ ดู tests/ComputerBase.test.luau

local function has(buildingType: string): (save: any) -> boolean
	return function(save: any)
		return BaseStats.Count(save.PlayerBuildings, buildingType) > 0
	end
end

-- เพิ่มขั้นใหม่ = เพิ่มหนึ่งช่องตรงนี้
local STEPS: { Step } = {
	{
		Text = "Open the shop and build an Aether Siphon. It makes Aethers, which you need for troops.",
		Targets = { "BuildingShop", "Resources", "AetherSiphon", "ConfirmBnt" },
		IsDone = has("AetherSiphon"),
	},
	{
		Text = `Open Army and train {ARMY_SIZE} Goblins.`,
		Targets = { "Army" },
		IsDone = function(save)
			return #save.Troops >= ARMY_SIZE or save.Raids > 0
		end,
	},
	{
		Text = "Time to raid! Pick a troop card, then tap the ground outside the enemy base to drop troops there.",
		Targets = { "RaidButton", "Troopcard" },
		IsDone = function(save)
			return save.Raids > 0
		end,
		IsRaid = true,
	},
	{
		Text = `After {RaidConfig.BEGINNER_RAIDS} raids, other players can raid you too. Build an Arcane Turret to protect your base.`,
		Targets = { "BuildingShop", "Defence", "ArcaneTurret", "ConfirmBnt" },
		IsDone = has("ArcaneTurret"),
	},
	{
		Text = "Save up and upgrade your Nexus to level 2. It unlocks new buildings. Tap your mines to collect, and win raids.",
		Targets = {},
		IsDone = function(save)
			return BaseStats.LevelOf(save.PlayerBuildings, "Nexus") >= 2
		end,
	},
}

local TutorialVisualize = {}
TutorialVisualize.__index = TutorialVisualize
function TutorialVisualize.new()
	local self = setmetatable({}, TutorialVisualize)
	self._PlayerDataController = nil
	self._BattleController = nil
	self._isHidden = false -- ผู้เล่นปิดเอง หรือเรียนจบแล้ว
	self._wasShown = false
	self._target = nil :: GuiButton?
	self._hint = {} :: { Instance }
	return self
end

function TutorialVisualize:SetDependencies(locator)
	self._PlayerDataController = locator:Get("PlayerDataController")
	self._BattleController = locator:Get("BattleController")
end

local function isShown(instance: Instance): boolean
	local current: Instance? = instance
	while current do
		if current:IsA("GuiObject") and not current.Visible then
			return false
		elseif current:IsA("LayerCollector") and not current.Enabled then
			return false
		end
		current = current.Parent
	end
	return true
end

-- ปุ่มที่ชี้อยู่ขึ้นมาหน้าปุ่มข้างๆ (มือจะได้ไม่โดนบัง) และขอบเข้มหลบให้ขอบทองที่กะพริบ
local function setPointed(target: GuiButton?, isPointed: boolean)
	if not target then
		return
	end
	target.ZIndex += if isPointed then 10 else -10
	local outline = target:FindFirstChild("Outline")
	if outline and outline:IsA("UIStroke") then
		outline.Enabled = not isPointed
	end
end

-- ขอบทองกะพริบ กับมือที่เด้งอยู่เหนือปุ่ม
local function point(target: GuiButton): { Instance }
	setPointed(target, true)
	local frame: UIStroke = Ui.new("UIStroke", target, {
		Name = "TutorialHint",
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
		Color = Ui.COLORS.Gold,
		Thickness = 3,
	})
	-- ในรายการที่เลื่อนได้ ของที่ยื่นออกนอกการ์ดโดนตัด: มือเล็กลงและอยู่บนรูปของการ์ด
	local isInList = target:FindFirstAncestorWhichIsA("ScrollingFrame") ~= nil
	local bottom = if isInList then 78 else 6
	local hand = Ui.icon(target, "Hand", if isInList then 42 else 56, {
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 0, bottom),
		ZIndex = 20,
	})
	if not GuiService.ReducedMotionEnabled then
		local pulse = TweenInfo.new(0.45, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true)
		TweenService:Create(frame, pulse, { Thickness = 6 }):Play()
		TweenService:Create(hand, pulse, { Position = UDim2.new(0.5, 0, 0, bottom - 14) }):Play()
	end
	return { frame, hand }
end

function TutorialVisualize:_pointAt(targets: { string })
	local target: GuiButton? = nil
	local step = 0
	if #targets > 0 then
		-- ไม่ใช้ FindFirstChild: ชื่อซ้ำกันได้ (Army เป็นทั้งปุ่มเมนูและแท็บในร้าน) ต้องเอาอันที่เห็นอยู่
		for _, button in Players.LocalPlayer:WaitForChild("PlayerGui"):GetDescendants() do
			local found = table.find(targets, button.Name) or 0
			if found > step and button:IsA("GuiButton") and isShown(button) then
				target, step = button, found
			end
		end
	end
	if target == self._target then
		return
	end

	setPointed(self._target, false)
	self._target = target
	for _, part in self._hint do
		part:Destroy()
	end
	self._hint = if target then point(target) else {}
end

-- nil = ไม่มีอะไรต้องสอนตอนนี้
function TutorialVisualize:_step(): (Step?, number)
	local save: any = self._PlayerDataController:GetAll()
	if not save or self._isHidden then
		return nil, 0
	end
	for index, step in STEPS do
		if not step.IsDone(save) then
			self._wasShown = true
			return if step.IsRaid or not self._BattleController:IsAway() then step else nil, index
		end
	end

	self._isHidden = true
	if self._wasShown then
		Ui.toast("Well done, you know the basics now!")
		Sounds.play("Win")
	end
	return nil, 0
end

function TutorialVisualize:_row(): Ui.Row?
	local step: Step?, index: number = self:_step()
	self:_pointAt(if step then step.Targets else {})
	if not step then
		return nil
	end
	return {
		Picture = Ui.picture("Units", "Knight", 1),
		Title = `Getting started {index}/{#STEPS}`,
		Text = step.Text,
		Buttons = {
			{
				Text = "Hide",
				Color = Ui.COLORS.Blue,
				OnClick = function()
					self._isHidden = true
					Ui.refresh()
				end,
			},
		},
	}
end

function TutorialVisualize:Start()
	-- ใต้แถบเงิน: ไม่ทับการ์ดคู่ต่อสู้ที่มุมซ้ายระหว่าง raid
	local panel = Ui.panel("Tutorial", 480, function()
		return self:_row()
	end)
	panel.AnchorPoint = Vector2.new(1, 0)
	panel.Position = UDim2.new(1, -14, 0, 24)

	EventBus:On(Events.LOCAL_TEST_BUILDING, Ui.refreshSoon) -- ชี้ปุ่มยืนยันทันทีที่เริ่มเลือกที่วาง
end

return TutorialVisualize.new()
