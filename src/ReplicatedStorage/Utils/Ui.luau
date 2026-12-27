--!strict
--[[
    ชิ้นส่วน UI ที่สร้างด้วยโค้ด (ฝั่ง client เท่านั้น) หน้าตาเดียวกันทั้งเกม ย่อขยายตามจอเอง
    หน้าต่างหนึ่งบาน = ฟังก์ชันที่คืนรายการแถว ไม่ต้องสร้างหรืออัปเดต Instance เอง:

        local window = Ui.window("Army", function()
            return {
                { Title = "Goblin", Text = "Runs to mines first.", Buttons = { { Text = "Train", OnClick = train } } },
            }
        end)

    แถวถูกวาดใหม่ทุกวินาทีและทุกครั้งที่ข้อมูลผู้เล่นเปลี่ยน ฟังก์ชันจึงอ่านค่าปัจจุบันแล้วคืนข้อความได้เลย
    ไอคอนเรียกด้วยชื่อ ดู Icons.luau; ปุ่มที่ต้องจ่ายสร้างด้วย Ui.buy

    กฎของหน้าตา: ของที่กดได้มีเส้นขอบเข้มและขอบล่างหนา ของที่กดไม่ได้ไม่มี
]]
local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TextService = game:GetService("TextService")
local TweenService = game:GetService("TweenService")
local Events = require(ReplicatedStorage.Shared.Events)
local EventBus = require(ReplicatedStorage.SystemsShared.EventBus)
local SkillConfig = require(ReplicatedStorage.Shared.SkillConfig)
local UnitConfig = require(ReplicatedStorage.Shared.UnitConfig)
local Icons = require(ReplicatedStorage.Utils.Icons)
local Placeholder = require(ReplicatedStorage.Utils.Placeholder)
local Sounds = require(ReplicatedStorage.Utils.Sounds)

-- ไอคอนกับตัวเลข เช่น ราคา เวลา พลังชีวิต
export type Amount = { Icon: string?, Text: string, Color: Color3? }
export type Button = {
	Text: string?,
	Icon: string?, -- รูปใหญ่ ใช้กับ IsBig และใน Ui.actionBar เท่านั้น
	IsBig: boolean?, -- ปุ่มหลักของหน้า กว้างเต็มที่ที่เหลือในแถว ให้อยู่ท้ายสุด
	Amounts: { Amount }?, -- ราคากับเวลา อยู่ใต้ Text
	Color: Color3?, -- ไม่ใส่ = เขียว
	WhyNot: string?, -- ยังกดไม่ได้: ปุ่มเป็นสีเทา กดแล้วบอกเหตุผลนี้
	Sure: string?, -- ทำแล้วย้อนไม่ได้: ถามคำถามนี้ก่อน กดซ้ำถึงจะทำ
	Repeats: boolean?, -- กดค้าง = ทำซ้ำไปเรื่อยๆ
	OnClick: () -> (),
}
-- โมเดลใน Folder (ดู Ui.picture) หรือไอคอน; IsBody = รูปคนเต็มตัว ในกรอบสูงตัดข้างออกได้
export type Picture = { Folder: Instance?, Name: string?, Level: number?, Icon: string?, IsBody: boolean? }
-- ช่องใส่ของบนการ์ดใหญ่; ไม่มี Picture = ช่องว่าง (+), IsOff = ยังใช้ไม่ได้
export type Slot = { Name: string, Picture: Picture?, IsOff: boolean?, OnClick: () -> () }
export type Bar = { Part: number, Text: string, Color: Color3? }
export type Card = {
	Name: string, -- ชื่อ Instance: บทเรียน (TutorialVisualize) หาการ์ดจากชื่อนี้
	Shape: ("Small" | "Tall" | "Taller")?, -- Small = มีแต่รูปกับตัวเลข ไม่มีชื่อ, Tall = รูปเต็มใบ มี Slots ได้
	Title: string,
	Picture: Picture,
	Color: Color3,
	Count: string?, -- มุมซ้ายบน
	Level: number?,
	Badge: string?, -- มุมขวาล่างของรูป เช่น จำนวนที่กำลังฝึก
	Icon: string?, -- มุมขวาบน เช่น ไอเทมที่ใส่อยู่
	Info: string?, -- ปุ่ม i บอกข้อความนี้
	Amounts: { Amount }?, -- แถบล่าง เช่น ราคา
	Bar: Bar?, -- ขอบล่างของรูป เช่น ฝึกไปถึงไหนแล้ว
	Button: Button?, -- ปุ่มเล็กบนรูปทางขวา
	Slots: { Slot }?,
	IsOff: boolean?, -- ยังใช้ไม่ได้: สีเทา
	IsPicked: boolean?, -- ขอบทอง: ใบที่กำลังดูอยู่
	WhyNot: string?, -- กดการ์ดแล้วบอกเหตุผลนี้ ไม่เรียก OnClick
	Repeats: boolean?, -- กดค้าง = ทำซ้ำไปเรื่อยๆ
	OnClick: () -> (),
}
export type Tab = {
	Name: string?, -- ของปุ่ม ถ้าไม่ใช่ Text (บทเรียนหาปุ่มจากชื่อ)
	Text: string,
	IsOpen: boolean,
	Badge: number?,
	OnClick: () -> (),
}
export type Row = {
	Tabs: { Tab }?, -- ไปอยู่บนหัวหน้าต่าง
	IsFixed: boolean?, -- อยู่กับที่ข้างบน ไม่เลื่อนตามรายการ
	IsTitle: boolean?, -- หัวข้อ ไม่มีกรอบ
	IsSmall: boolean?, -- แถวเตี้ยสำหรับรายชื่อยาวๆ: Amounts ไปอยู่ทางขวา
	Color: Color3?,
	Picture: Picture?,
	Stars: number?, -- ดาวใหญ่สามดวง ได้มาเท่านี้; ข้อความทั้งแถวอยู่กลาง
	Title: string?,
	Text: string?,
	Amounts: { Amount }?,
	Bar: Bar?,
	Buttons: { Button }?,
	Input: { Placeholder: string, Button: string, OnSubmit: (text: string) -> () }?,
	Cards: { Card }?,
	Well: string?, -- การ์ดอยู่ในกรอบสีเข้ม; ไม่มีการ์ดเลย = เห็นข้อความนี้แทน
	Columns: { Column }?, -- วางข้างกัน แต่ละคอลัมน์เลื่อนของตัวเอง
	Height: number?, -- ของแถวที่มี Columns; ไม่ใส่ = ที่ที่เหลือทั้งหมดในหน้าต่าง
}
export type Column = { Width: number, Rows: { Row } }
export type Window = {
	Open: () -> (),
	Close: () -> (),
	Toggle: () -> (),
	Refresh: () -> (),
	IsOpen: () -> boolean,
}

-- โทนอุ่นแบบ Clash of Clans: หน้าต่างไม้ในกรอบหิน แถวเป็นกระดาษ ปุ่มหลักสีทอง
-- ตัวหนังสือบนกระดาษสีเข้ม (Text, Soft) บนไม้สีเดียวกับกระดาษ (Row) บนปุ่มสีขาวขอบดำ
local COLORS = {
	Ink = Color3.fromRGB(36, 27, 22), -- เส้นขอบ และพื้นของตัวเลขบนจอ
	Frame = Color3.fromRGB(106, 98, 90), -- หิน: กรอบหน้าต่าง
	Roof = Color3.fromRGB(88, 74, 184), -- ม่วงของหลังคา Nexus: ป้ายชื่อหน้าต่าง การ์ดใหญ่ของฮีโร่
	Body = Color3.fromRGB(134, 90, 66), -- ไม้: เนื้อหน้าต่าง
	Well = Color3.fromRGB(94, 62, 46), -- ร่องในไม้: รอบการ์ดเล็ก และแท็บที่ปิดอยู่
	Row = Color3.fromRGB(238, 226, 202), -- กระดาษ
	Edge = Color3.fromRGB(206, 185, 150),
	Mine = Color3.fromRGB(255, 232, 150), -- แถวของตัวเองในรายชื่อ
	Won = Color3.fromRGB(214, 230, 170),
	Lost = Color3.fromRGB(245, 206, 186),
	Text = Color3.fromRGB(64, 42, 30),
	Soft = Color3.fromRGB(114, 86, 64), -- ประโยคอธิบาย
	White = Color3.new(1, 1, 1),
	Beige = Color3.fromRGB(216, 198, 156), -- ปุ่มรองบนจอ
	Gold = Color3.fromRGB(255, 204, 24), -- ปุ่มหลัก: ไปตี เปิดร้าน
	Green = Color3.fromRGB(122, 202, 48), -- ทำเลย ซื้อ
	Orange = Color3.fromRGB(246, 146, 38),
	Blue = Color3.fromRGB(76, 152, 216), -- ทั่วไป
	Red = Color3.fromRGB(222, 52, 52), -- เลิก ปิด
	Off = Color3.fromRGB(162, 156, 148), -- ยังกดไม่ได้
	Missing = Color3.fromRGB(255, 142, 130), -- ราคาที่ยังมีไม่พอ
	Crystals = Color3.fromRGB(58, 176, 255),
	Aethers = Color3.fromRGB(196, 92, 255),
	Gems = Color3.fromRGB(72, 214, 130),
}
local FONT = Enum.Font.FredokaOne -- ชื่อ ตัวเลข ปุ่ม
local TEXT_FONT = Enum.Font.BuilderSansBold -- ประโยค
local HUD_DESIGN = Vector2.new(1000, 480) -- ขนาดจอที่ออกแบบไว้ จอจริงย่อขยายตามเอง
local WINDOW_SIZE = Vector2.new(660, 440)
local WINDOW_MARGIN = Vector2.new(40, 40) -- ที่ว่างรอบหน้าต่างบนจอที่ออกแบบไว้
local HEADER = 38
local TAB_HEIGHT = 34
local FRAME = 8 -- ความหนากรอบหน้าต่าง
local PAD = 10
local GAP = 10
local TITLE_GAP = 4 -- ใต้หัวข้อเตี้ย: อยู่ติดกับของที่มันเป็นหัวข้อ
local BIG_BUTTON, BIG_TEXT = 48, 24
local SCROLL_BAR = 8
local CARD_SIZES: { [string]: Vector2 } = {
	Normal = Vector2.new(115, 150),
	Small = Vector2.new(72, 76),
	Tall = Vector2.new(128, 272), -- กับปุ่มหนึ่งแถวข้างใต้ = เต็มหน้าต่างพอดี
	Taller = Vector2.new(128, 298), -- กับหัวข้อเตี้ยข้างบน = เต็มหน้าต่างพอดี
}
local CARD_BAR = 18 -- ความสูงของแถบบนรูปในการ์ด
local CARD_BUTTON = Vector2.new(34, 30)
local SLOT = 44
local SLOT_COLOR = COLORS.Crystals:Lerp(COLORS.White, 0.55)
local PICTURE_SIZE, SMALL_PICTURE = 60, 40
local WELL_PAD = 7
local STAR_SIZE = 72
local MIN_TEXT_WIDTH = 210 -- ปุ่มเหลือที่ให้ข้อความน้อยกว่านี้ = ปุ่มลงไปอยู่ใต้ข้อความ
local LIP = 4 -- ขอบล่างของปุ่ม และระยะที่ปุ่มยุบตอนกด
local ICON_RATIO = 1.35 -- ไอคอนสูงกว่าตัวหนังสือข้างๆ เท่านี้
local WRAP_SPARE = 0.97 -- วัดข้อความให้แคบกว่าที่จริงนิดหนึ่ง: ย่อขยายแล้วตัวอักษรกว้างไม่เท่าเดิมเป๊ะ
local SURE_SECONDS = 3
local HOLD_SECONDS, REPEAT_SECONDS = 0.4, 0.1 -- กดค้างนานเท่านี้ถึงเริ่มทำซ้ำ แล้วทำทุกๆ เท่านี้
local POP = TweenInfo.new(0.18, Enum.EasingStyle.Back, Enum.EasingDirection.Out)

