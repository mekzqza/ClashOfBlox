--!strict
--[[
    ชิ้นส่วน UI ที่สร้างด้วยโค้ด (ฝั่ง client เท่านั้น) หน้าตาเดียวกันทั้งเกม ย่อขยายตามจอเอง
    หน้าต่างหนึ่งบาน = ฟังก์ชันที่คืนรายการแถว ไม่ต้องสร้างหรืออัปเดต Instance เอง:

        local window = Ui.window("Army", function()
            return { { Text = "Goblin", Buttons = { { Text = "Train", OnClick = train } } } }
        end)
        Ui.menuButton(1, "Army", window.Toggle)

    แถวถูกวาดใหม่ทุกวินาทีและทุกครั้งที่ข้อมูลผู้เล่นเปลี่ยน ฟังก์ชันจึงอ่านค่าปัจจุบันแล้วคืนข้อความได้เลย
]]
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Events = require(ReplicatedStorage.Shared.Events)
local EventBus = require(ReplicatedStorage.SystemsShared.EventBus)

export type Button = { Text: string, OnClick: () -> (), Enabled: boolean? }
export type Row = {
	Text: string?,
	IsTitle: boolean?,
	Buttons: { Button }?,
	Input: { Placeholder: string, OnSubmit: (text: string) -> () }?, -- กด Enter = ส่ง
}
export type Window = {
	Open: () -> (),
	Close: () -> (),
	Toggle: () -> (),
	Refresh: () -> (),
	IsOpen: () -> boolean,
}

local COLORS = {
	Background = Color3.fromRGB(30, 32, 40),
	Row = Color3.fromRGB(44, 47, 58),
	Button = Color3.fromRGB(76, 160, 80),
	Disabled = Color3.fromRGB(110, 110, 110),
	Gold = Color3.fromRGB(255, 200, 61),
	White = Color3.new(1, 1, 1),
}
local WINDOW_SIZE = Vector2.new(480, 440)
local ROW_WIDTH = WINDOW_SIZE.X - 28
local LINE_HEIGHT = 19
local LETTER_WIDTH = 8.5 -- โดยประมาณ ใช้เดาว่าข้อความจะตัดเป็นกี่บรรทัด
local TOAST_SECONDS = 3

local Ui = {}
Ui.COLORS = COLORS

-- ── ชิ้นพื้นฐาน ──────────────────────────────────────────────────
function Ui.new(class: string, parent: Instance?, properties: { [string]: any }): any
	local instance: any = Instance.new(class :: any)
	for key, value in properties do
		instance[key] = value
	end
	instance.Parent = parent
	return instance
end

function Ui.round(parent: Instance, radius: number)
	Ui.new("UICorner", parent, { CornerRadius = UDim.new(0, radius) })
end

function Ui.label(parent: Instance, properties: { [string]: any }): TextLabel
	local label = Ui.new("TextLabel", nil, {
		BackgroundTransparency = 1,
		Font = Enum.Font.GothamBold,
		TextColor3 = COLORS.White,
		TextSize = 16,
	})
	for key, value in properties do
		label[key] = value
	end
	label.Parent = parent
	return label
end

function Ui.button(parent: Instance, properties: { [string]: any }): TextButton
	local button = Ui.new("TextButton", nil, {
		BackgroundColor3 = COLORS.Button,
		Font = Enum.Font.GothamBold,
		TextColor3 = COLORS.White,
		TextSize = 15,
	})
	for key, value in properties do
		button[key] = value
	end
	Ui.round(button, 8)
	button.Parent = parent
	return button
end

function Ui.screen(name: string, displayOrder: number): ScreenGui
	return Ui.new("ScreenGui", Players.LocalPlayer:WaitForChild("PlayerGui"), {
		Name = name,
		ResetOnSpawn = false,
		DisplayOrder = displayOrder,
	})
end

