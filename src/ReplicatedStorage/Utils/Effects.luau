--!strict
-- ภาพที่มีไว้ดูอย่างเดียว สร้างด้วยโค้ด แล้วหายไปเอง (ฝั่ง client เท่านั้น)
local Debris = game:GetService("Debris")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local Ui = require(ReplicatedStorage.Utils.Ui)

local CONFIG = {
	CELL_SIZE = 4, --stud

	SHOT_TIME = 0.1, -- วินาที
	SHOT_THICKNESS = 0.3, --stud
	SHOT_COLOR = Color3.fromRGB(120, 200, 255),

	CHUNKS = 7,
	CHUNK_TIME = 1,
	PUFF_TIME = 0.4,

	HEALTH_BAR = Vector2.new(5, 0.6), --stud
	ATTACHMENT = "Attachment", -- จุดแขวนป้ายบนหัวโมเดล
}

local Effects = {}

-- goals = ค่าที่ค่อยๆ เปลี่ยนไปจนหมดเวลา เช่น { Transparency = 1 }
function Effects.part(
	parent: Instance?,
	properties: { [string]: any },
	seconds: number,
	goals: { [string]: any }?
): BasePart
	local part: any = Instance.new("Part")
	part.Anchored = true
	part.CanCollide = false
	part.CanTouch = false
	part.CanQuery = false
	part.CastShadow = false
	for key, value in properties do
		part[key] = value
	end
	part.Parent = parent
	if goals then
		TweenService:Create(part, TweenInfo.new(seconds, Enum.EasingStyle.Linear), goals):Play()
	end
	Debris:AddItem(part, seconds)
	return part
end

function Effects.shot(parent: Instance?, from: Vector3, to: Vector3)
	local length = (to - from).Magnitude
	Effects.part(parent, {
		Material = Enum.Material.Neon,
		Color = CONFIG.SHOT_COLOR,
		Size = Vector3.new(CONFIG.SHOT_THICKNESS, CONFIG.SHOT_THICKNESS, length),
		CFrame = CFrame.lookAt(from, to) * CFrame.new(0, 0, -length / 2),
	}, CONFIG.SHOT_TIME)
end

-- วงบนพื้น รัศมีนับเป็นช่องจากช่องกลาง; จางลงเรื่อยๆ จึงบอกเวลาที่เหลือไปในตัว
function Effects.ring(parent: Instance?, center: Vector3, radius: number, color: Color3, seconds: number)
	local size = (radius * 2 + 1) * CONFIG.CELL_SIZE
	Effects.part(parent, {
		Shape = Enum.PartType.Cylinder,
		Material = Enum.Material.Neon,
		Color = color,
		Transparency = 0.5,
		Size = Vector3.new(0.4, size, size),
		CFrame = CFrame.new(center + Vector3.new(0, 0.3, 0)) * CFrame.Angles(0, 0, math.pi / 2),
	}, seconds, { Transparency = 1 })
end

-- ควันฟุ้งตรงที่ทหารหายไป
function Effects.puff(parent: Instance?, position: Vector3)
	Effects.part(parent, {
		Shape = Enum.PartType.Ball,
		Color = Color3.new(1, 1, 1),
		Transparency = 0.3,
		Size = Vector3.one * 2,
		Position = position,
	}, CONFIG.PUFF_TIME, { Size = Vector3.one * 6, Transparency = 1 })
end

-- เศษกระเด็นออกรอบตัว แล้วร่วงทะลุพื้นหายไป (width = ความกว้างของที่พัง หน่วย stud)
function Effects.burst(parent: Instance?, center: Vector3, width: number, color: Color3)
	for index = 1, CONFIG.CHUNKS do
		local angle = index / CONFIG.CHUNKS * 2 * math.pi
		local direction = Vector3.new(math.cos(angle), 0, math.sin(angle))
		local chunk = Effects.part(parent, {
			Anchored = false,
			Color = color,
			Size = Vector3.one * math.random(6, 14) / 10,
			Position = center + direction * width / 4 + Vector3.new(0, 2, 0),
		}, CONFIG.CHUNK_TIME)
		chunk.AssemblyLinearVelocity = direction * math.random(8, 20) + Vector3.new(0, math.random(20, 40), 0)
	end
end

-- หลอดเลือดบนหัวโมเดล; ผู้เรียกตั้งค่าด้วย setHealth และทำลายเองเมื่อเลิกใช้
function Effects.healthBar(parent: Instance?, model: Model): BillboardGui
	local bar = Ui.new("BillboardGui", parent, {
		Name = "Health",
		Size = UDim2.fromScale(CONFIG.HEALTH_BAR.X, CONFIG.HEALTH_BAR.Y),
		StudsOffsetWorldSpace = Vector3.new(0, 2, 0),
		AlwaysOnTop = true,
		Adornee = model:FindFirstChild(CONFIG.ATTACHMENT, true) or model.PrimaryPart,
	})
	local back = Ui.new("Frame", bar, {
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.new(),
		BackgroundTransparency = 0.4,
		BorderSizePixel = 0,
	})
	Ui.new("Frame", back, { Name = "Fill", BorderSizePixel = 0 })
	return bar
end

function Effects.setHealth(bar: BillboardGui, ratio: number)
	local fill = bar:FindFirstChild("Fill", true) :: Frame
	fill.Size = UDim2.fromScale(ratio, 1)
	fill.BackgroundColor3 = Color3.fromHSV(ratio / 3, 0.9, 0.9) -- เขียว → เหลือง → แดง
end

return Effects
