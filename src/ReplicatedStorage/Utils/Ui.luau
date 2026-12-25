--!strict
--[[
    ชิ้นส่วน UI ที่สร้างด้วยโค้ด (ฝั่ง client เท่านั้น) หน้าตาเดียวกันทั้งเกม ย่อขยายตามจอเอง
    หน้าต่างหนึ่งบาน = ฟังก์ชันที่คืนรายการแถว ไม่ต้องสร้างหรืออัปเดต Instance เอง:

        local window = Ui.window("Army", function()
            return { { Text = "Goblin", Buttons = { { Text = "Train", OnClick = train } } } }
        end)
        Ui.menuButton(1, "⚔️", "Army", window.Toggle)

    แถวถูกวาดใหม่ทุกวินาทีและทุกครั้งที่ข้อมูลผู้เล่นเปลี่ยน ฟังก์ชันจึงอ่านค่าปัจจุบันแล้วคืนข้อความได้เลย
]]
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Events = require(ReplicatedStorage.Shared.Events)
local EventBus = require(ReplicatedStorage.SystemsShared.EventBus)
local Placeholder = require(ReplicatedStorage.Utils.Placeholder)

export type Button = { Text: string, OnClick: () -> (), Enabled: boolean? }
-- รูปหน้าแถว: โมเดลใน Folder (Assets.Units.Goblin); ยังไม่มีโมเดล = ใช้ Icon (อีโมจิ)
export type Picture = { Folder: Instance?, Level: number?, Icon: string }
export type Row = {
	Picture: Picture?,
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
	Outline = Color3.fromRGB(24, 30, 54), -- ขอบเข้มรอบทุกอย่าง และพื้นข้อความแจ้ง
	Header = Color3.fromRGB(0, 150, 240),
	Panel = Color3.fromRGB(214, 234, 255),
	Row = Color3.new(1, 1, 1),
	Text = Color3.fromRGB(38, 48, 80),
	Title = Color3.fromRGB(0, 104, 196),
	Button = Color3.fromRGB(66, 184, 66),
	Disabled = Color3.fromRGB(150, 158, 175),
	Close = Color3.fromRGB(238, 70, 70),
	Raid = Color3.fromRGB(255, 128, 40),
	Gold = Color3.fromRGB(255, 200, 61),
	White = Color3.new(1, 1, 1),
}
local FONT = Enum.Font.FredokaOne
local WINDOW_SIZE = Vector2.new(560, 460)
local HEADER_HEIGHT = 48
local PICTURE_SIZE = 50
local ROW_WIDTH = WINDOW_SIZE.X - 28
local LINE_HEIGHT = 19
local LETTER_WIDTH = 8.5 -- โดยประมาณ ใช้เดาว่าข้อความจะตัดเป็นกี่บรรทัด
local MIN_TEXT_WIDTH = 170 -- ปุ่มเหลือที่ให้ข้อความน้อยกว่านี้ = ปุ่มลงไปอยู่ใต้ข้อความ
local BUTTON_HEIGHT = 32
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

-- ขอบเข้มแบบการ์ตูน; isText = รอบตัวหนังสือ ไม่ใช่รอบกรอบ
function Ui.outline(parent: Instance, thickness: number, isText: boolean?)
	Ui.new("UIStroke", parent, {
		Name = if isText then "TextOutline" else "Outline",
		ApplyStrokeMode = if isText then Enum.ApplyStrokeMode.Contextual else Enum.ApplyStrokeMode.Border,
		Color = COLORS.Outline,
		Thickness = thickness,
	})
end

function Ui.label(parent: Instance, properties: { [string]: any }): TextLabel
	local label = Ui.new("TextLabel", nil, {
		BackgroundTransparency = 1,
		Font = FONT,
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
		Font = FONT,
		TextColor3 = COLORS.White,
		TextSize = 15,
	})
	for key, value in properties do
		button[key] = value
	end
	Ui.round(button, 10)
	Ui.outline(button, 2)
	if button.TextColor3 == COLORS.White then
		Ui.outline(button, 1.5, true)
	end
	button.Parent = parent
	return button
end

