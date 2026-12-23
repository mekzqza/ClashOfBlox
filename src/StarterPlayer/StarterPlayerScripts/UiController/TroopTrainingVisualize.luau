--!strict
--[[
	หน้าต่างฝึกทหาร แสดงตามข้อมูลที่ server ส่งมาเท่านั้น ไม่หักเงินหรือเพิ่มทหารเอง
]]
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")

local Army = require(ReplicatedStorage.Shared.Army)
local GameEnum = require(ReplicatedStorage.Shared.GameEnum)
local UnitConfig = require(ReplicatedStorage.Shared.UnitConfig)
local Events = require(ReplicatedStorage.Shared.Events)
local EventBus = require(ReplicatedStorage.SystemsShared.EventBus)

local CONFIG = {
	BACKGROUND = Color3.fromRGB(30, 32, 40),
	CAN_TRAIN = Color3.fromRGB(76, 160, 80),
	CANNOT_TRAIN = Color3.fromRGB(110, 110, 110),
}

local TroopTrainingVisualize = {}
TroopTrainingVisualize.__index = TroopTrainingVisualize
function TroopTrainingVisualize.new()
	local self = setmetatable({}, TroopTrainingVisualize)
	self._PlayerDataController = nil

	self._gui = nil :: ScreenGui?
	self._openButton = nil :: TextButton?
	self._window = nil :: Frame?
	self._status = nil :: TextLabel?
	self._rows = {} :: { [number]: { label: TextLabel, button: TextButton, cost: number } } -- key = UnitEnum
	return self
end

function TroopTrainingVisualize:SetDependencies(locator)
	self._PlayerDataController = locator:Get("PlayerDataController")
end

local function style(element: any, parent: Instance, order: number, size: UDim2, textSize: number)
	element.LayoutOrder = order
	element.Size = size
	element.Font = Enum.Font.GothamBold
	element.TextSize = textSize
	element.TextColor3 = Color3.new(1, 1, 1)
	element.Parent = parent
end

local function createLabel(parent: Instance, order: number, size: UDim2, textSize: number): TextLabel
	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	style(label, parent, order, size, textSize)
	return label
end

local function createButton(parent: Instance, order: number, size: UDim2, color: Color3): TextButton
	local button = Instance.new("TextButton")
	button.BackgroundColor3 = color
	style(button, parent, order, size, 16)
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 8)
	corner.Parent = button
	return button
end

function TroopTrainingVisualize:_createRow(unitEnum: number, cost: number)
	local row = Instance.new("Frame")
	row.LayoutOrder = 2 + unitEnum
	row.Size = UDim2.new(1, -32, 0, 40)
	row.BackgroundTransparency = 1
	row.Parent = self._window

	local label = createLabel(row, 1, UDim2.new(1, -120, 1, 0), 16)
	label.TextXAlignment = Enum.TextXAlignment.Left

	local button = createButton(row, 2, UDim2.fromOffset(110, 36), CONFIG.CAN_TRAIN)
	button.Name = GameEnum:GetUnitTypeById(unitEnum)
	button.AnchorPoint = Vector2.new(1, 0)
	button.Position = UDim2.fromScale(1, 0)
	button.Text = `{cost} {Army.RESOURCE}`
	button.Activated:Connect(function()
		EventBus:Emit(Events.C2S_TRAIN_TROOP, { UnitEnum = unitEnum })
	end)

	self._rows[unitEnum] = { label = label, button = button, cost = cost }
end