local function shade(at: number, light: number): ColorSequenceKeypoint
	return ColorSequenceKeypoint.new(at, Color3.new(light, light, light))
end
-- เงาแบบการ์ตูน: ครึ่งบนสว่างกว่าครึ่งล่าง
local GLOSS = ColorSequence.new({ shade(0, 1), shade(0.48, 1), shade(0.5, 0.9), shade(1, 0.9) })
-- เนื้อหน้าต่างเป็นไม้สี่แผ่น: แต่ละแผ่นเข้มลงนิดหนึ่ง แล้วมีร่องเข้มบางๆ คั่น
local planks = { shade(0, 1) }
for gap = 0.25, 0.75, 0.25 do
	table.insert(planks, shade(gap - 0.01, 0.92))
	table.insert(planks, shade(gap - 0.007, 0.76))
	table.insert(planks, shade(gap - 0.002, 0.76))
	table.insert(planks, shade(gap, 1))
end
table.insert(planks, shade(1, 0.92))
local WOOD = ColorSequence.new(planks)

local Ui = {}
Ui.COLORS = COLORS
Ui.refresh = nil :: any -- ตัวจริงอยู่ท้ายไฟล์

-- เงินที่มีตอนนี้ (มาจากเซฟ ดูท้ายไฟล์)
Ui.money = { Crystals = 0, Aethers = 0, Gems = 0, Moonstones = 0 } :: { [string]: number }

-- ที่ของแถวในหน้าต่างกว้างเท่านี้: ผลรวมของคอลัมน์กับช่องว่างระหว่างกันต้องไม่เกินนี้
function Ui.rowWidth(windowWidth: number): number
	return windowWidth - 2 * (FRAME + PAD) - SCROLL_BAR
end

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
function Ui.outline(parent: Instance, thickness: number, isText: boolean?): UIStroke
	return Ui.new("UIStroke", parent, {
		Name = if isText then "TextOutline" else "Outline",
		ApplyStrokeMode = if isText then Enum.ApplyStrokeMode.Contextual else Enum.ApplyStrokeMode.Border,
		Color = COLORS.Ink,
		Thickness = thickness,
	})
end

function Ui.gloss(parent: Instance)
	Ui.new("UIGradient", parent, { Color = GLOSS, Rotation = 90 })
end

-- outline = ความหนาของขอบเข้มรอบตัวหนังสือ
function Ui.label(parent: Instance, properties: { [string]: any }, outline: number?): TextLabel
	local label = Ui.new("TextLabel", nil, {
		BackgroundTransparency = 1,
		Font = FONT,
		TextColor3 = COLORS.White,
		TextSize = 16,
	})
	for key, value in properties do
		label[key] = value
	end
	if outline then
		Ui.outline(label, outline, true)
	end
	label.Parent = parent
	return label
end

-- ขนาดของข้อความบนจอ; ใช้กับอีโมจิไม่ได้ (ได้ความกว้างของตัวอักษรที่ฟอนต์ไม่มี)
function Ui.measure(text: string, size: number, font: Enum.Font?, width: number?): Vector2
	return TextService:GetTextSize(text, size, font or FONT, Vector2.new(width or 10000, 10000))
end

-- ตัวอักษรใหญ่สุดที่ไม่เกิน size และยังอยู่ในบรรทัดเดียว
function Ui.fittingSize(text: string, size: number, width: number): number
	return math.floor(size * math.min(1, width / math.max(1, Ui.measure(text, size).X)))
end

-- name = ชื่อใน Icons.luau; ชื่อของ Instance คือคำที่ไอคอนแทน เทสจึงอ่านไอคอนออก
function Ui.setIcon(icon: TextLabel, name: string)
	local source = Icons[name] or name
	local isImage = source:sub(1, 3) == "rbx"
	local image = icon:FindFirstChildOfClass("ImageLabel") :: ImageLabel
	icon.Name = name
	icon.Text = if isImage then "" else source
	image.Visible = isImage
	image.Image = if isImage then source else ""
end

function Ui.icon(parent: Instance, name: string, size: number, properties: { [string]: any }?): TextLabel
	local icon = Ui.label(parent, { Size = UDim2.fromOffset(size, size), TextSize = math.floor(size * 0.8) })
	Ui.new("ImageLabel", icon, {
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		ScaleType = Enum.ScaleType.Fit,
	})
	Ui.setIcon(icon, name)
	for key, value in (properties or {}) :: { [string]: any } do
		(icon :: any)[key] = value
	end
	return icon
end

-- ดาวสามดวง; ฟังก์ชันที่คืนมาบอกว่าได้แล้วกี่ดวง
function Ui.stars(parent: Instance, size: number): (Frame, (count: number) -> ())
	local step = size * 1.05
	local frame = Ui.new("Frame", parent, {
		Name = "Stars",
		BackgroundTransparency = 1,
		Size = UDim2.fromOffset(2 * step + size, size),
	})
	local stars: { TextLabel } = {}
	for index = 1, 3 do
		stars[index] = Ui.icon(frame, "NoStar", size, { Position = UDim2.fromOffset((index - 1) * step, 0) })
	end
	local function set(count: number)
		for index, star in stars do
			local name = if index <= count then "Star" else "NoStar"
			if name == "Star" and star.Name ~= name then
				Ui.pop(star, 2) -- เพิ่งได้มา
				Sounds.play("Star")
			end
			Ui.setIcon(star, name)
			star.TextTransparency = if index <= count then 0 else 0.72
		end
	end
	return frame, set
end

-- เด้งขึ้นมา: ใช้กับของที่ผู้เล่นเพิ่งทำให้โผล่ขึ้นมา
function Ui.pop(object: GuiObject, from: number?)
	if GuiService.ReducedMotionEnabled then
		return
	end
	local scale: any = object:FindFirstChild("Pop") or Ui.new("UIScale", object, { Name = "Pop" })
	scale.Scale = from or 0.85
	TweenService:Create(scale, POP, { Scale = 1 }):Play()
end

-- ── จอ ───────────────────────────────────────────────────────────
local function screenScale(design: Vector2): number
	local screen = workspace.CurrentCamera.ViewportSize
	return math.clamp(math.min(screen.X / design.X, screen.Y / design.Y), 0.6, 1.5)
end

-- ผืนที่วัดเป็นหน่วยของจอที่ออกแบบไว้: ของข้างในไม่ต้องรู้ขนาดจอจริง
local function createCanvas(gui: Instance): (Frame, (factor: number) -> ())
	local canvas: Frame = Ui.new("Frame", gui, { Name = "Canvas", BackgroundTransparency = 1 })
	local scale = Ui.new("UIScale", canvas, {})
	local function setScale(factor: number)
		scale.Scale = factor
		canvas.Size = UDim2.fromScale(1 / factor, 1 / factor) -- UIScale คูณส่วน Scale ด้วย
	end
	return canvas, setScale
end

-- จอหนึ่งชั้น; isFull = เริ่มจากขอบบนสุดของจอ ไม่งั้นเริ่มใต้แถบปุ่มของ Roblox
function Ui.screen(name: string, displayOrder: number, isFull: boolean?, design: Vector2?): Frame
	local gui = Ui.new("ScreenGui", Players.LocalPlayer:WaitForChild("PlayerGui"), {
		Name = name,
		DisplayOrder = displayOrder,
		ResetOnSpawn = false,
		ScreenInsets = if isFull then Enum.ScreenInsets.DeviceSafeInsets else Enum.ScreenInsets.CoreUISafeInsets,
		ClipToDeviceSafeArea = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling, -- Instance.new ให้ Global มา: ลูกหลุดไปอยู่หลังแม่ได้
	})
	local canvas, setScale = createCanvas(gui)
	local function fit()
		setScale(screenScale(design or HUD_DESIGN))
	end
	workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(fit)
	fit()
	return canvas
end

function Ui.setShown(canvas: Frame, isShown: boolean)
	(canvas.Parent :: LayerCollector).Enabled = isShown
end

-- ── ป้ายลอยเหนือตึก ──────────────────────────────────────────────
local STUDS_PER_UNIT = 0.13 -- ขนาดของป้ายที่อยู่ในโลก: 100 หน่วย = 13 studs (ตึกใหญ่กว้าง 12)
local inWorld: { [BillboardGui]: (factor: number) -> () } = {}
local worldFactor = 1

-- กล้องบอกทุกเฟรมว่าอยู่ไกลแค่ไหน ป้ายที่อยู่ในโลกจึงเล็กและใหญ่ไปพร้อมกับตึก
function Ui.setZoom(distance: number)
	local camera = workspace.CurrentCamera
	local studsOnScreen = 2 * math.tan(math.rad(camera.FieldOfView / 2)) * distance
	local factor = camera.ViewportSize.Y / studsOnScreen * STUDS_PER_UNIT
	if math.abs(factor / worldFactor - 1) < 0.01 then
		return
	end
	worldFactor = factor
	for gui, resize in inWorld do
		if gui.Parent then
			resize(factor)
		else
			inWorld[gui] = nil -- ถูก Destroy ไปแล้ว
		end
	end
end

-- isInWorld = ขนาดคงที่เทียบกับตึก; ไม่ใส่ = ขนาดคงที่บนจอ สำหรับของที่ต้องกดหรืออ่านได้ทุกระยะซูม
-- เลิกใช้แล้ว Destroy ตัวแม่ของผืนที่คืนมา
function Ui.billboard(parent: Instance, name: string, adornee: Instance?, size: Vector2, isInWorld: boolean?): Frame
	local gui = Ui.new("BillboardGui", nil, {
		Name = name,
		Active = true,
		Adornee = adornee,
		AlwaysOnTop = true,
		LightInfluence = 0,
		ResetOnSpawn = false,
		SizeOffset = Vector2.new(0, 0.5), -- ขอบล่างของป้ายอยู่ตรงจุดที่แขวน
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	})
	local canvas, setScale = createCanvas(gui)
	local function resize(factor: number)
		gui.Size = UDim2.fromOffset(size.X * factor, size.Y * factor)
		setScale(factor)
	end
	resize(if isInWorld then worldFactor else screenScale(HUD_DESIGN))
	if isInWorld then
		inWorld[gui] = resize
	end
	gui.Parent = parent
	return canvas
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