-- ถ่ายรูปโมเดลลงใน ViewportFrame
function Ui.photograph(viewPort: ViewportFrame, model: Model)
	viewPort:ClearAllChildren()
	model.Parent = viewPort

	local camera = Instance.new("Camera")
	camera.FieldOfView = 30
	viewPort.CurrentCamera = camera
	camera.Parent = viewPort

	local boundsCF, boundsSize = model:GetBoundingBox()
	local radius = boundsSize.Magnitude / 2
	local distance = radius / math.tan(math.rad(camera.FieldOfView / 2))

	local rotation = CFrame.fromEulerAnglesYXZ(math.rad(-25), math.rad(45), 0)
	if model:FindFirstChildWhichIsA("AnimationController", true) then
		-- ตัวละคร: ถ่ายจากด้านหน้า ไม่ว่าโมเดลจะหันไปทางไหน
		rotation = boundsCF.Rotation * CFrame.fromEulerAnglesYXZ(math.rad(-15), math.rad(205), 0)
	end
	local offset = rotation:VectorToWorldSpace(Vector3.new(0, 0, distance * 1.05))

	camera.CFrame = CFrame.lookAt(boundsCF.Position + offset, boundsCF.Position)
	viewPort.LightDirection = -offset.Unit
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
			BackgroundTransparency = 0.1,
			BackgroundColor3 = COLORS.Outline,
			TextWrapped = true,
		})
		Ui.round(label :: any, 14)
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
type RowView = {
	Frame: Frame,
	Label: TextLabel,
	Buttons: { TextButton },
	Input: TextBox?,
	Row: Row,
	Icon: TextLabel?,
	Photo: ViewportFrame?,
	PhotoOf: string?, -- โมเดลที่อยู่ในรูปตอนนี้ ไม่ต้องถ่ายใหม่ทุกวินาที
}

local openWindow: Window? = nil -- เปิดได้ทีละบาน

local function createRow(list: Instance, index: number): RowView
	local frame = Ui.new("Frame", list, {
		Name = `Row{index}`,
		LayoutOrder = index,
		BackgroundColor3 = COLORS.Row,
		BorderSizePixel = 0,
	})
	Ui.round(frame, 10)
	Ui.outline(frame, 2)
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

-- คืนความกว้างที่รูปใช้; 0 = แถวนี้ไม่มีรูป
local function drawPicture(view: RowView, picture: Picture?): number
	local folder = picture and picture.Folder
	local photo, icon = view.Photo, view.Icon
	if picture and not icon then
		icon = Ui.label(view.Frame, {
			AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.new(0, 8, 0.5, 0),
			Size = UDim2.fromOffset(PICTURE_SIZE, PICTURE_SIZE),
			BackgroundTransparency = 0,
			BackgroundColor3 = COLORS.Panel,
			TextSize = 30,
		})
		Ui.round(icon :: any, 8)
		view.Icon = icon
	end
	if folder and not photo then
		photo = Ui.new("ViewportFrame", icon :: any, { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1 })
		view.Photo = photo
	end
	if photo then
		photo.Visible = folder ~= nil
	end
	if icon then
		icon.Visible = picture ~= nil
		icon.Text = if picture and not folder then picture.Icon else ""
	end
	if folder and photo and picture then
		local level = picture.Level or 1
		local key = `{folder:GetFullName()}/{level}`
		if view.PhotoOf ~= key then
			view.PhotoOf = key
			Ui.photograph(photo, Placeholder.forLevel(folder, folder.Name, level, Vector3.one * 4))
		end
	end
	return if picture then PICTURE_SIZE + 8 else 0
end

local function buttonWidth(button: Button): number
	return math.clamp(utf8.len(button.Text) :: number * 8 + 22, 60, 260)
end