-- ขนาดทั้งหมดออกแบบที่จอ 1000x560 จอมือถือจะย่อลงเอง
function Ui.fitToScreen(frame: Instance): UIScale
	local scale: UIScale = Ui.new("UIScale", frame, {})
	local camera = workspace.CurrentCamera
	local function fit()
		local size = camera.ViewportSize
		scale.Scale = math.clamp(math.min(size.X / 1000, size.Y / 560), 0.55, 1.4)
	end
	camera:GetPropertyChangedSignal("ViewportSize"):Connect(fit)
	fit()
	return scale
end

-- ── ข้อความ ──────────────────────────────────────────────────────
function Ui.time(seconds: number): string
	seconds = math.max(0, math.ceil(seconds))
	local units = { { 86400, "d" }, { 3600, "h" }, { 60, "m" }, { 1, "s" } } :: { { any } }
	local parts = {}
	for _, unit in units do
		local count = seconds // unit[1]
		seconds -= count * unit[1]
		if count > 0 then
			table.insert(parts, `{count}{unit[2]}`)
		end
	end
	return if #parts == 0 then "0s" else table.concat(parts, " ", 1, math.min(2, #parts))
end

function Ui.number(value: number): string
	local text = tostring(value // 1)
	local count = 1
	while count > 0 do
		text, count = text:gsub("^(-?%d+)(%d%d%d)", "%1,%2")
	end
	return text
end

-- ── ข้อความแจ้งสั้นๆ บนจอ ────────────────────────────────────────
local toastLabel: TextLabel? = nil
local toastCount = 0
function Ui.toast(text: string)
	local label = toastLabel
	if not label then
		label = Ui.label(Ui.screen("Toast", 50), {
			AnchorPoint = Vector2.new(0.5, 0),
			Position = UDim2.new(0.5, 0, 0, 70),
			Size = UDim2.fromOffset(420, 44),
			BackgroundTransparency = 0.15,
			BackgroundColor3 = COLORS.Background,
			TextWrapped = true,
		})
		Ui.round(label :: any, 10)
		Ui.fitToScreen(label :: any)
		toastLabel = label
	end
	local shown = label :: TextLabel
	shown.Text = text
	shown.Visible = true
	toastCount += 1
	local mine = toastCount
	task.delay(TOAST_SECONDS, function()
		if mine == toastCount then
			shown.Visible = false
		end
	end)
end

-- ── หน้าต่าง ─────────────────────────────────────────────────────
type RowView = { Frame: Frame, Label: TextLabel, Buttons: { TextButton }, Input: TextBox?, Row: Row }

local openWindow: Window? = nil -- เปิดได้ทีละบาน

local function createRow(list: Instance, index: number): RowView
	local frame = Ui.new("Frame", list, {
		Name = `Row{index}`,
		LayoutOrder = index,
		BackgroundColor3 = COLORS.Row,
		BorderSizePixel = 0,
	})
	Ui.round(frame, 8)
	return {
		Frame = frame,
		Label = Ui.label(frame, {
			Position = UDim2.fromOffset(12, 0),
			TextXAlignment = Enum.TextXAlignment.Left,
			TextWrapped = true,
		}),
		Buttons = {},
		Input = nil,
		Row = {},
	}
end

local function createRowButton(view: RowView, index: number): TextButton
	local button = Ui.button(view.Frame, { AnchorPoint = Vector2.new(1, 0.5) })
	button.Activated:Connect(function()
		local current = view.Row.Buttons and view.Row.Buttons[index]
		if current and current.Enabled ~= false then
			current.OnClick()
		end
	end)
	view.Buttons[index] = button
	return button
end

-- ใช้ Instance เดิมซ้ำเสมอ: ถ้าสร้างปุ่มใหม่ทุกวินาที คนที่กำลังกดอยู่พอดีจะกดไม่ติด
local function drawRow(view: RowView, row: Row)
	view.Row = row
	view.Frame.Visible = true

	local right = 8
	local buttons = row.Buttons or {}
	for index = #buttons, 1, -1 do
		local button = view.Buttons[index] or createRowButton(view, index)
		local data = buttons[index]
		local width = math.clamp(utf8.len(data.Text) :: number * 8 + 22, 60, 260)
		button.Text = data.Text
		button.Name = data.Text
		button.Size = UDim2.fromOffset(width, 32)
		button.Position = UDim2.new(1, -right, 0.5, 0)
		button.BackgroundColor3 = if data.Enabled == false then COLORS.Disabled else COLORS.Button
		button.Visible = true
		right += width + 6
	end
	for index = #buttons + 1, #view.Buttons do
		view.Buttons[index].Visible = false
	end

	local input = view.Input
	if row.Input and not input then
		local box: TextBox = Ui.new("TextBox", view.Frame, {
			Position = UDim2.fromOffset(12, 5),
			BackgroundColor3 = COLORS.Background,
			Font = Enum.Font.Gotham,
			PlaceholderColor3 = COLORS.Disabled,
			TextColor3 = COLORS.White,
			TextSize = 16,
			Text = "",
			ClearTextOnFocus = false,
		})
		Ui.round(box, 6)
		box.FocusLost:Connect(function(enterPressed: boolean)
			local current = view.Row.Input
			if enterPressed and current and box.Text ~= "" then
				local text = box.Text
				box.Text = ""
				current.OnSubmit(text)
			end
		end)
		view.Input = box
		input = box
	end
	if input then
		input.Visible = row.Input ~= nil
		input.PlaceholderText = if row.Input then row.Input.Placeholder else ""
		input.Size = UDim2.new(1, -right - 16, 1, -10)
	end

	local text = row.Text or ""
	local width = ROW_WIDTH - right - 16
	local lines = 0
	for _, line in text:split("\n") do
		lines += math.max(1, math.ceil((utf8.len(line) or #line) * LETTER_WIDTH / width))
	end
	view.Label.Visible = row.Input == nil
	view.Label.Text = text
	view.Label.TextSize = if row.IsTitle then 18 else 15
	view.Label.TextColor3 = if row.IsTitle then COLORS.Gold else COLORS.White
	view.Label.Size = UDim2.new(1, -right - 16, 1, 0)
	view.Frame.BackgroundTransparency = if row.IsTitle then 1 else 0
	view.Frame.Size = UDim2.new(1, -10, 0, math.max(42, 14 + lines * LINE_HEIGHT))
end

function Ui.window(title: string, getRows: () -> { Row }): Window
	local gui = Ui.screen(title, 20)
	gui.Enabled = false
	local frame = Ui.new("Frame", gui, {
		Name = "Window",
		Active = true, -- กันคลิกทะลุไปโดนตึกข้างหลัง
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(WINDOW_SIZE.X, WINDOW_SIZE.Y),
		BackgroundColor3 = COLORS.Background,
	})
	Ui.round(frame, 12)
	local scale = Ui.fitToScreen(frame)
	Ui.label(frame, {
		Name = "Title",
		Position = UDim2.fromOffset(16, 8),
		Size = UDim2.new(1, -80, 0, 34),
		Text = title,
		TextSize = 22,
		TextXAlignment = Enum.TextXAlignment.Left,
	})
	local close = Ui.button(frame, {
		Name = "Close",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -10, 0, 8),
		Size = UDim2.fromOffset(34, 34),
		BackgroundColor3 = COLORS.Disabled,
		Text = "X",
	})

	local list: ScrollingFrame = Ui.new("ScrollingFrame", frame, {
		Position = UDim2.fromOffset(12, 50),
		Size = UDim2.new(1, -20, 1, -60),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 6,
		CanvasSize = UDim2.new(),
	})
	local layout: UIListLayout = Ui.new("UIListLayout", list, {
		Padding = UDim.new(0, 6),
		SortOrder = Enum.SortOrder.LayoutOrder,
	})
	-- AutomaticCanvasSize คิดผิดเมื่อมี UIScale จึงตั้งเอง (AbsoluteContentSize เป็นขนาดหลังย่อแล้ว)
	layout:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(function()
		list.CanvasSize = UDim2.fromOffset(0, layout.AbsoluteContentSize.Y / scale.Scale)
	end)

	local views: { RowView } = {}
	local window = {} :: Window
	function window.Refresh()
		local rows = getRows()
		for index, row in rows do
			views[index] = views[index] or createRow(list, index)
			drawRow(views[index], row)
		end
		for index = #rows + 1, #views do
			views[index].Frame.Visible = false
		end
	end
	function window.IsOpen(): boolean
		return gui.Enabled
	end
	function window.Close()
		gui.Enabled = false
		if openWindow == window then
			openWindow = nil
		end
	end
	function window.Open()
		if openWindow and openWindow ~= window then
			openWindow.Close()
		end
		openWindow = window
		window.Refresh()
		gui.Enabled = true
	end
	function window.Toggle()
		if gui.Enabled then
			window.Close()
		else
			window.Open()
		end
	end
	close.Activated:Connect(window.Close)
	return window
end

-- สิ่งที่วาดใหม่ทุกวินาทีและทุกครั้งที่ข้อมูลเปลี่ยน นอกจากหน้าต่างที่เปิดอยู่
local redraws: { () -> () } = {}

-- แถวเดียวล่างจอ; getRow คืน nil = ซ่อน; คืน frame ไว้ให้ย้ายตำแหน่งเองได้
function Ui.bar(name: string, getRow: () -> Row?): Frame
	local gui = Ui.screen(name, 6)
	gui.Enabled = false
	local frame: Frame = Ui.new("Frame", gui, {
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -16),
		Size = UDim2.fromOffset(WINDOW_SIZE.X, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
	})
	Ui.fitToScreen(frame)
	local view = createRow(frame, 1)
	table.insert(redraws, function()
		local row = getRow()
		gui.Enabled = row ~= nil
		if row then
			drawRow(view, row)
		end
	end)
	return frame
end

-- ── เมนูข้างจอ ───────────────────────────────────────────────────
local menu: ScreenGui? = nil

-- text เป็นฟังก์ชันได้ ถ้าข้อความบนปุ่มต้องเปลี่ยนตามข้อมูล
function Ui.menuButton(order: number, text: string | (() -> string), onClick: () -> ()): TextButton
	local gui = menu
	if not gui then
		gui = Ui.screen("Menu", 5)
		menu = gui
		local frame = Ui.new("Frame", gui, {
			Name = "List",
			AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.new(0, 10, 0.5, 0),
			Size = UDim2.fromOffset(124, 420),
			BackgroundTransparency = 1,
		})
		Ui.fitToScreen(frame)
		Ui.new("UIListLayout", frame, {
			Padding = UDim.new(0, 6),
			SortOrder = Enum.SortOrder.LayoutOrder,
			VerticalAlignment = Enum.VerticalAlignment.Center,
		})
	end
	local button = Ui.button((gui :: any).List, {
		LayoutOrder = order,
		Size = UDim2.new(1, 0, 0, 38),
		BackgroundColor3 = COLORS.Background,
		Text = if type(text) == "string" then text else "",
	})
	button.Activated:Connect(onClick)
	if type(text) == "function" then
		table.insert(redraws, function()
			button.Text = text()
		end)
	end
	return button
end

-- ── วาดใหม่เมื่อข้อมูลหรือเวลาเปลี่ยน ────────────────────────────
function Ui.refresh()
	-- แยกเธรด: ชิ้นหนึ่ง error ต้องไม่ทำให้ที่เหลือหยุดอัปเดต
	for _, redraw in redraws do
		task.spawn(redraw)
	end
	if openWindow then
		task.spawn(openWindow.Refresh)
	end
end

local isRefreshQueued = false
EventBus:On(Events.LOCAL_DATA_CHANGED, function()
	if not isRefreshQueued then
		isRefreshQueued = true
		task.defer(function()
			isRefreshQueued = false
			Ui.refresh()
		end)
	end
end)

task.spawn(function()
	while true do
		task.wait(1)
		Ui.refresh()
	end
end)

-- ระหว่าง raid มีแต่หน้าจอ raid
EventBus:On(Events.C2S_REQUEST_FINDING_RAID, function()
	if openWindow then
		openWindow.Close()
	end
	if menu then
		menu.Enabled = false
	end
end)
EventBus:On(Events.LOCAL_RAID_ENDED, function()
	if menu then
		menu.Enabled = true
	end
end)

return Ui
