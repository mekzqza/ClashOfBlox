--!strict
-- บทเรียนช่วงแรก: บอกสิ่งที่ควรทำถัดไปทีละอย่าง และชี้ปุ่มที่ต้องกด หรือตึกที่ต้องแตะ
-- ไม่มีใครเก็บว่าถึงขั้นไหนแล้ว: ขั้นปัจจุบันคือขั้นแรกที่เซฟบอกว่ายังไม่ได้ทำ คนเล่นมานานจึงไม่เห็นเลย
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local BaseStats = require(ReplicatedStorage.Shared.BaseStats)
local BuildingConfig = require(ReplicatedStorage.Shared.BuildingConfig)
local GameEnum = require(ReplicatedStorage.Shared.GameEnum)
local Events = require(ReplicatedStorage.Shared.Events)
local EventBus = require(ReplicatedStorage.SystemsShared.EventBus)
local RaidConfig = require(ReplicatedStorage.Shared.RaidConfig)
local SkillConfig = require(ReplicatedStorage.Shared.SkillConfig)
local Sounds = require(ReplicatedStorage.Utils.Sounds)
local Ui = require(ReplicatedStorage.Utils.Ui)

type Step = {
	Text: string,
	Targets: { string }?, -- ชื่อปุ่มตามลำดับที่ต้องกด: ชี้อันท้ายสุดที่เห็นอยู่บนจอ
	Building: ((save: any) -> string?)?, -- ชี้ตึกชนิดนี้ในฐาน; nil = ตอนนี้ยังไม่ต้องชี้
	IsDone: (save: any) -> boolean,
	IsRaid: boolean?, -- ให้เห็นระหว่าง raid ด้วย
}

local ARMY_SIZE = 15 -- พอให้ raid แรกชนะฐานของคอมพิวเตอร์แน่ๆ ดู tests/ComputerBase.test.luau
local HAND_ROOM = Vector2.new(80, 92) -- ป้ายที่ใส่มือเหนือตึก

local function has(buildingType: string): (save: any) -> boolean
	return function(save: any)
		return BaseStats.Count(save.PlayerBuildings, buildingType) > 0
	end
end

local function hasLevel(buildingType: string, level: number): (save: any) -> boolean
	return function(save: any)
		return BaseStats.LevelOf(save.PlayerBuildings, buildingType) >= level
	end
end

-- ชี้เมื่อมีเงินพอแล้วเท่านั้น ระหว่างเก็บเงินไม่ต้องกวน
local function whenAffordable(buildingType: string, level: number): (save: any) -> string?
	return function(save: any)
		local cost: any = BuildingConfig:GetUpgradeCost(GameEnum:GetBuildingTypeIdByName(buildingType), level)
		return if save[cost.Resource] >= cost.Amount then buildingType else nil
	end
end