function TroopTrainingVisualize:Init()
	local gui = Instance.new("ScreenGui")
	gui.Name = "TroopTraining"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 5
	self._gui = gui

	-- @TODO ย้ายปุ่มไปรวมกับปุ่มอื่นใน MainInPut เมื่อทำ UI จริงใน Studio
	self._openButton = createButton(gui, 0, UDim2.fromOffset(120, 44), CONFIG.BACKGROUND)
	self._openButton.Name = "Open"
	self._openButton.AnchorPoint = Vector2.new(0, 0.5)
	self._openButton.Position = UDim2.new(0, 12, 0.5, 0)
	self._openButton.Activated:Connect(function()
		self._window.Visible = not self._window.Visible
	end)

	local window = Instance.new("Frame")
	window.Name = "Window"
	window.Visible = false
	window.Active = true -- กันคลิกทะลุไปโดนตึกข้างหลัง
	window.AnchorPoint = Vector2.new(0.5, 0.5)
	window.Position = UDim2.fromScale(0.5, 0.5)
	window.BackgroundColor3 = CONFIG.BACKGROUND
	window.Parent = gui
	self._window = window

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 12)
	corner.Parent = window

	local layout = Instance.new("UIListLayout")
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	layout.VerticalAlignment = Enum.VerticalAlignment.Center
	layout.Padding = UDim.new(0, 8)
	layout.Parent = window

	createLabel(window, 1, UDim2.new(1, 0, 0, 32), 26).Text = "Train Troops"
	self._status = createLabel(window, 2, UDim2.new(1, 0, 0, 22), 16)

	local unitEnum = 1
	local unitData = UnitConfig:GetUnitLevelDataByEnum(unitEnum, Army.TROOP_LEVEL)
	while unitData do
		self:_createRow(unitEnum, unitData.TrainCost)
		unitEnum += 1
		unitData = UnitConfig:GetUnitLevelDataByEnum(unitEnum, Army.TROOP_LEVEL)
	end
	window.Size = UDim2.fromOffset(380, 160 + 48 * (unitEnum - 1))

	local close = createButton(window, 100, UDim2.fromOffset(120, 36), CONFIG.CANNOT_TRAIN)
	close.Name = "Close"
	close.Text = "Close"
	close.Activated:Connect(function()
		window.Visible = false
	end)

	gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
end

function TroopTrainingVisualize:_refresh()
	local troops: { Army.Troop } = self._PlayerDataController:Get("Troops") or {}
	local balance = self._PlayerDataController:Get(Army.RESOURCE) or 0
	local now = workspace:GetServerTimeNow() -- นาฬิกาเครื่องผู้เล่นอาจไม่ตรงกับ server
	local ready = Army.CountReady(troops, now)

	local training: { [number]: number } = {}
	local readyTotal = 0
	local nextIn: number? = nil
	for _, troop in troops do
		if troop.DoneAt <= now then
			readyTotal += 1
		else
			training[troop.UnitEnum] = (training[troop.UnitEnum] or 0) + 1
			nextIn = nextIn or math.ceil(troop.DoneAt - now) -- เรียงตามคิวอยู่แล้ว ตัวแรกที่เจอ = เสร็จก่อน
		end
	end

	for unitEnum, row in self._rows do
		local text = `{GameEnum:GetUnitTypeById(unitEnum)}: {ready[unitEnum] or 0} ready`
		row.label.Text = if training[unitEnum] then `{text}, {training[unitEnum]} training` else text
		row.button.BackgroundColor3 = if balance >= row.cost and #troops < Army.MAX_TROOPS
			then CONFIG.CAN_TRAIN
			else CONFIG.CANNOT_TRAIN
	end

	self._openButton.Text = `Army {readyTotal}/{Army.MAX_TROOPS}`
	if #troops == 0 then
		self._status.Text = "You need troops to raid"
	elseif nextIn then
		self._status.Text = `{#troops}/{Army.MAX_TROOPS} troops, next ready in {nextIn}s`
	else
		self._status.Text = `{#troops}/{Army.MAX_TROOPS} troops`
	end
end

function TroopTrainingVisualize:Start()
	EventBus:On(Events.LOCAL_DATA_CHANGED, function()
		self:_refresh()
	end)

	EventBus:On(Events.C2S_REQUEST_FINDING_RAID, function()
		self._window.Visible = false
		self._gui.Enabled = false
	end)
	EventBus:On(Events.LOCAL_RAID_ENDED, function()
		self._gui.Enabled = true
	end)

	-- กด raid ทั้งที่ไม่มีทหาร BattleController จะไม่เริ่ม raid ให้ เปิดหน้าฝึกแทน
	EventBus:On(Events.LOCAL_TOGGLE_UI, function(targetWindow)
		local troops = self._PlayerDataController:Get("Troops") or {}
		if targetWindow == "Test_Raid" and not next(Army.CountReady(troops, workspace:GetServerTimeNow())) then
			self._window.Visible = true
		end
	end)

	-- ทหารฝึกเสร็จตามเวลาโดย server ไม่ส่งอะไรมา
	task.spawn(function()
		while true do
			self:_refresh()
			task.wait(1)
		end
	end)
end

return TroopTrainingVisualize.new()