local function textWidth(line: string): number
	return (utf8.len(line) or #line) * LETTER_WIDTH
end

-- ใช้ Instance เดิมซ้ำเสมอ: ถ้าสร้างปุ่มใหม่ทุกวินาที คนที่กำลังกดอยู่พอดีจะกดไม่ติด
local function drawRow(view: RowView, row: Row)
	view.Row = row
	view.Frame.Visible = true

	local text = row.Text or ""
	local buttons: { Button } = row.Buttons or {}
	local left, right = 12 + drawPicture(view, row.Picture), 8
	local longest, needed = 0, 8
	for _, line in text:split("\n") do
		longest = math.max(longest, textWidth(line))
	end
	for _, data in buttons do
		needed += buttonWidth(data) + 6
	end
	local isStacked = #buttons > 1 and ROW_WIDTH - left - needed - 4 < math.min(longest, MIN_TEXT_WIDTH)
	local buttonLine = if isStacked then BUTTON_HEIGHT + 8 else 0
	for index = #buttons, 1, -1 do
		local button = view.Buttons[index] or createRowButton(view, index)
		local data = buttons[index]
		local width = buttonWidth(data)
		button.Text = data.Text
		button.Name = data.Text
		button.Size = UDim2.fromOffset(width, BUTTON_HEIGHT)
		button.Position = if isStacked
			then UDim2.new(1, -right, 1, -buttonLine + BUTTON_HEIGHT / 2)
			else UDim2.new(1, -right, 0.5, 0)
		button.BackgroundColor3 = if data.Enabled == false then COLORS.Disabled else COLORS.Button
		button.Visible = true
		right += width + 6
	end
	if isStacked then
		right = 8
	end
	-- แถวที่มีแค่ปุ่มเดียว: ปุ่มอยู่กลาง ไม่มีกรอบ
	local isOnlyButton = #buttons == 1 and not row.Text and not row.Input
	if #buttons > 0 then
		view.Buttons[1].AnchorPoint = Vector2.new(if isOnlyButton then 0.5 else 1, 0.5)
		if isOnlyButton then
			view.Buttons[1].Position = UDim2.fromScale(0.5, 0.5)
		end
	end
	for index = #buttons + 1, #view.Buttons do
		view.Buttons[index].Visible = false
	end

	local input = view.Input
	if row.Input and not input then
		local box: TextBox = Ui.new("TextBox", view.Frame, {
			Position = UDim2.fromOffset(12, 5),
			BackgroundColor3 = COLORS.Panel,
			Font = FONT,
			PlaceholderColor3 = COLORS.Disabled,
			TextColor3 = COLORS.Text,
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

	local width = ROW_WIDTH - left - right - 4
	local lines = 0
	for _, line in text:split("\n") do
		lines += math.max(1, math.ceil(textWidth(line) / width))
	end
	view.Label.Visible = row.Input == nil
	view.Label.Text = text
	view.Label.TextSize = if row.IsTitle then 20 else 15
	view.Label.TextColor3 = if row.IsTitle then COLORS.Title else COLORS.Text
	view.Label.Position = UDim2.fromOffset(left, 0)
	view.Label.Size = UDim2.new(1, -left - right - 4, 1, -buttonLine)
	local isPlain = row.IsTitle or isOnlyButton
	local outline: any = view.Frame:FindFirstChild("Outline")
	outline.Enabled = not isPlain
	view.Frame.BackgroundTransparency = if isPlain then 1 else 0
	local height = if row.Picture then PICTURE_SIZE + 12 else 42
	view.Frame.Size = UDim2.new(1, -10, 0, math.max(height, 14 + lines * LINE_HEIGHT) + buttonLine)
end

-- ปุ่มเลือกหน้า ใส่ในแถวบนสุดของหน้าต่าง
function Ui.tabs(names: { string }, current: string, onPick: (name: string) -> ()): { Button }
	local buttons: { Button } = {}
	for _, name in names do
		table.insert(buttons, {
			Text = name,
			Enabled = name ~= current,
			OnClick = function()
				onPick(name)
				Ui.refresh()
			end,
		})
	end
	return buttons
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
		BackgroundColor3 = COLORS.Panel,
	})
	Ui.round(frame, 16)
	Ui.outline(frame, 3)
	local scale = Ui.fitToScreen(frame)
	local header = Ui.new("Frame", frame, {
		Name = "Header",
		Size = UDim2.new(1, 0, 0, HEADER_HEIGHT),
		BackgroundColor3 = COLORS.Header,
	})
	Ui.round(header, 16)
	-- มุมล่างของแถบหัวไม่โค้ง
	Ui.new("Frame", header, {
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.fromScale(0, 1),
		Size = UDim2.new(1, 0, 0, 16),
		BackgroundColor3 = COLORS.Header,
		BorderSizePixel = 0,
	})
	local heading = Ui.label(header, {
		Name = "Title",
		Size = UDim2.fromScale(1, 1),
		Text = title,
		TextSize = 26,
		ZIndex = 2,
	})
	Ui.outline(heading, 2, true)
	local close = Ui.button(frame, {
		Name = "Close",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -8, 0, 7),
		Size = UDim2.fromOffset(34, 34),
		BackgroundColor3 = COLORS.Close,
		Text = "X",
		TextSize = 20,
	})

	local list: ScrollingFrame = Ui.new("ScrollingFrame", frame, {
		Position = UDim2.fromOffset(12, HEADER_HEIGHT + 6),
		Size = UDim2.new(1, -20, 1, -HEADER_HEIGHT - 14),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 6,
		ScrollBarImageColor3 = COLORS.Header,
		CanvasSize = UDim2.new(),
	})
	local layout: UIListLayout = Ui.new("UIListLayout", list, {
		Padding = UDim.new(0, 8),
		SortOrder = Enum.SortOrder.LayoutOrder,
	})
	-- ขอบของแถวอยู่นอกกรอบแถว ไม่เว้นที่ให้จะโดนตัด
	Ui.new("UIPadding", list, { PaddingLeft = UDim.new(0, 2), PaddingTop = UDim.new(0, 2) })
	-- AutomaticCanvasSize คิดผิดเมื่อมี UIScale จึงตั้งเอง (AbsoluteContentSize เป็นขนาดหลังย่อแล้ว)
	layout:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(function()
		list.CanvasSize = UDim2.fromOffset(0, layout.AbsoluteContentSize.Y / scale.Scale + 6)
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

function Ui.closeWindow()
	if openWindow then
		openWindow.Close()
	end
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

local function menuGui(): any
	local gui = menu
	if gui then
		return gui
	end
	local created = Ui.screen("Menu", 5)
	menu = created
	local list = Ui.new("Frame", created, {
		Name = "List",
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 12, 0.5, 0),
		Size = UDim2.fromOffset(184, 240),
		BackgroundTransparency = 1,
	})
	Ui.fitToScreen(list)
	Ui.new("UIGridLayout", list, {
		CellPadding = UDim2.fromOffset(8, 8),
		CellSize = UDim2.fromOffset(88, 72),
		FillDirectionMaxCells = 2,
		SortOrder = Enum.SortOrder.LayoutOrder,
		VerticalAlignment = Enum.VerticalAlignment.Center,
	})
	return created