-- เพิ่มขั้นใหม่ = เพิ่มหนึ่งช่องตรงนี้
local STEPS: { Step } = {
	{
		Text = "Welcome to your village! Tap the Crystal Mine to collect the Crystals it dug up.",
		Building = function()
			return "CrystalMine"
		end,
		IsDone = function(save)
			-- เหมืองแรกในเซฟใหม่มีเวลานี้เป็น 1 จนกว่าจะเก็บครั้งแรก ดู _DEFAULT_DATA ใน PlayerDataService
			for _, record in save.PlayerBuildings do
				if record[BaseStats.FIELD.LastCollectedTime] == 1 then
					return false
				end
			end
			return true
		end,
	},
	{
		Text = "Open the shop and build an Aether Siphon. It makes Aethers, which you need for troops.",
		Targets = { "BuildingShop", "Resources", "AetherSiphon", "ConfirmBnt" },
		IsDone = has("AetherSiphon"),
	},
	{
		Text = `Open Army and train {ARMY_SIZE} Goblins.`,
		Targets = { "Army", "Train", "Goblin" },
		IsDone = function(save)
			return #save.Troops >= ARMY_SIZE or save.Raids > 0
		end,
	},
	{
		Text = "Time to raid! Press Attack!, pick a troop card, then tap the ground outside the enemy base to drop troops there.",
		Targets = { "RaidButton", "My army", "Attack!", "Troopcard" },
		IsDone = function(save)
			return save.Raids > 0
		end,
		IsRaid = true,
	},
	{
		Text = "You found an item in that raid. Open your Bag and tap who gets it: it makes them stronger.",
		Targets = { "Bag", "Give Goblin" },
		IsDone = function(save)
			for _, item in save.Items do
				if item.On then
					return true
				end
			end
			return next(save.Items) == nil or has("ArcaneTurret")(save) -- ขั้นต่อไปทำแล้ว = ไม่ใช่มือใหม่ แค่ถอดของ
		end,
	},
	{
		Text = `After {RaidConfig.BEGINNER_RAIDS} raids, other players can raid you too. Build an Arcane Turret to protect your base.`,
		Targets = { "BuildingShop", "Defence", "ArcaneTurret", "ConfirmBnt" },
		IsDone = has("ArcaneTurret"),
	},
	{
		Text = "Save up for Nexus level 2: it unlocks new buildings. Collect from your mines and win raids, then tap the Nexus.",
		Building = whenAffordable("Nexus", 2),
		IsDone = hasLevel("Nexus", 2),
	},
	{
		Text = "Upgrade the Hero Camp to level 2. A hero joins you, the Knight, who fights in every raid and is never used up.",
		Building = whenAffordable("HeroCamp", 2),
		IsDone = hasLevel("HeroCamp", 2),
	},
	-- สองขั้นนี้มาเมื่อเป็นแม่ทัพแล้ว และมี Moonstones พอแล้วเท่านั้น ก่อนหน้านั้นถือว่าผ่าน
	{
		Text = "You fight in raids yourself now, as the Commander! Build a Skill Shrine to find skills.",
		Targets = { "BuildingShop", "ArmyTab", "SkillShrine", "ConfirmBnt" },
		IsDone = function(save)
			return has("SkillShrine")(save) or not hasLevel("HeroCamp", 3)(save)
		end,
	},
	{
		Text = `Tap your Skill Shrine and roll a skill. It costs {SkillConfig.ROLL_PRICE} Moonstones.`,
		Building = function()
			return "SkillShrine"
		end,
		Targets = { "Skills", "Skill Shrine", "Roll" },
		IsDone = function(save)
			for name in save.Skills do
				if SkillConfig.CasterOf(name) == "Commander" then
					return true
				end
			end
			return save.Moonstones < SkillConfig.ROLL_PRICE or not hasLevel("SkillShrine", 1)(save)
		end,
	},
}

local TutorialVisualize = {}
TutorialVisualize.__index = TutorialVisualize
function TutorialVisualize.new()
	local self = setmetatable({}, TutorialVisualize)
	self._PlayerDataController = nil
	self._BattleController = nil
	self._BuildingStore = nil
	self._isHidden = false -- ผู้เล่นปิดเอง
	self._wasShown = false
	self._target = nil :: Instance? -- ปุ่ม หรือโมเดลของตึก
	self._hint = {} :: { Instance }
	return self
end

function TutorialVisualize:SetDependencies(locator)
	self._PlayerDataController = locator:Get("PlayerDataController")
	self._BattleController = locator:Get("BattleController")
	self._BuildingStore = locator:Get("BuildingStore")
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
local function setPointed(target: Instance?, isPointed: boolean)
	if not target or not target:IsA("GuiButton") then
		return
	end
	target.ZIndex += if isPointed then 10 else -10
	local outline = target:FindFirstChild("Outline")
	if outline and outline:IsA("UIStroke") then
		outline.Enabled = not isPointed
	end
end

