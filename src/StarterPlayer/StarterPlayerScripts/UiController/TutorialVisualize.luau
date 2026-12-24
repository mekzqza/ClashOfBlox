--!strict
-- บทเรียนช่วงแรก: บอกสิ่งที่ควรทำถัดไปทีละอย่าง และล้อมกรอบปุ่มที่ต้องกด
-- ไม่มีใครเก็บว่าถึงขั้นไหนแล้ว: ขั้นปัจจุบันคือขั้นแรกที่เซฟบอกว่ายังไม่ได้ทำ คนเล่นมานานจึงไม่เห็นเลย
local ReplicatedStorage = game:GetService("ReplicatedStorage")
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
	Targets: { string }, -- ชื่อปุ่มตามลำดับที่ต้องกด: ล้อมกรอบอันท้ายสุดที่เห็นอยู่บนจอ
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
		Text = "Open the shop and build an Aether Siphon.\nIt makes Aethers, which you need for troops.",
		Targets = { "BuildingShop", "AetherSiphon", "ConfirmBnt" },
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
		Text = "Time to raid! Pick a troop card, then tap the ground\noutside the enemy base to drop troops there.",
		Targets = { "RaidButton", "Troopcard" },
		IsDone = function(save)
			return save.Raids > 0
		end,
		IsRaid = true,
	},
	{
		Text = `After {RaidConfig.BEGINNER_RAIDS} raids, other players can raid you too.\nBuild an Arcane Turret to protect your base.`,
		Targets = { "BuildingShop", "ArcaneTurret", "ConfirmBnt" },
		IsDone = has("ArcaneTurret"),
	},
	{
		Text = "Save up and upgrade your Nexus to level 2. It unlocks\nnew buildings. Tap your mines to collect, and win raids.",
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
	self._target = nil :: Instance?
	self._hint = nil :: UIStroke?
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

-- ขอบเข้มของปุ่มหลบให้ขอบทองที่กะพริบ
local function setOutline(target: Instance?, isOn: boolean)
	local outline = target and target:FindFirstChild("Outline")
	if outline and outline:IsA("UIStroke") then
		outline.Enabled = isOn
	end
end

local function frame(target: Instance): UIStroke
	setOutline(target, false)
	local hint: UIStroke = Ui.new("UIStroke", target, {
		Name = "TutorialHint",
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
		Color = Ui.COLORS.Gold,
		Thickness = 2,
	})
	local pulse = TweenInfo.new(0.5, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true)
	TweenService:Create(hint, pulse, { Thickness = 6 }):Play()
	return hint
end

function TutorialVisualize:_pointAt(targets: { string })
	local gui = Players.LocalPlayer:WaitForChild("PlayerGui")
	local target: Instance? = nil
	for _, name in targets do
		local found = gui:FindFirstChild(name, true)
		if found and isShown(found) then
			target = found
		end
	end
	if target == self._target then
		return
	end

	setOutline(self._target, true)
	self._target = target
	local old: UIStroke? = self._hint
	if old then
		old:Destroy()
	end
	self._hint = if target then frame(target) else nil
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
		Text = `Getting started {index}/{#STEPS}\n{step.Text}`,
		Buttons = {
			{
				Text = "Hide",
				OnClick = function()
					self._isHidden = true
					Ui.refresh()
				end,
			},
		},
	}
end

function TutorialVisualize:Start()
	local bar = Ui.bar("Tutorial", function()
		return self:_row()
	end)
	bar.AnchorPoint = Vector2.new(0.5, 0)
	bar.Position = UDim2.new(0.5, 0, 0, 120) -- ใต้ข้อความแจ้งและแถบ raid

	-- ปุ่มที่ต้องกดเปลี่ยนไปทันทีที่หน้าจอเปลี่ยน ไม่รอรอบวาดทุกวินาที
	for _, event in
		{ Events.LOCAL_TOGGLE_UI, Events.LOCAL_TEST_BUILDING, Events.LOCAL_MODE_CHANGED, Events.LOCAL_RAID_FOUND }
	do
		EventBus:On(event, function()
			task.defer(Ui.refresh)
		end)
	end
end

return TutorialVisualize.new()