end

-- ปุ่มสี่เหลี่ยม: อีโมจิอยู่บน ข้อความอยู่ล่าง
local function tile(parent: Instance, icon: string, iconSize: number, properties: { [string]: any }): TextButton
	local button = Ui.button(parent, properties)
	button.TextYAlignment = Enum.TextYAlignment.Bottom
	Ui.new("UIPadding", button, { PaddingBottom = UDim.new(0, 6) })
	Ui.label(button, { Name = "Icon", Size = UDim2.new(1, 0, 1, -button.TextSize), Text = icon, TextSize = iconSize })
	return button
end

-- text เป็นฟังก์ชันได้ ถ้าข้อความบนปุ่มต้องเปลี่ยนตามข้อมูล
function Ui.menuButton(order: number, icon: string, text: string | (() -> string), onClick: () -> ()): TextButton
	local button = tile(menuGui().List, icon, 32, {
		LayoutOrder = order,
		BackgroundColor3 = COLORS.White,
		Text = if type(text) == "string" then text else "",
		TextColor3 = COLORS.Text,
		TextSize = 13,
	})
	button.Activated:Connect(onClick)
	if type(text) == "function" then
		table.insert(redraws, function()
			button.Text = text()
		end)
	end
	return button
end

-- ปุ่มใหญ่มุมล่างซ้าย: สิ่งที่ผู้เล่นทำบ่อยที่สุด
function Ui.mainButton(name: string, icon: string, text: string, onClick: () -> ())
	local button = tile(menuGui(), icon, 46, {
		Name = name,
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 14, 1, -14),
		Size = UDim2.fromOffset(104, 96),
		BackgroundColor3 = COLORS.Raid,
		Text = text,
		TextSize = 22,
	})
	Ui.fitToScreen(button)
	button.Activated:Connect(onClick)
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
EventBus:On(Events.LOCAL_MODE_CHANGED, function(mode: string)
	local isHome = mode == "OwnHome"
	if openWindow and not isHome then
		openWindow.Close()
	end
	if menu then
		menu.Enabled = isHome
	end
end)

return Ui