-- มือที่เด้งอยู่เหนือของที่ต้องกด; bottom = ปลายนิ้วอยู่ห่างจากขอบบนของ parent เท่าไหร่
local PULSE = TweenInfo.new(0.45, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true)
local function createHand(parent: Instance, size: number, bottom: number): Instance
	local hand = Ui.icon(parent, "Hand", size, {
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 0, bottom),
		ZIndex = 20,
	})
	if not GuiService.ReducedMotionEnabled then
		TweenService:Create(hand, PULSE, { Position = UDim2.new(0.5, 0, 0, bottom - 14) }):Play()
	end
	return hand
end

local function pointAtBuilding(model: Model): { Instance }
	local top = model:FindFirstChildWhichIsA("Attachment", true) or model.PrimaryPart
	local canvas = Ui.billboard(Players.LocalPlayer:WaitForChild("PlayerGui"), "TutorialHand", top, HAND_ROOM)
	createHand(canvas, 72, HAND_ROOM.Y)
	return { canvas.Parent :: Instance }
end

-- ขอบทองกะพริบ กับมือ
local function pointAtButton(target: GuiButton): { Instance }
	setPointed(target, true)
	local frame: UIStroke = Ui.new("UIStroke", target, {
		Name = "TutorialHint",
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
		Color = Ui.COLORS.Gold,
		Thickness = 3,
	})
	-- ในรายการที่เลื่อนได้ ของที่ยื่นออกนอกการ์ดโดนตัด: มือเล็กลงและอยู่บนรูปของการ์ด
	local isInList = target:FindFirstAncestorWhichIsA("ScrollingFrame") ~= nil
	if not GuiService.ReducedMotionEnabled then
		TweenService:Create(frame, PULSE, { Thickness = 6 }):Play()
	end
	return { frame, if isInList then createHand(target, 42, 78) else createHand(target, 56, 6) }
end

-- ตึกชนิดนี้หลังแรกที่ว่างอยู่ (กำลังอัปเกรด = กดไปแล้ว)
function TutorialVisualize:_findBuilding(buildingType: string?): Model?
	for _, building in self._BuildingStore:GetBuildings() do
		if GameEnum:GetBuildingTypeById(building.BuildingEnum) == buildingType and building.EndTime == 0 then
			return building.BuildingModel
		end
	end
	return nil
end

function TutorialVisualize:_pointAt(step: Step?)
	local targets: { string } = if step and step.Targets then step.Targets else {}
	local target: Instance? = if step and step.Building
		then self:_findBuilding(step.Building(self._PlayerDataController:GetAll()))
		else nil
	local order = 0
	if #targets > 0 then
		-- ไม่ใช้ FindFirstChild: ชื่อซ้ำกันได้ (Army เป็นทั้งปุ่มเมนูและแท็บในร้าน) ต้องเอาอันที่เห็นอยู่
		for _, button in Players.LocalPlayer:WaitForChild("PlayerGui"):GetDescendants() do
			local found = table.find(targets, button.Name) or 0
			if found > order and button:IsA("GuiButton") and isShown(button) then
				target, order = button, found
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
	self._hint = if not target
		then {}
		elseif target:IsA("Model") then pointAtBuilding(target)
		else pointAtButton(target :: GuiButton)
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

	if self._wasShown then
		self._wasShown = false -- ขั้นที่มาทีหลัง (แม่ทัพ) ยังโผล่ได้อีก
		Ui.toast("Well done, you know the basics now!")
		Sounds.play("Win")
	end
	return nil, 0
end

function TutorialVisualize:_row(): Ui.Row?
	local step: Step?, index: number = self:_step()
	self:_pointAt(step)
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

	-- ชี้ปุ่มยืนยันทันทีที่เริ่มเลือกที่วาง และปุ่มบนแถบทันทีที่แตะตึก
	EventBus:On(Events.LOCAL_TEST_BUILDING, Ui.refreshSoon)
	EventBus:On(Events.LOCAL_PLAYER_CLICK_BUILDING, Ui.refreshSoon)
	EventBus:On(Events.S2C_PLAYER_DATA_FIRST_LOAD, function()
		self._isHidden = false -- เล่นอยู่แล้วเริ่มใหม่ตั้งแต่ต้น (คำสั่ง restart)
	end)
end

return TutorialVisualize.new()