-- ปุ่มที่ต้องจ่าย: มีไม่พอแล้วเป็นสีเทาและบอกว่าขาดอะไร; seconds = เวลาที่ต้องรอหลังจ่าย
function Ui.buy(text: string?, resource: string, amount: number, onClick: () -> (), seconds: number?): Button
	local isMissing = Ui.money[resource] < amount
	local amounts: { Amount } =
		{ { Icon = resource, Text = Ui.number(amount), Color = if isMissing then COLORS.Missing else nil } }
	if seconds and seconds > 0 then
		table.insert(amounts, { Icon = "Time", Text = Ui.time(seconds) })
	end
	return {
		Text = text,
		Amounts = amounts,
		WhyNot = if isMissing then `Not enough {resource}` else nil,
		OnClick = onClick,
	}
end

-- ── ไอคอนกับตัวเลขเรียงกัน ───────────────────────────────────────
export type Line = {
	Frame: Frame,
	Outline: number?,
	Parts: { { Frame: Frame, Icon: TextLabel, Label: TextLabel } },
}

function Ui.line(parent: Instance, outline: number?): Line
	return {
		Frame = Ui.new("Frame", parent, { Name = "Line", BackgroundTransparency = 1 }),
		Outline = outline,
		Parts = {},
	}
end

-- คืนขนาดที่ใช้จริง; ล้น width แล้วขึ้นบรรทัดใหม่
function Ui.drawLine(line: Line, amounts: { Amount }, size: number, color: Color3, width: number?): Vector2
	local height = math.round(size * ICON_RATIO)
	local x, y, widest = 0, 0, 0
	for index, amount in amounts do
		local part = line.Parts[index]
		if not part then
			local frame: Frame = Ui.new("Frame", line.Frame, { Name = "Amount", BackgroundTransparency = 1 })
			local label = Ui.label(frame, { Name = "Label", TextXAlignment = Enum.TextXAlignment.Left }, line.Outline)
			part = { Frame = frame, Label = label, Icon = Ui.icon(frame, "", height) }
			line.Parts[index] = part
		end
		local left = if amount.Icon then height + 4 else 0
		local total = left + Ui.measure(amount.Text, size).X
		if x > 0 and width and x + total > width then
			x, y = 0, y + height + 4
		end
		part.Frame.Visible = true
		part.Frame.Position = UDim2.fromOffset(x, y)
		part.Frame.Size = UDim2.fromOffset(total, height)
		part.Icon.Visible = amount.Icon ~= nil
		part.Icon.Size = UDim2.fromOffset(height, height)
		part.Icon.TextSize = math.floor(height * 0.8)
		Ui.setIcon(part.Icon, amount.Icon or "")
		part.Label.Position = UDim2.fromOffset(left, 0)
		part.Label.Size = UDim2.new(1, -left, 1, 0)
		part.Label.Text = amount.Text
		part.Label.TextSize = size
		part.Label.TextColor3 = amount.Color or color
		x += total
		widest = math.max(widest, x)
		x += 12
	end
	for index = #amounts + 1, #line.Parts do
		line.Parts[index].Frame.Visible = false
	end
	line.Frame.Visible = #amounts > 0
	line.Frame.Size = UDim2.fromOffset(widest, y + height)
	return Vector2.new(widest, y + height)
end

-- ── แถบวัด ───────────────────────────────────────────────────────
export type Meter = { Frame: Frame, Fill: Frame, Label: TextLabel }

function Ui.meter(parent: Instance, properties: { [string]: any }): Meter
	local frame = Ui.new("Frame", nil, { Name = "Meter", BackgroundColor3 = COLORS.Ink, BorderSizePixel = 0 })
	for key, value in properties do
		frame[key] = value
	end
	Ui.round(frame, 7)
	local fill = Ui.new("Frame", frame, { Name = "Fill", Position = UDim2.fromOffset(2, 2), BorderSizePixel = 0 })
	Ui.round(fill, 5)
	Ui.gloss(fill)
	local label = Ui.label(frame, { Name = "Label", Size = UDim2.fromScale(1, 1), TextSize = 15, ZIndex = 2 }, 1.5)
	frame.Parent = parent
	return { Frame = frame, Fill = fill, Label = label }
end

function Ui.setMeter(meter: Meter, part: number, text: string, color: Color3?)
	part = math.clamp(part, 0, 1)
	meter.Fill.Visible = part > 0
	meter.Fill.Size = UDim2.new(part, -4 * part, 1, -4)
	meter.Fill.BackgroundColor3 = color or COLORS.Blue
	meter.Label.Text = text
end

-- ── รูปโมเดล ─────────────────────────────────────────────────────
-- รูปของตึกหรือทหาร; kind = โฟลเดอร์ใน Assets
function Ui.picture(kind: "Units" | "Structure", name: string, level: number): Picture
	local unitData = if kind == "Units" then UnitConfig:GetUnitData(name) else nil
	if unitData and unitData.IsPlayer then
		local userId = Players.LocalPlayer.UserId
		return {
			Icon = if userId > 0 then `rbxthumb://type=Avatar&id={userId}&w=420&h=420` else "Robot",
			IsBody = true,
		}
	end
	local folder = ReplicatedStorage:WaitForChild("Assets"):WaitForChild(kind)
	return { Folder = folder:FindFirstChild(name), Name = name, Level = math.max(1, level) }
end

-- สีของการ์ด: ทหารสีฟ้า เวทมนตร์สีม่วง
function Ui.unitColor(unitEnum: number): Color3
	return if UnitConfig.SpellOf(unitEnum) then COLORS.Aethers else COLORS.Crystals
end

-- รูปของสกิล: ทหารที่มันเรียกมา หรือไอคอนชื่อเดียวกัน
function Ui.skill(name: string, level: number): Picture
	local skill = SkillConfig.Get(name)
	return if skill and skill.Summon then Ui.picture("Units", skill.Summon, level) else { Icon = name }
end

-- หน้าของผู้เล่น; UserId 0 = ฐานที่คอมพิวเตอร์สร้าง, ติดลบ = คนทดสอบใน Studio ซึ่งไม่มีรูป
function Ui.face(userId: number): Picture
	return { Icon = if userId > 0 then `rbxthumb://type=AvatarHeadShot&id={userId}&w=150&h=150` else "Robot" }
end

-- ถ่ายรูปโมเดลลงใน ViewportFrame ให้เต็มกรอบพอดี; aspect = ความกว้างต่อความสูงของกรอบ (กว้างกว่าสูง = 1)
function Ui.photograph(viewPort: ViewportFrame, model: Model, aspect: number)
	viewPort:ClearAllChildren()
	model.Parent = viewPort

	local camera = Instance.new("Camera")
	camera.FieldOfView = 30
	viewPort.CurrentCamera = camera
	camera.Parent = viewPort

	local boundsCF, boundsSize = model:GetBoundingBox()
	-- มุมเดียวกับกล้องของเกม (CameraController): เห็นหน้าตึกด้านที่จะเห็นในฐาน
	local rotation = CFrame.fromEulerAnglesYXZ(math.rad(-32), math.rad(225), 0)
	if model:FindFirstChildWhichIsA("AnimationController", true) then
		-- ตัวละคร: ถ่ายจากด้านหน้า ไม่ว่าโมเดลจะหันไปทางไหน
		rotation = boundsCF.Rotation * CFrame.fromEulerAnglesYXZ(math.rad(-15), math.rad(205), 0)
	end

	-- ถอยกล้องจนทุกมุมของกล่องที่ครอบโมเดลอยู่ในภาพ
	local slope = math.tan(math.rad(camera.FieldOfView / 2))
	local distance = 0
	for corner = 0, 7 do
		local side = Vector3.new(corner % 2 - 0.5, corner // 2 % 2 - 0.5, corner // 4 - 0.5)
		local seen = rotation:VectorToObjectSpace(boundsCF:VectorToWorldSpace(side * boundsSize))
		distance = math.max(distance, math.max(math.abs(seen.X) / aspect, math.abs(seen.Y)) / slope + seen.Z)
	end
	local offset = rotation:VectorToWorldSpace(Vector3.new(0, 0, distance))

	camera.CFrame = CFrame.lookAt(boundsCF.Position + offset, boundsCF.Position)
	viewPort.LightDirection = -offset.Unit
	viewPort.Ambient = Color3.fromRGB(200, 200, 210)
end

export type Photo = {
	Frame: Frame,
	Icon: TextLabel,
	View: ViewportFrame,
	Of: string?, -- โมเดลที่อยู่ในรูปตอนนี้ ไม่ต้องถ่ายใหม่ทุกวินาที
}

function Ui.photo(parent: Instance, properties: { [string]: any }): Photo
	local frame = Ui.new("Frame", nil, { Name = "Photo", BackgroundColor3 = COLORS.Edge, BorderSizePixel = 0 })
	for key, value in properties do
		frame[key] = value
	end
	Ui.round(frame, 9)
	local icon = Ui.icon(frame, "", 0, {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.72, 0.72),
	})
	local view = Ui.new("ViewportFrame", frame, { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1 })
	frame.Parent = parent
	return { Frame = frame, Icon = icon, View = view }
end

function Ui.setPhoto(photo: Photo, picture: Picture)
	photo.Icon.Visible = picture.Icon ~= nil
	photo.View.Visible = picture.Icon == nil
	local size = photo.Frame.Size
	local aspect = math.min(1, size.X.Offset / size.Y.Offset)
	if picture.Icon then
		local isBody = picture.IsBody == true and picture.Icon:sub(1, 3) == "rbx"
		local image = photo.Icon:FindFirstChildOfClass("ImageLabel") :: ImageLabel
		image.ScaleType = if isBody then Enum.ScaleType.Crop else Enum.ScaleType.Fit
		photo.Icon.Size = if isBody then UDim2.fromScale(1, 1) else UDim2.fromScale(0.72, 0.72)
		photo.Icon.TextSize = math.floor(size.Y.Offset * aspect * 0.58) -- TextScaled วัดอีโมจิผิด
		Ui.setIcon(photo.Icon, picture.Icon)
		return
	end
	local name, level = picture.Name or "", picture.Level or 1
	if photo.Of ~= `{name}/{level}/{aspect}` then
		photo.Of = `{name}/{level}/{aspect}`
		Ui.photograph(photo.View, Placeholder.forLevel(picture.Folder, name, level, Vector3.one * 4), aspect)
	end
end

