--!strict
-- [[
-- หน้าสรุปผลหลังจบ raid: ดาว, % ที่ทำลาย, จบเพราะอะไร
-- สร้าง UI ด้วยโค้ดทั้งหมด ไม่ต้องมี template ใน Studio
-- ]]
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")

local Events = require(ReplicatedStorage.Shared.Events)
local EventBus = require(ReplicatedStorage.SystemsShared.EventBus)
local RaidConfig = require(ReplicatedStorage.Shared.RaidConfig)
local Simulation = require(ReplicatedStorage.Shared.Simulation)
local Ui = require(ReplicatedStorage.Utils.Ui)

local CONFIG = {
	MAX_STARS = 3,
	STAR_ON = "#FFC83D",
	STAR_OFF = "#4A4A4A",
	REASON_TEXT = {
		AllDestroyed = "Base destroyed",
		NoTroops = "All troops defeated",
		TimeUp = "Time's up",
		GiveUp = "You gave up",
	} :: { [string]: string },
}

local RaidResultVisualize = {}
RaidResultVisualize.__index = RaidResultVisualize
function RaidResultVisualize.new()
	local self = setmetatable({}, RaidResultVisualize)
	self._gui = nil :: ScreenGui?
	self._title = nil :: TextLabel?
	self._stars = nil :: TextLabel?
	self._percent = nil :: TextLabel?
	self._reason = nil :: TextLabel?
	self._loot = nil :: TextLabel?
	self._target = nil :: RaidConfig.Target? -- nil = ซ้อม
	return self
end

local function createLabel(parent: Instance, order: number, height: number, textSize: number): TextLabel
	local label = Instance.new("TextLabel")
	label.LayoutOrder = order
	label.Size = UDim2.new(1, 0, 0, height)
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.GothamBold
	label.TextSize = textSize
	label.TextColor3 = Color3.new(1, 1, 1)
	label.Parent = parent
	return label
end

function RaidResultVisualize:Init()
	local gui = Instance.new("ScreenGui")
	gui.Name = "RaidResult"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 10
	gui.Enabled = false

	local frame = Instance.new("Frame")
	frame.Active = true -- กันคลิกทะลุไปโดนตึกข้างหลัง
	frame.AnchorPoint = Vector2.new(0.5, 0.5)
	frame.Position = UDim2.fromScale(0.5, 0.5)
	frame.Size = UDim2.fromOffset(320, 300)
	frame.BackgroundColor3 = Color3.fromRGB(30, 32, 40)
	frame.Parent = gui

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 12)
	corner.Parent = frame

	local layout = Instance.new("UIListLayout")
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	layout.VerticalAlignment = Enum.VerticalAlignment.Center
	layout.Padding = UDim.new(0, 6)
	layout.Parent = frame

	self._title = createLabel(frame, 1, 36, 30)
	self._stars = createLabel(frame, 2, 56, 52)
	self._stars.RichText = true
	self._percent = createLabel(frame, 3, 26, 20)
	self._reason = createLabel(frame, 4, 22, 16)
	self._loot = createLabel(frame, 5, 44, 18)
	self._loot.TextColor3 = Color3.fromHex(CONFIG.STAR_ON)

	local button = Instance.new("TextButton")
	button.LayoutOrder = 6
	button.Size = UDim2.fromOffset(160, 40)
	button.BackgroundColor3 = Color3.fromRGB(76, 160, 80)
	button.Font = Enum.Font.GothamBold
	button.TextSize = 18
	button.TextColor3 = Color3.new(1, 1, 1)
	button.Text = "Return Home"
	button.Parent = frame

	local buttonCorner = Instance.new("UICorner")
	buttonCorner.CornerRadius = UDim.new(0, 8)
	buttonCorner.Parent = button

	button.Activated:Connect(function()
		gui.Enabled = false
	end)

	gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
	self._gui = gui
end

function RaidResultVisualize:Show(result: Simulation.Result)
	local on = string.rep("★", result.Stars)
	local off = string.rep("★", CONFIG.MAX_STARS - result.Stars)

	self._title.Text = if result.Stars > 0 then "Victory" else "Defeat"
	self._stars.Text = `<font color="{CONFIG.STAR_ON}">{on}</font><font color="{CONFIG.STAR_OFF}">{off}</font>`
	self._percent.Text = `{result.DestroyedPercent}% destroyed`
	self._reason.Text = CONFIG.REASON_TEXT[result.Reason]

	-- แค่แสดงผล เงินจริง server เป็นคนจ่าย
	local target = self._target
	if target then
		local reward = RaidConfig.Reward(target, result.Stars)
		self._loot.Text = if result.Stars > 0
			then `+{Ui.number(reward.Loot.Crystals)} Crystals, +{Ui.number(reward.Loot.Aethers)} Aethers\n+{reward.Trophies} trophies`
			else `{reward.Trophies} trophies`
	else
		self._loot.Text = "Practice raid, no loot"
	end
	self._gui.Enabled = true
end

function RaidResultVisualize:Start()
	-- result = nil เมื่อยอมแพ้ก่อนวางทหารตัวแรก → กลับบ้านเฉย ๆ
	EventBus:On(Events.LOCAL_RAID_ENDED, function(result: Simulation.Result?)
		if result then
			self:Show(result)
		end
	end)

	EventBus:On(Events.LOCAL_RAID_FOUND, function(data)
		self._target = data.Target
		self._gui.Enabled = false
	end)
end

return RaidResultVisualize.new()