-- ดาว level; ฟังก์ชันที่คืนมาเปลี่ยนตัวเลข (nil = ซ่อน)
function Ui.levelStar(
	parent: Instance,
	size: number,
	properties: { [string]: any }
): ((level: number?) -> (), TextLabel)
	local star = Ui.icon(parent, "Level", size, properties)
	local number = Ui.label(
		star,
		{ Name = "Number", Size = UDim2.new(1, 0, 1, 2), TextSize = math.round(size * 0.5), ZIndex = 2 },
		1.5
	)
	return function(level: number?)
		star.Visible = level ~= nil
		number.Text = tostring(level or "")
	end, star
end

-- ── ปุ่ม ─────────────────────────────────────────────────────────
function Ui.paint(button: GuiButton, color: Color3)
	button.BackgroundColor3 = color:Lerp(COLORS.Ink, 0.45);
	(button:FindFirstChild("Face") :: Frame).BackgroundColor3 = color
end

-- ปุ่มนูน: ตัวปุ่มคือขอบล่างสีเข้ม, Face ที่คืนมาด้วยคือหน้าปุ่มซึ่งยุบลงตอนกด (ใส่ของใน Face)
function Ui.button(parent: Instance, color: Color3, radius: number, properties: { [string]: any }): (TextButton, Frame)
	local button = Ui.new("TextButton", nil, { AutoButtonColor = false, BorderSizePixel = 0, Text = "" })
	for key, value in properties do
		button[key] = value
	end
	Ui.round(button, radius)
	Ui.outline(button, 2)
	local face = Ui.new("Frame", button, { Name = "Face", Size = UDim2.new(1, 0, 1, -LIP), BorderSizePixel = 0 })
	Ui.round(face, radius)
	Ui.gloss(face)
	Ui.paint(button, color)
	button:GetPropertyChangedSignal("GuiState"):Connect(function()
		face.Position = UDim2.fromOffset(0, if button.GuiState == Enum.GuiState.Press then LIP - 1 else 0)
	end)
	button.Parent = parent
	return button, face
end

-- แตะ = tap หนึ่งครั้ง; ข้อมูลที่วาดอยู่มี Repeats = กดค้างแล้วทำซ้ำจนปล่อย หรือจนกดไม่ได้แล้ว (WhyNot)
local function onTap(button: GuiButton, view: { Data: any }, tap: () -> ())
	local press, isRepeated = 0, false
	button:GetPropertyChangedSignal("GuiState"):Connect(function()
		if button.GuiState ~= Enum.GuiState.Press then
			return
		end
		press += 1
		isRepeated = false
		local mine, place = press, button.AbsolutePosition
		task.wait(HOLD_SECONDS)
		while
			mine == press
			and button.GuiState == Enum.GuiState.Press
			and button.AbsolutePosition == place -- ปุ่มขยับ = กำลังลากเลื่อนรายการ ไม่ได้กดค้าง
			and button.Visible
			and view.Data.Repeats
			and not view.Data.WhyNot
		do
			isRepeated = true
			Sounds.play("Click")
			tap()
			task.wait(REPEAT_SECONDS)
		end
	end)
	button.Activated:Connect(function()
		if not isRepeated then -- ปล่อยนิ้วหลังกดค้าง ไม่นับเป็นอีกครั้ง
			tap()
		end
		isRepeated = false
	end)
end

-- ปุ่มที่วาดจากข้อมูล (Button)
export type ButtonView = {
	Button: TextButton,
	Label: TextLabel,
	Line: Line,
	Data: Button,
	Asked: string?, -- คำถามที่ถามไปแล้ว รอกดซ้ำ
	AskedUntil: number,
}

local function buttonSize(data: Button): Vector2
	local text = if data.Text then Ui.measure(data.Text, 16).X else 0
	local amounts = -12
	for _, amount in (data.Amounts or {}) :: { Amount } do
		amounts += Ui.measure(amount.Text, 16).X + (if amount.Icon then 26 else 0) + 12
	end
	return Vector2.new(math.max(64, math.max(text, amounts) + 26), if data.Text and data.Amounts then 56 else 40)
end

-- size = nil: พอดีกับข้อความ; คืนขนาดปุ่ม
function Ui.drawButton(view: ButtonView, data: Button, size: Vector2?, textSize: number?): Vector2
	local fitted = size or buttonSize(data)
	local letters = textSize or 16
	view.Data = data
	if view.Asked ~= data.Sure or os.clock() > view.AskedUntil then
		view.Asked = nil -- แถวเลื่อนไปเป็นของคนอื่นแล้ว หรือปล่อยไว้นานเกิน: ถามใหม่
	end
	local text = if view.Asked then "Sure?" elseif data.IsBig then nil else data.Text
	local amounts: { Amount } = if view.Asked
		then {}
		elseif data.IsBig then { { Icon = data.Icon, Text = data.Text or "" } }
		else data.Amounts or {}
	local isTwoLines = text ~= nil and #amounts > 0
	view.Button.Visible = true
	view.Button.Name = data.Text or "Buy"
	view.Button.Size = UDim2.fromOffset(fitted.X, fitted.Y)
	Ui.paint(
		view.Button,
		if view.Asked then COLORS.Red elseif data.WhyNot then COLORS.Off else data.Color or COLORS.Green
	)
	view.Label.Visible = text ~= nil
	view.Label.Text = text or ""
	view.Label.TextSize = letters
	view.Label.Position = UDim2.fromOffset(0, if isTwoLines then 7 else 0)
	view.Label.Size = if isTwoLines then UDim2.new(1, 0, 0, letters) else UDim2.fromScale(1, 1)
	Ui.drawLine(view.Line, amounts, letters, COLORS.White)
	view.Line.Frame.AnchorPoint = Vector2.new(0.5, if isTwoLines then 1 else 0.5)
	view.Line.Frame.Position = if isTwoLines then UDim2.new(0.5, 0, 1, -4) else UDim2.fromScale(0.5, 0.5)
	return fitted
end

function Ui.createButton(parent: Instance, properties: { [string]: any }?): ButtonView
	local button, face = Ui.button(parent, COLORS.Green, 10, properties or {})
	local view: ButtonView = {
		Button = button,
		Label = Ui.label(face, { Name = "Label" }, 1.5),
		Line = Ui.line(face, 1.5),
		Data = { OnClick = function() end },
		AskedUntil = 0,
	}
	onTap(button, view, function()
		local data = view.Data
		if data.WhyNot then
			Ui.toast(data.WhyNot)
		elseif data.Sure and view.Asked ~= data.Sure then
			view.Asked, view.AskedUntil = data.Sure, os.clock() + SURE_SECONDS
			local size = button.Size
			Ui.drawButton(view, data, Vector2.new(size.X.Offset, size.Y.Offset), view.Label.TextSize)
			Ui.toast(data.Sure)
		else
			view.Asked = nil
			data.OnClick()
		end
	end)
	return view
end

-- จุดแดงบอกจำนวนที่มุมขวาบน; count = 0 ไม่โชว์
function Ui.setBadge(parent: Instance, count: number)
	local badge: any = parent:FindFirstChild("Badge")
	if not badge then
		badge = Ui.label(parent, {
			Name = "Badge",
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.new(1, -5, 0, 5),
			BackgroundTransparency = 0,
			BackgroundColor3 = COLORS.Red,
			TextSize = 14,
			ZIndex = 5,
		})
		Ui.round(badge, 11)
		Ui.outline(badge, 2)
	end
	badge.Visible = count > 0
	badge.Text = tostring(count)
	badge.Size = UDim2.fromOffset(math.max(22, Ui.measure(badge.Text, 14).X + 12), 22)
end

-- ── การ์ด ────────────────────────────────────────────────────────
type CardView = {
	Button: TextButton,
	Face: Frame,
	Photo: Photo,
	Count: TextLabel,
	SetLevel: (level: number?) -> (),
	Star: TextLabel,
	Badge: TextLabel,
	Meter: Meter?,
	Corner: TextLabel,
	Info: TextButton,
	Title: TextLabel,
	Strip: Frame,
	Line: Line,
	Extra: ButtonView?,
	Slots: { SlotView },
	Data: Card,
}
type SlotView = { Button: TextButton, Photo: Photo, Data: Slot }

local function createSlot(parent: Instance, slot: Slot): SlotView
	local button, face = Ui.button(parent, SLOT_COLOR, 9, { Size = UDim2.fromOffset(SLOT, SLOT), ZIndex = 3 })
	local view: SlotView = {
		Button = button,
		Photo = Ui.photo(face, { Size = UDim2.fromOffset(SLOT, SLOT - LIP), BackgroundTransparency = 1 }),
		Data = slot,
	}
	button.Activated:Connect(function()
		view.Data.OnClick()
	end)
	return view
end

local function createCard(parent: Instance): CardView
	local button, face = Ui.button(parent, COLORS.Blue, 12, {})
	local photo = Ui.photo(face, { Position = UDim2.fromOffset(6, 6) })
	local count = Ui.label(photo.Frame, {
		Name = "Count",
		ZIndex = 2,
		Position = UDim2.fromOffset(5, 3),
		Size = UDim2.fromOffset(60, 18),
		TextSize = 18,
		TextXAlignment = Enum.TextXAlignment.Left,
	}, 2)
	local setLevel, star = Ui.levelStar(photo.Frame, 28, { ZIndex = 2 })
	local badge = Ui.label(photo.Frame, {
		Name = "Badge",
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.new(1, -3, 1, -3),
		ZIndex = 2,
		BackgroundTransparency = 0,
		BackgroundColor3 = COLORS.Ink,
		TextSize = 14,
	})
	Ui.round(badge, 7)
	local corner = Ui.icon(photo.Frame, "", 24, {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, 0, 0, 1),
		ZIndex = 2,
	})
	local info = Ui.new("TextButton", face, {
		Name = "Info",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, 1, 0, -1),
		Size = UDim2.fromOffset(40, 40), -- ใหญ่กว่ารูป: นิ้วกดโดน
		BackgroundTransparency = 1,
		Text = "",
		ZIndex = 3,
	})
	Ui.new("ImageLabel", info, {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(22, 22),
		BackgroundTransparency = 1,
		Image = Icons.Info,
	})
	local title = Ui.label(face, { Name = "Title", Size = UDim2.new(1, -8, 0, 16), ZIndex = 2 }, 1.5)
	local strip = Ui.new("Frame", face, { Name = "Strip", BorderSizePixel = 0, ZIndex = 2 })
	Ui.round(strip, 8)

	local view: CardView = {
		Button = button,
		Face = face,
		Photo = photo,
		Count = count,
		SetLevel = setLevel,
		Star = star,
		Badge = badge,
		Corner = corner,
		Info = info,
		Title = title,
		Strip = strip,
		Line = Ui.line(strip, 1.5),
		Slots = {},
		Data = nil :: any,
	}
	onTap(button, view, function()
		if view.Data.WhyNot then
			Ui.toast(view.Data.WhyNot)
		else
			view.Data.OnClick()
		end
	end)
	info.Activated:Connect(function()
		Ui.toast(view.Data.Info or "")
	end)
	return view
end

-- ช่องใส่ของแถวละสองช่อง เหนือชื่อบนการ์ด (เหลือช่องเดียว = อยู่กลาง)
local function drawSlots(view: CardView, slots: { Slot }, width: number, bottom: number)
	local lines = math.ceil(#slots / 2)
	for index, slot in slots do
		view.Slots[index] = view.Slots[index] or createSlot(view.Face, slot)
		local slotView = view.Slots[index]
		slotView.Data = slot
		slotView.Button.Visible = true
		slotView.Button.Name = slot.Name
		Ui.setPhoto(slotView.Photo, slot.Picture or { Icon = "+" })
		Ui.paint(slotView.Button, if slot.Picture and not slot.IsOff then SLOT_COLOR else COLORS.Off)
		local isAlone = index == #slots and index % 2 == 1
		local side = if isAlone then 0 elseif index % 2 == 1 then -1 else 1
		slotView.Button.Position = UDim2.fromOffset(
			width / 2 + side * (SLOT / 2 + 3) - SLOT / 2,
			bottom - (lines - (index - 1) // 2) * (SLOT + 5) + 5
		)
	end
	for index = #slots + 1, #view.Slots do
		view.Slots[index].Button.Visible = false
	end
end

local function drawCard(view: CardView, card: Card)
	view.Data = card
	local color = if card.IsOff then COLORS.Off else card.Color
	local size = CARD_SIZES[card.Shape or "Normal"]
	local isSmall = card.Shape == "Small"
	local isTall = card.Shape == "Tall" or card.Shape == "Taller"
	view.Button.Visible = true
	view.Button.Name = card.Name
	view.Button.Size = UDim2.fromOffset(size.X, size.Y)
	Ui.paint(view.Button, color)
	local outline = view.Button:FindFirstChild("Outline") :: UIStroke
	outline.Color = if card.IsPicked then COLORS.Gold else COLORS.Ink
	outline.Thickness = if card.IsPicked then 4 else 2

	-- จากล่างขึ้นบน: แถบราคา ชื่อ ช่องใส่ของ แล้วรูปได้ที่ที่เหลือ (Tall กับ Small: รูปอยู่ข้างหลังทุกอย่าง)
	local bottom = size.Y - LIP - 6
	local stripTop = if isTall and not card.Amounts then bottom else bottom - 28
	local titleTop = stripTop - 20
	drawSlots(view, card.Slots or {}, size.X, titleTop - 5)
	local photoSize = Vector2.new(size.X - 12, (if isTall or isSmall then bottom else titleTop - 4) - 6)
	view.Photo.Frame.Size = UDim2.fromOffset(photoSize.X, photoSize.Y)
	view.Strip.Position = UDim2.fromOffset(6, stripTop)
	view.Title.Position = UDim2.fromOffset(4, titleTop)
	view.Title.Visible = not isSmall
	Ui.setPhoto(view.Photo, card.Picture)
	view.Photo.Frame.BackgroundColor3 = color:Lerp(COLORS.White, if isTall then 0.1 else 0.72)
	view.Photo.View.ImageColor3 = if card.IsOff then COLORS.Off else COLORS.White
	view.Count.Text = card.Count or ""
	view.SetLevel(card.Level)
	local bar, meter = card.Bar, view.Meter
	if bar and not meter then
		local created = Ui.meter(view.Photo.Frame, {
			AnchorPoint = Vector2.new(0, 1),
			Position = UDim2.fromScale(0, 1),
			Size = UDim2.new(1, 0, 0, CARD_BAR),
			ZIndex = 2,
		})
		created.Label.TextSize = 13
		meter, view.Meter = created, created
	end
	if meter then
		meter.Frame.Visible = bar ~= nil
	end
	if bar and meter then
		Ui.setMeter(meter, bar.Part, bar.Text, bar.Color)
	end
	-- มุมบนว่างก็อยู่มุมบน: มุมล่างมีชื่อ (Tall) หรือ Badge (Small)
	local isStarUp = isTall or (isSmall and not card.Count)
	view.Star.AnchorPoint = Vector2.new(0, if isStarUp then 0 else 1)
	view.Star.Position = if isStarUp then UDim2.fromOffset(2, 2) else UDim2.new(0, 1, 1, if bar then -CARD_BAR else 0)
	view.Badge.Visible = card.Badge ~= nil
	view.Badge.Text = card.Badge or ""
	view.Badge.Size = UDim2.fromOffset(Ui.measure(view.Badge.Text, 14).X + 12, 20)
	view.Corner.Visible = card.Icon ~= nil
	Ui.setIcon(view.Corner, card.Icon or "")
	view.Info.Visible = card.Info ~= nil
	view.Title.Text = card.Title
	view.Title.TextSize = Ui.fittingSize(card.Title, 15, size.X - 12)

	local extra, button = view.Extra, card.Button
	if button and not extra then
		extra = Ui.createButton(view.Face)
		view.Extra = extra
	end
	if extra then
		extra.Button.Visible = button ~= nil
	end
	if extra and button then
		Ui.drawButton(extra, button, CARD_BUTTON, 24)
		-- อยู่เหนือแถบเสมอแม้ไม่มีแถบ: แถบหายไปแล้วปุ่มต้องไม่หนีนิ้ว
		extra.Button.Position = UDim2.fromOffset(size.X - 8 - CARD_BUTTON.X, 4 + photoSize.Y - CARD_BAR - CARD_BUTTON.Y)
	end
	local amounts: { Amount }, width = card.Amounts or {}, size.X - 12
	view.Strip.Visible = card.Amounts ~= nil
	view.Strip.BackgroundColor3 = color:Lerp(COLORS.Ink, 0.6)
	view.Strip.Size = UDim2.fromOffset(width, 28)
	local wanted = Ui.drawLine(view.Line, amounts, 15, COLORS.White).X
	if wanted > width - 8 then
		Ui.drawLine(view.Line, amounts, math.floor(15 * (width - 8) / wanted), COLORS.White)
	end
	view.Line.Frame.AnchorPoint = Vector2.new(0.5, 0.5)
	view.Line.Frame.Position = UDim2.fromScale(0.5, 0.5)
end

-- ── ข้อความแจ้งสั้นๆ บนจอ ────────────────────────────────────────
local openWindow: Window? = nil -- เปิดได้ทีละบาน
local toastLabel: TextLabel? = nil
local toastCount = 0
function Ui.toast(text: string)
	local label = toastLabel
	if not label then
		label = Ui.label(Ui.screen("Toast", 50), {
			AnchorPoint = Vector2.new(0.5, 0.5),
			BackgroundTransparency = 0.1,
			BackgroundColor3 = COLORS.Ink,
			TextSize = 18,
			TextWrapped = true,
		})
		Ui.round(label :: any, 16)
		Ui.new("UIPadding", label, { PaddingLeft = UDim.new(0, 14), PaddingRight = UDim.new(0, 14) })
		toastLabel = label
	end
	local shown = label :: TextLabel
	local size = Ui.measure(text, 18, FONT, 480)
	shown.Text = text
	shown.Size = UDim2.fromOffset(size.X + 40, size.Y + 22)
	shown.Position = UDim2.fromScale(0.5, if openWindow then 0.88 else 0.24) -- ไม่บังการ์ดที่เพิ่งกด
	shown.Visible = true
	Ui.pop(shown)
	toastCount += 1
	local mine = toastCount
	task.delay(2 + #text / 30, function() -- ยาวกว่า = อ่านนานกว่า
		if mine == toastCount then
			shown.Visible = false
		end
	end)
end

-- ── แถว ──────────────────────────────────────────────────────────
type RowView = {
	Frame: Frame,
	Edge: UIStroke,
	Title: TextLabel,
	Text: TextLabel,
	Line: Line,
	Buttons: { ButtonView },
	Cards: { CardView },
	Columns: { { List: ScrollingFrame, Views: { RowView } } },
	Stars: { Frame: Frame, Set: (count: number) -> () }?,
	Photo: Photo?,
	Meter: Meter?,
	Input: TextBox?,
	Row: Row,
}

local function createRow(parent: Instance, index: number): RowView
	local frame = Ui.new("Frame", parent, { Name = `Row{index}`, LayoutOrder = index, BorderSizePixel = 0 })
	Ui.round(frame, 12)
	local edge = Ui.outline(frame, 1.5)
	edge.Color = COLORS.Edge
	return {
		Frame = frame,
		Edge = edge,
		Title = Ui.label(frame, { Name = "Title", TextWrapped = true }),
		Text = Ui.label(
			frame,
			{ Name = "Text", Font = TEXT_FONT, TextSize = 16, TextColor3 = COLORS.Soft, TextWrapped = true }
		),
		Line = Ui.line(frame),
		Buttons = {},
		Cards = {},
		Columns = {},
		Row = {},
	}
end

local function createList(parent: Instance): ScrollingFrame
	local list: ScrollingFrame = Ui.new("ScrollingFrame", parent, {
		Name = "List",
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		CanvasSize = UDim2.new(),
		ScrollBarThickness = 6,
		ScrollBarImageColor3 = COLORS.Edge,
		ScrollingDirection = Enum.ScrollingDirection.Y,
	})
	-- เส้นขอบของแถวอยู่นอกแถว ไม่เผื่อที่ไว้จะโดนตัด
	Ui.new("UIPadding", list, { PaddingLeft = UDim.new(0, 3), PaddingTop = UDim.new(0, 3) })
	return list
end

-- แถวกว้าง width ที่สูงรวมกัน content อยู่ที่ x, y และเห็นได้สูงสุด room; คืนความสูงที่เห็น
local function placeList(
	list: ScrollingFrame,
	x: number,
	y: number,
	width: number,
	content: number,
	room: number
): number
	local height = math.min(room, content + 6)
	list.Position = UDim2.fromOffset(x - 3, y - 3)
	list.Size = UDim2.fromOffset(width + SCROLL_BAR + 4, height)
	list.CanvasSize = UDim2.fromOffset(0, content + 3)
	return height
end

local function submit(view: RowView)
	local input, box = view.Row.Input, view.Input
	if input and box and box.Text ~= "" then
		local text = box.Text
		box.Text = ""
		input.OnSubmit(text)
	end
end

local function createInput(view: RowView): TextBox
	local box: TextBox = Ui.new("TextBox", view.Frame, {
		Position = UDim2.fromOffset(PAD, PAD),
		BackgroundColor3 = COLORS.White,
		Font = TEXT_FONT,
		PlaceholderColor3 = COLORS.Soft,
		TextColor3 = COLORS.Text,
		TextSize = 16,
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = "",
		ClearTextOnFocus = false,
	})
	Ui.round(box, 8)
	Ui.new("UIPadding", box, { PaddingLeft = UDim.new(0, 10) })
	box.FocusLost:Connect(function(enterPressed: boolean)
		if enterPressed then
			submit(view)
		end
	end)
	return box
end

-- คืนความสูงของทุกการ์ดรวมกัน; ในกรอบเข้ม (isWell) เรียงจากซ้าย นอกนั้นอยู่กลางแถว
local function drawCards(view: RowView, cards: { Card }, width: number, isWell: boolean): number
	local size = if #cards > 0 then CARD_SIZES[cards[1].Shape or "Normal"] else CARD_SIZES.Small
	local gap, inset = if isWell then 6 else GAP, if isWell then WELL_PAD else 0
	local perRow = (width - 2 * inset + gap) // (size.X + gap)
	local left = if isWell then inset else (width + gap - math.min(perRow, #cards) * (size.X + gap)) / 2
	for index, card in cards do
		view.Cards[index] = view.Cards[index] or createCard(view.Frame)
		drawCard(view.Cards[index], card)
		local column, line = (index - 1) % perRow, (index - 1) // perRow
		view.Cards[index].Button.Position =
			UDim2.fromOffset(left + column * (size.X + gap), inset + line * (size.Y + gap))
	end
	for index = #cards + 1, #view.Cards do
		view.Cards[index].Button.Visible = false
		view.Cards[index].Button.Name = "Unused" -- บทเรียนหาการ์ดจากชื่อ ต้องเหลือใบที่เห็นใบเดียว
	end
	local lines = math.max(math.ceil(#cards / perRow), if isWell then 1 else 0)
	return math.max(0, lines * (size.Y + gap) - gap + 2 * inset)
end

-- แถวที่มีแต่ปุ่ม: เรียงไปทางขวา ล้นแล้วขึ้นบรรทัดใหม่; ปุ่มเดียว = ปุ่มกว้างกลางแถว
local function drawButtons(view: RowView, buttons: { Button }, width: number): number
	local x, y, height = 0, 0, 0
	local hasBig = #buttons > 0 and buttons[#buttons].IsBig
	for index, data in buttons do
		local size = buttonSize(data)
		if hasBig then
			size = Vector2.new(if data.IsBig then width - x else size.X, BIG_BUTTON)
		elseif #buttons == 1 then
			size = Vector2.new(math.max(size.X, math.min(width, 170)), size.Y)
		end
		Ui.drawButton(view.Buttons[index], data, size, if data.IsBig then BIG_TEXT else nil)
		if x > 0 and x + size.X > width then
			x, y = 0, y + height + 8
		end
		view.Buttons[index].Button.Position = UDim2.fromOffset(if #buttons == 1 then (width - size.X) / 2 else x, y)
		x += size.X + 8
		height = size.Y
	end
	return y + height
end

type Block = { Object: GuiObject, Width: number, Height: number }

-- ดาว ชื่อ ข้อความ ตัวเลข และแถบวัดของแถว จากบนลงล่าง
local function drawWords(view: RowView, row: Row, width: number): { Block }
	local blocks: { Block } = {}
	local function add(object: GuiObject, blockWidth: number, height: number)
		table.insert(blocks, { Object = object, Width = blockWidth, Height = height })
	end
	local count, stars = row.Stars, view.Stars
	if count and not stars then
		local frame, set = Ui.stars(view.Frame, STAR_SIZE)
		stars = { Frame = frame, Set = set }
		view.Stars = stars
	end
	if stars then
		stars.Frame.Visible = count ~= nil
	end
	if stars and count then
		stars.Set(count)
		add(stars.Frame, stars.Frame.Size.X.Offset, STAR_SIZE)
	end

	local function write(label: TextLabel, text: string?)
		label.Visible = text ~= nil
		label.TextXAlignment = if count then Enum.TextXAlignment.Center else Enum.TextXAlignment.Left
		if text then
			local height = Ui.measure(text, label.TextSize, label.Font, width * WRAP_SPARE).Y
			label.Text = text
			label.Size = UDim2.fromOffset(width, height)
			add(label, width, height)
		end
	end
	view.Title.TextSize = if row.IsTitle or count then 20 else 18
	view.Title.TextColor3 = if row.IsTitle then COLORS.Row else COLORS.Text
	view.Text.TextColor3 = if row.IsTitle or row.Well then COLORS.Row else COLORS.Soft
	write(view.Title, row.Title)
	write(view.Text, row.Text)

	if not row.IsSmall then
		local line = Ui.drawLine(view.Line, row.Amounts or {}, 16, view.Title.TextColor3, width)
		if row.Amounts then
			add(view.Line.Frame, line.X, line.Y)
		end
	end

	local bar, meter = row.Bar, view.Meter
	if bar and not meter then
		meter = Ui.meter(view.Frame, {})
		view.Meter = meter
	end
	if meter then
		meter.Frame.Visible = bar ~= nil
	end
	if bar and meter then
		Ui.setMeter(meter, bar.Part, bar.Text, bar.Color)
		meter.Frame.Size = UDim2.fromOffset(width, 24)
		add(meter.Frame, width, 24)
	end
	return blocks
end

local drawRows: (views: { RowView }, parent: Instance, rows: { Row }, width: number, room: number) -> number

local function drawColumns(view: RowView, columns: { Column }, height: number)
	local x = 0
	for index, column in columns do
		view.Columns[index] = view.Columns[index] or { List = createList(view.Frame), Views = {} }
		local columnView = view.Columns[index]
		local content = drawRows(columnView.Views, columnView.List, column.Rows, column.Width, height - 6)
		columnView.List.Visible = true
		columnView.List.Name = `Column{index}`
		placeList(columnView.List, x, 0, column.Width, content - GAP, height)
		x += column.Width + GAP
	end
	for index = #columns + 1, #view.Columns do
		view.Columns[index].List.Visible = false
	end
end

-- ใช้ Instance เดิมซ้ำเสมอ: ถ้าสร้างปุ่มใหม่ทุกวินาที คนที่กำลังกดอยู่พอดีจะกดไม่ติด; คืนความสูง
-- room = ที่ที่เหลือในหน้าต่าง: ความสูงของแถวที่มี Columns
local function drawRow(view: RowView, row: Row, width: number, room: number): number
	view.Row = row
	view.Frame.Visible = true

	local input, box = row.Input, view.Input
	local buttons: { Button } = row.Buttons or {}
	if input then
		buttons = { {
			Text = input.Button,
			OnClick = function()
				submit(view)
			end,
		} }
	end
	local sizes: { Vector2 }, total, tallest = {}, 0, 0
	for index, data in buttons do
		view.Buttons[index] = view.Buttons[index] or Ui.createButton(view.Frame)
		sizes[index] = buttonSize(data)
		total += sizes[index].X + 8
		tallest = math.max(tallest, sizes[index].Y)
	end
	for index = #buttons + 1, #view.Buttons do
		view.Buttons[index].Button.Visible = false
	end

	local hasWords = row.Title ~= nil or row.Text ~= nil or row.Amounts ~= nil
	local isBox = not row.IsTitle and (hasWords or input ~= nil)
	local isWell = row.Well ~= nil
	view.Frame.BackgroundTransparency = if isBox or isWell then 0 else 1
	view.Frame.BackgroundColor3 = row.Color or (if isWell then COLORS.Well else COLORS.Row)
	view.Edge.Enabled = isBox

	local picture, photo = row.Picture, view.Photo
	local pictureSize = if row.IsSmall then SMALL_PICTURE else PICTURE_SIZE
	if picture and not photo then
		photo = Ui.photo(view.Frame, {})
		view.Photo = photo
	end
	if photo then
		photo.Frame.Visible = picture ~= nil
	end
	if picture and photo then
		photo.Frame.Size = UDim2.fromOffset(pictureSize, pictureSize)
		Ui.setPhoto(photo, picture)
	end

	local side = if isBox then (if row.IsSmall then 7 else PAD) else 4
	local left = side + (if picture then pictureSize + 12 else 0)
	local inner = width - left - side
	local aside = Vector2.zero -- ตัวเลขทางขวาของแถวเตี้ย
	if row.IsSmall then
		aside = Ui.drawLine(view.Line, row.Amounts or {}, 16, if row.IsTitle then COLORS.Row else COLORS.Text)
		inner -= aside.X + 12
	end
	if input and not box then
		box = createInput(view)
		view.Input = box
	end
	if box then
		box.Visible = input ~= nil
	end
	if input and box then
		box.PlaceholderText = input.Placeholder
		box.Size = UDim2.fromOffset(inner - total, 40)
	end

	local isStacked = #buttons > 0 and inner - total < MIN_TEXT_WIDTH
	local wordWidth = if isStacked then inner else inner - total - (if total > 0 then 4 else 0)
	local blocks = drawWords(view, row, wordWidth)
	local cards = drawCards(view, row.Cards or {}, width, isWell)
	local columnHeight = row.Height or room
	drawColumns(view, row.Columns or {}, columnHeight)
	if not hasWords and not input and not row.Bar then
		local height = if row.Columns then columnHeight else cards + drawButtons(view, buttons, width)
		view.Frame.Size = UDim2.fromOffset(width, height)
		if row.Well and #(row.Cards or {}) == 0 then
			view.Text.Visible = true
			view.Text.Text = row.Well
			view.Text.TextXAlignment = Enum.TextXAlignment.Center
			view.Text.Position = UDim2.fromOffset(PAD, 0)
			view.Text.Size = UDim2.fromOffset(width - 2 * PAD, height)
		end
		return height
	end

	local words = -5
	for _, block in blocks do
		words += block.Height + 5
	end
	local content =
		math.max(words, if picture then pictureSize else 0, if input then 40 else 0, if isStacked then 0 else tallest)
	local top = if isBox then side else 2
	local y = top + (content - words) / 2
	for _, block in blocks do
		block.Object.Position = UDim2.fromOffset(if row.Stars then (width - block.Width) / 2 else left, y)
		y += block.Height + 5
	end
	if photo then
		photo.Frame.Position = UDim2.fromOffset(side, top + (content - pictureSize) / 2)
	end

	local height = 2 * top + content + (if isStacked then tallest + 8 else 0)
	local middle = if isStacked then height - top - tallest / 2 else top + content / 2
	local x = width - side
	for index = #buttons, 1, -1 do
		local size = sizes[index]
		Ui.drawButton(view.Buttons[index], buttons[index], size)
		x -= size.X
		view.Buttons[index].Button.Position = UDim2.fromOffset(x, middle - size.Y / 2)
		x -= 8
	end
	if row.IsSmall then
		view.Line.Frame.Position = UDim2.fromOffset(x - 6 - aside.X, middle - aside.Y / 2)
	end
	view.Frame.Size = UDim2.fromOffset(width, height)
	return height
end

-- คืนความสูงรวมช่องว่างท้ายแถวสุดท้าย
function drawRows(views: { RowView }, parent: Instance, rows: { Row }, width: number, room: number): number
	local y = 0
	for index, row in rows do
		views[index] = views[index] or createRow(parent, index)
		local height = drawRow(views[index], row, width, room - y)
		views[index].Frame.Position = UDim2.fromOffset(0, y)
		y += height + (if row.IsTitle and row.IsSmall then TITLE_GAP else GAP)
	end
	for index = #rows + 1, #views do
		views[index].Frame.Visible = false
	end
	return y
end

-- ── หน้าต่าง ─────────────────────────────────────────────────────
-- ปุ่มเลือกหน้า บนหัวหน้าต่าง
function Ui.tabs(names: { string }, current: string, onPick: (name: string) -> ()): Row
	local tabs: { Tab } = {}
	for _, name in names do
		table.insert(tabs, {
			Text = name,
			IsOpen = name == current,
			OnClick = function()
				onPick(name)
				Ui.refresh()
			end,
		})
	end
	return { Tabs = tabs }
end

-- ป้ายชื่อที่คร่อมขอบบนของหน้าต่าง: หลังคาม่วงขอบทองของ Nexus กับคริสตัลสองข้าง
local function createPlaque(parent: Instance): (text: string) -> ()
	local plaque: Frame = Ui.new("Frame", parent, {
		Name = "Plaque",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, -18),
		BackgroundColor3 = COLORS.Roof,
		BorderSizePixel = 0,
		ZIndex = 3,
	})
	Ui.round(plaque, 12)
	Ui.outline(plaque, 5)
	Ui.gloss(plaque)
	local trim = Ui.new("Frame", plaque, { Name = "Trim", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1 })
	Ui.round(trim, 12)
	Ui.outline(trim, 2.5).Color = COLORS.Gold
	for side = 0, 1 do
		local crystal = Ui.new("Frame", plaque, {
			Name = "Crystal",
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(side, 0.5),
			Size = UDim2.fromOffset(15, 15),
			Rotation = 45,
			BackgroundColor3 = Color3.fromRGB(64, 224, 255),
			BorderSizePixel = 0,
			ZIndex = 2,
		})
		Ui.round(crystal, 3)
		Ui.outline(crystal, 2.5)
	end
	local label = Ui.label(plaque, { Name = "Title", Size = UDim2.fromScale(1, 1), ZIndex = 3 }, 2.5)
	return function(text: string)
		local size = Ui.fittingSize(text, 26, 210) -- ชื่อคลันยาวได้ 20 ตัว: ต้องไม่ทับเงินทางซ้าย
		label.Text = text
		label.TextSize = size
		plaque.Size = UDim2.fromOffset(math.max(170, Ui.measure(text, size).X + 64), 44)
	end
end

type TabView = { Button: TextButton, Data: Tab }
local function drawTabs(views: { TabView }, parent: Instance, tabs: { Tab }, windowWidth: number)
	local width = math.min(windowWidth / 5, (windowWidth - 40 + 6) / math.max(1, #tabs) - 6)
	local x = (windowWidth - #tabs * (width + 6) + 6) / 2
	for index, tab in tabs do
		local view = views[index]
		if not view then
			local button = Ui.new("TextButton", parent, {
				AutoButtonColor = false,
				BorderSizePixel = 0,
				Font = FONT,
				TextColor3 = COLORS.White,
			})
			Ui.round(button, 10)
			Ui.outline(button, 1.5, true)
			Ui.new("UIPadding", button, { PaddingBottom = UDim.new(0, 10) }) -- ส่วนที่อยู่ใต้เนื้อหน้าต่าง
			local created: TabView = { Button = button, Data = tab }
			button.Activated:Connect(function()
				created.Data.OnClick()
			end)
			view = created
			views[index] = created
		end
		view.Data = tab
		-- แท็บที่เปิดอยู่สีเดียวกับเนื้อหน้าต่างและต่อเนื่องกัน
		local button, top = view.Button, if tab.IsOpen then 0 else 4
		button.Visible = true
		button.Name = tab.Name or tab.Text
		button.Text = tab.Text
		button.TextSize = Ui.fittingSize(tab.Text, 17, width - 12)
		button.BackgroundColor3 = if tab.IsOpen then COLORS.Body else COLORS.Well
		button.Position = UDim2.fromOffset(x, HEADER + top)
		button.Size = UDim2.fromOffset(width, TAB_HEIGHT + 10 - top)
		Ui.setBadge(button, tab.Badge or 0)
		x += width + 6
	end
	for index = #tabs + 1, #views do
		views[index].Button.Visible = false
	end
end

-- getTitle = ชื่อบนป้าย ถ้าเปลี่ยนไปเรื่อยๆ ได้
function Ui.window(name: string, getRows: () -> { Row }, getTitle: (() -> string)?, width: number?): Window
	local windowSize = Vector2.new(width or WINDOW_SIZE.X, WINDOW_SIZE.Y)
	local rowWidth = Ui.rowWidth(windowSize.X)
	local canvas = Ui.screen(name, 20, true, windowSize + WINDOW_MARGIN)
	Ui.setShown(canvas, false)
	local dim = Ui.new("TextButton", canvas, {
		Name = "Dim",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(2, 2), -- เลยรอยบากของจอออกไปด้วย
		AutoButtonColor = false,
		BackgroundColor3 = COLORS.Ink,
		BackgroundTransparency = 0.45,
		Text = "",
	})
	local frame: Frame = Ui.new("Frame", canvas, {
		Name = "Window",
		Active = true, -- กันคลิกทะลุไปปิดหน้าต่าง
		AnchorPoint = Vector2.new(0.5, 0.5),
		BackgroundColor3 = COLORS.Frame,
		BorderSizePixel = 0,
	})
	Ui.round(frame, 20)
	Ui.outline(frame, 3)
	-- เงินที่มี: ทุกหน้าต่างบังแถบเงินบนจอ
	local money, gems = Ui.line(frame, 1.5), Ui.line(frame, 1.5)
	gems.Frame.AnchorPoint = Vector2.new(1, 0)
	gems.Frame.Position = UDim2.new(1, -46, 0, 9)
	local setTitle = createPlaque(frame)
	local body: Frame = Ui.new("Frame", frame, {
		Name = "Body",
		BackgroundColor3 = COLORS.Body,
		BorderSizePixel = 0,
		ZIndex = 2,
	})
	Ui.round(body, 14)
	Ui.new("UIGradient", body, { Color = WOOD, Rotation = 90 })
	local fixed = Ui.new("Frame", body, {
		Name = "Fixed",
		Position = UDim2.fromOffset(PAD, PAD),
		BackgroundTransparency = 1,
	})
	local list = createList(body)
	local close, closeFace = Ui.button(frame, COLORS.Red, 12, {
		Name = "Close",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, 10, 0, -14),
		Size = UDim2.fromOffset(46, 46),
		ZIndex = 4,
	})
	Ui.label(closeFace, { Size = UDim2.fromScale(1, 1), Text = "X", TextSize = 24 }, 2)

	local views: { RowView }, fixedViews: { RowView }, tabViews: { TabView } = {}, {}, {}
	local openTab = ""
	local window = {} :: Window
	function window.Refresh()
		local tabs: { Tab }, kept: { Row }, scrolled: { Row } = {}, {}, {}
		for _, row in getRows() do
			if row.Tabs then
				tabs = row.Tabs
			else
				table.insert(if row.IsFixed then kept else scrolled, row)
			end
		end
		setTitle(if getTitle then getTitle() else name)
		drawTabs(tabViews, frame, tabs, windowSize.X)
		for _, tab in tabs do
			if tab.IsOpen and tab.Text ~= openTab then
				openTab = tab.Text
				list.CanvasPosition = Vector2.zero -- หน้าใหม่เริ่มจากบนสุด
			end
		end
		local function amount(resource: string): Amount
			return { Icon = resource, Text = Ui.number(Ui.money[resource]) }
		end
		Ui.drawLine(money, { amount("Crystals"), amount("Aethers") }, 15, COLORS.White)
		Ui.drawLine(gems, { amount("Gems") }, 15, COLORS.White)

		local header = HEADER + (if #tabs > 0 then TAB_HEIGHT else 0)
		local top = PAD + drawRows(fixedViews, fixed, kept, rowWidth, 0)
		local room = windowSize.Y - header - FRAME - top
		local content = drawRows(views, list, scrolled, rowWidth, room - GAP - 3) -- Columns เต็มพอดี ไม่ต้องเลื่อน
		local height = placeList(list, PAD, top, rowWidth, content, room)
		fixed.Size = UDim2.fromOffset(rowWidth, top)
		body.Position = UDim2.fromOffset(FRAME, header)
		body.Size = UDim2.new(1, -2 * FRAME, 1, -header - FRAME)
		local total = header + top + height + FRAME
		frame.Size = UDim2.fromOffset(windowSize.X, total)
		-- มีแท็บ = ขอบบนอยู่ที่เดิม เปลี่ยนหน้าแล้วแท็บไม่หนีนิ้ว
		local lower = 9 + (if #tabs > 0 then (total - windowSize.Y) / 2 else 0)
		frame.Position = UDim2.new(0.5, 0, 0.5, lower)

		-- ปุ่มของ Roblox อยู่มุมซ้ายบนของจอ: หน้าต่างสูงถึงตรงนั้น เงินก็หลบไปทางขวาของมัน
		local scale = screenScale(windowSize + WINDOW_MARGIN)
		local screen = GuiService:GetInsetArea(Enum.ScreenInsets.DeviceSafeInsets)
		local free = GuiService:GetInsetArea(Enum.ScreenInsets.TopbarSafeInsets)
		local middle = (screen.Min + screen.Max) / 2
		local isUnder = middle.Y + (lower - total / 2 + 9) * scale < free.Max.Y
		local hidden = if isUnder then (free.Min.X - middle.X) / scale + windowSize.X / 2 + 6 else 0
		money.Frame.Position = UDim2.fromOffset(math.max(16, hidden), 9)
	end
	function window.IsOpen(): boolean
		return openWindow == window
	end
	function window.Close()
		Ui.setShown(canvas, false)
		if openWindow == window then
			openWindow = nil
			Ui.refresh() -- บทเรียนชี้ปุ่มถัดไปทันที
		end
	end
	function window.Open()
		if openWindow and openWindow ~= window then
			openWindow.Close()
		end
		if openWindow ~= window then
			Sounds.play("Open")
		end
		openWindow = window
		Ui.setShown(canvas, true)
		Ui.refresh()
		Ui.pop(frame, 0.92)
	end
	function window.Toggle()
		if window.IsOpen() then
			window.Close()
		else
			window.Open()
		end
	end
	close.Activated:Connect(window.Close)
	dim.Activated:Connect(window.Close)
	return window
end

function Ui.closeWindow()
	if openWindow then
		openWindow.Close()
	end
end

-- สิ่งที่วาดใหม่ทุกวินาทีและทุกครั้งที่ข้อมูลเปลี่ยน นอกจากหน้าต่างที่เปิดอยู่
local redraws: { () -> () } = {}
function Ui.onRefresh(redraw: () -> ())
	table.insert(redraws, redraw)
end

-- แถวเดียวที่ลอยอยู่บนจอ; getRow คืน nil = ซ่อน; ที่อยู่ (Position) ตั้งที่ frame ที่คืนมา ไม่ตั้ง = ล่างกลาง
function Ui.panel(name: string, width: number, getRow: () -> Row?): Frame
	local canvas = Ui.screen(name, 6)
	local view = createRow(canvas, 1)
	view.Edge.Color, view.Edge.Thickness = COLORS.Ink, 2.5
	view.Frame.AnchorPoint = Vector2.new(0.5, 1)
	view.Frame.Position = UDim2.new(0.5, 0, 1, -16)
	view.Frame.Active = true
	Ui.setShown(canvas, false)
	Ui.onRefresh(function()
		local row = getRow()
		Ui.setShown(canvas, row ~= nil)
		if row then
			drawRow(view, row, width, 0)
		end
	end)
	return view.Frame
end

-- ปุ่มสี่เหลี่ยมใหญ่: ราคาอยู่มุมขวาบน รูปกับเวลาที่ต้องรออยู่กลาง คำอยู่ล่าง
local TILE, TILE_GAP, TILE_ICON = Vector2.new(92, 88), 8, 42
type TileView = { View: ButtonView, Wait: TextLabel, Icon: TextLabel }
local function createTile(parent: Instance): TileView
	local view = Ui.createButton(parent, { Size = UDim2.fromOffset(TILE.X, TILE.Y) })
	local face = view.Button:FindFirstChild("Face") :: Frame
	view.Label.AnchorPoint = Vector2.new(0, 1)
	view.Label.Position = UDim2.new(0, 0, 1, -5)
	view.Label.Size = UDim2.new(1, 0, 0, 16)
	view.Line.Frame.AnchorPoint = Vector2.new(1, 0)
	view.Line.Frame.Position = UDim2.new(1, -6, 0, 5)
	return {
		View = view,
		Wait = Ui.label(face, { Name = "Wait", TextSize = 14, TextXAlignment = Enum.TextXAlignment.Left }, 1.5),
		Icon = Ui.icon(face, "", TILE_ICON),
	}
end

local function drawTile(tile: TileView, data: Button)
	local view, amounts = tile.View, data.Amounts or {}
	local text, wait = data.Text or "", if amounts[2] then amounts[2].Text else ""
	view.Data = data
	view.Button.Visible = true
	view.Button.Name = text
	Ui.paint(view.Button, if data.WhyNot then COLORS.Off else data.Color or COLORS.Beige)
	view.Label.Text = text
	view.Label.TextSize = Ui.fittingSize(text, 16, TILE.X - 10)
	Ui.drawLine(view.Line, { amounts[1] }, 14, COLORS.White)

	local waitWidth = if amounts[2] then Ui.measure(wait, 14).X + 3 else 0
	local left = (TILE.X - TILE_ICON - waitWidth) / 2
	Ui.setIcon(tile.Icon, data.Icon or "")
	tile.Icon.Position = UDim2.fromOffset(left, 21)
	tile.Wait.Text = wait
	tile.Wait.Position = UDim2.fromOffset(left + TILE_ICON + 1, 21)
	tile.Wait.Size = UDim2.fromOffset(waitWidth, TILE_ICON)
end

-- แถบของสิ่งที่เลือกอยู่ ล่างกลางของจอ: ชื่อกับปุ่มสี่เหลี่ยมใหญ่ ส่วนอื่นของแถวเป็นการ์ดเหนือชื่อ
-- (ไม่มีปุ่ม = การ์ดอยู่ใต้ชื่อ); getRow คืน nil = ซ่อน
function Ui.actionBar(name: string, width: number, getRow: () -> Row?)
	local canvas = Ui.screen(name, 6)
	local frame = Ui.new("Frame", canvas, {
		Name = "Row1",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -14),
		BackgroundTransparency = 1,
		Active = true, -- แตะระหว่างปุ่มไม่ทะลุไปโดนหมู่บ้าน
	})
	local title = Ui.label(frame, { Name = "Title", Size = UDim2.new(1, 0, 0, 24), TextSize = 24 }, 2.5)
	local card = createRow(frame, 1)
	card.Edge.Color, card.Edge.Thickness = COLORS.Ink, 2.5
	card.Frame.AnchorPoint = Vector2.new(0.5, 0)
	card.Frame.Active = true
	local tiles: { TileView } = {}
	Ui.setShown(canvas, false)
	Ui.onRefresh(function()
		local row = getRow()
		Ui.setShown(canvas, row ~= nil)
		if not row then
			return
		end
		local buttons: { Button } = row.Buttons or {}
		local info = table.clone(row)
		info.Title, info.Buttons = nil, nil
		local cardHeight = 0
		card.Frame.Visible = info.Text ~= nil or info.Amounts ~= nil or info.Bar ~= nil
		if card.Frame.Visible then
			cardHeight = drawRow(card, info, if info.Text then width else width * 0.6, 0) + 8
		end
		local isCardFirst = #buttons > 0
		title.Text = row.Title or ""
		title.Position = UDim2.fromOffset(0, if isCardFirst then cardHeight else 0)
		card.Frame.Position = UDim2.new(0.5, 0, 0, if isCardFirst then 0 else 30)

		local y = cardHeight + 30
		local left = (width + TILE_GAP - #buttons * (TILE.X + TILE_GAP)) / 2
		for index, data in buttons do
			tiles[index] = tiles[index] or createTile(frame)
			drawTile(tiles[index], data)
			tiles[index].View.Button.Position = UDim2.fromOffset(left + (index - 1) * (TILE.X + TILE_GAP), y)
		end
		for index = #buttons + 1, #tiles do
			tiles[index].View.Button.Visible = false
		end
		frame.Size = UDim2.fromOffset(width, if isCardFirst then y + TILE.Y else y - 8)
	end)
end

-- ── ปุ่มบนจอตอนอยู่บ้าน ──────────────────────────────────────────
-- ที่ ขนาด และสีของทุกปุ่มอยู่ที่นี่ที่เดียว; X, Y ติดลบ = นับจากขอบขวาหรือขอบล่าง
type Place = { Icon: string, Color: Color3, X: number, Y: number, Size: Vector2, TextSize: number }
local BIG, SMALL = Vector2.new(108, 100), Vector2.new(74, 66)
local MENU: { [string]: Place } = {
	RaidButton = { Icon = "Raid", Color = COLORS.Gold, X = 14, Y = -14, Size = BIG, TextSize = 24 },
	Army = { Icon = "Army", Color = COLORS.Beige, X = 132, Y = -14, Size = Vector2.new(92, 82), TextSize = 17 },
	["Raid log"] = { Icon = "Raid log", Color = COLORS.Beige, X = 14, Y = -124, Size = SMALL, TextSize = 14 },
	Clan = { Icon = "Clan", Color = COLORS.Beige, X = 98, Y = -124, Size = SMALL, TextSize = 14 },
	BuildingShop = { Icon = "Shop", Color = COLORS.Gold, X = -14, Y = -14, Size = BIG, TextSize = 24 },
	Bag = { Icon = "Items", Color = COLORS.Beige, X = -14, Y = -124, Size = SMALL, TextSize = 14 },
	Daily = { Icon = "Daily", Color = COLORS.Beige, X = -98, Y = -124, Size = SMALL, TextSize = 14 },
}
Ui.menu = Ui.screen("Menu", 5)
Ui.setShown(Ui.menu, false) -- MainDisplayController เปิดเมื่อเซฟมาแล้วและอยู่บ้าน

-- text = ข้อความบนปุ่ม หรือฟังก์ชันที่คืนข้อความกับตัวเลขในจุดแดง
function Ui.menuButton(name: string, text: string | () -> (string, number?), onClick: () -> ())
	local place = MENU[name]
	local corner = Vector2.new(if place.X < 0 then 1 else 0, if place.Y < 0 then 1 else 0)
	local button, face = Ui.button(Ui.menu, place.Color, 16, {
		Name = name,
		AnchorPoint = corner,
		Position = UDim2.new(corner.X, place.X, corner.Y, place.Y),
		Size = UDim2.fromOffset(place.Size.X, place.Size.Y),
	})
	local label = Ui.label(face, {
		Name = "Label",
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 0, 1, -6),
		Size = UDim2.new(1, 0, 0, place.TextSize),
	}, 2)
	Ui.icon(face, place.Icon, place.Size.Y - place.TextSize - 20, {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 5),
	})
	Ui.onRefresh(function()
		local shown, count
		if type(text) == "function" then
			shown, count = text()
		else
			shown = text
		end
		label.Text = shown
		label.TextSize = Ui.fittingSize(shown, place.TextSize, place.Size.X - 10)
		Ui.setBadge(button, count or 0)
	end)
	button.Activated:Connect(onClick)
end

-- ตัวเลขเล็กๆ ใต้ชื่อผู้เล่น กดดูรายละเอียดได้; order = ที่จากซ้าย
function Ui.statButton(order: number, getButton: () -> Button)
	local view = Ui.createButton(Ui.menu, { Position = UDim2.fromOffset(14 + (order - 1) * 98, 62) })
	Ui.onRefresh(function()
		Ui.drawButton(view, getButton(), Vector2.new(92, 34))
	end)
end

-- ── วาดใหม่เมื่อข้อมูลหรือเวลาเปลี่ยน ────────────────────────────
function Ui.refresh()
	-- แยกเธรด: ชิ้นหนึ่ง error ต้องไม่ทำให้ที่เหลือหยุดอัปเดต
	-- หน้าต่างก่อน: บทเรียนชี้การ์ดข้างในได้เมื่อการ์ดมีแล้ว
	if openWindow then
		task.spawn(openWindow.Refresh)
	end
	for _, redraw in redraws do
		task.spawn(redraw)
	end
end

-- วาดใหม่ท้ายเฟรมนี้: หลายอย่างเปลี่ยนพร้อมกันก็วาดครั้งเดียว
local isRefreshQueued = false
function Ui.refreshSoon()
	if not isRefreshQueued then
		isRefreshQueued = true
		task.defer(function()
			isRefreshQueued = false
			Ui.refresh()
		end)
	end
end

EventBus:On(Events.LOCAL_DATA_CHANGED, function(change: { Key: string, Value: any })
	if Ui.money[change.Key] then
		Ui.money[change.Key] = change.Value
	end
	Ui.refreshSoon()
end)

task.spawn(function()
	while true do
		task.wait(1)
		Ui.refresh()
	end
end)

-- ระหว่าง raid มีแต่หน้าจอ raid
EventBus:On(Events.LOCAL_MODE_CHANGED, function(mode: string)
	if mode ~= "OwnHome" then
		Ui.closeWindow()
	end
	Ui.refreshSoon()
end)

return Ui
