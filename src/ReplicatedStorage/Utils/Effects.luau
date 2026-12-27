--!strict
-- ภาพที่มีไว้ดูอย่างเดียว สร้างด้วยโค้ด แล้วหายไปเอง (ฝั่ง client เท่านั้น)
local Debris = game:GetService("Debris")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local BuildingConfig = require(ReplicatedStorage.Shared.BuildingConfig)
local CombatEffects = require(ReplicatedStorage.Utils.CombatEffects)
local Sounds = require(ReplicatedStorage.Utils.Sounds)
local Ui = require(ReplicatedStorage.Utils.Ui)

local CONFIG = {
	CELL_SIZE = 4, --stud

	SHOT_SPEED = 90, --stud ต่อวินาที
	SHOT_TIME = 0.3, -- วินาที ช้าสุด: เลือดลดไปแล้วตอนยิง กระสุนจึงต้องไปถึงแทบจะทันที
	ARROWS = 4, -- ลูกธนูมีกี่หน้าตา
	REACH = 3, --stud จากอกคนตีถึงจุดที่หมัดลง
	THROW = 12, --stud ที่กับดักสปริงดีดขึ้นไป
	BLAST_TIME = 0.25, -- วินาที
	BLAST_COLOR = Color3.fromRGB(255, 160, 60),

	CHUNKS = 7,
	CHUNK_TIME = 1,

	RANGE = "Range",
	RANGE_LINE = 0.7, --stud
	RANGE_COLOR = Color3.new(1, 1, 1),
	TOO_CLOSE_COLOR = Color3.fromRGB(255, 80, 80), -- ข้างในวงนี้ยิงไม่ถึง (Mortar)

	HEALTH_BAR = Vector2.new(5, 0.6), --stud
	ATTACHMENT = "Attachment", -- จุดแขวนป้ายบนหัวโมเดล
}

local Effects = {}

export type Attack = {
	Look: BuildingConfig.Look?, -- nil = ชกหรือฟาดธรรมดา
	Level: number,
	From: CFrame, -- ปากกระบอก หรืออกของคนตี หันไปหาเป้า
	To: Vector3,
	Blast: number, -- โดนรอบเป้ากี่ช่อง; 0 = โดนตัวเดียว
	InAir: boolean?, -- เป้าบินอยู่
}

-- seconds = nil: อยู่จนกว่าผู้เรียกจะทำลายเอง
-- goals = ค่าที่ค่อยๆ เปลี่ยนไปจนหมดเวลา เช่น { Transparency = 1 }
function Effects.part(
	parent: Instance?,
	properties: { [string]: any },
	seconds: number?,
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
	if seconds then
		if goals then
			TweenService:Create(part, TweenInfo.new(seconds, Enum.EasingStyle.Linear), goals):Play()
		end
		Debris:AddItem(part, seconds)
	end
	return part
end

-- รัศมีของวงบนพื้น (stud) ที่คลุมทุกช่องซึ่งห่างจากช่องกลางไม่เกิน cells
function Effects.radius(cells: number): number
	return (cells + 0.5) * CONFIG.CELL_SIZE
end

-- ภาพและเสียงของการโจมตีหนึ่งครั้ง
function Effects.attack(parent: Instance?, attack: Attack)
	local look, from, to = attack.Look, attack.From.Position, attack.To
	local radius = if attack.Blast > 0 then Effects.radius(attack.Blast) else nil
	local time = math.min((to - from).Magnitude / CONFIG.SHOT_SPEED, CONFIG.SHOT_TIME)

	if look == "Cannon" or look == "Mortar" or look == "Magic" then
		Sounds.play(look)
		CombatEffects.shootBall(look, from, to, { -- ระเบิดเองเมื่อถึงเป้า
			time = time,
			radius = radius,
			inAir = attack.InAir or not radius,
			onHit = if radius
				then function()
					Sounds.play("Blast")
				end
				else nil,
		})
		return
	end

	if look == "Gust" then
		local way = to - from
		local up = if way.X == 0 and way.Z == 0 then Vector3.xAxis else Vector3.yAxis -- เป่าขึ้นตรงๆ
		CombatEffects.gust(CFrame.lookAt(from, to, up), {
			length = way.Magnitude + (radius or CONFIG.THROW),
			width = (radius or CONFIG.CELL_SIZE) * 2,
		})
		Sounds.play(look)
		return
	elseif look == "Arrow" then
		CombatEffects.shootArrow(math.min(attack.Level, CONFIG.ARROWS), from, to, { time = time })
	elseif look == "Zap" then
		CombatEffects.zap(from, to)
	elseif look == "Beam" then
		CombatEffects.beam(from, to, { time = CONFIG.SHOT_TIME, heatTime = CONFIG.SHOT_TIME })
	elseif look == "Slash" then
		CombatEffects.slash(attack.From, { tilt = math.random(-45, 45) })
	elseif not look then
		CombatEffects.hit(attack.From * Vector3.new(0, 0, -CONFIG.REACH))
	end

	local isMelee = look == "Slash" or not look
	Sounds.play(if look and look ~= "Slash" and look ~= "Bomb" then look elseif radius then "Blast" else "Hit")
	if not radius then
		return
	end
	if isMelee then
		Effects.ring(parent, to, attack.Blast, CONFIG.BLAST_COLOR, CONFIG.BLAST_TIME)
	else
		CombatEffects.explode(to, { radius = radius, inAir = attack.InAir })
	end
end

-- วงบนพื้น รัศมีนับเป็นช่องจากช่องกลาง; จางลงเรื่อยๆ จึงบอกเวลาที่เหลือไปในตัว
function Effects.ring(parent: Instance?, center: Vector3, radius: number, color: Color3, seconds: number)
	local size = Effects.radius(radius) * 2
	Effects.part(parent, {
		Shape = Enum.PartType.Cylinder,
		Material = Enum.Material.Neon,
		Color = color,
		Transparency = 0.5,
		Size = Vector3.new(0.4, size, size),
		CFrame = CFrame.new(center + Vector3.new(0, 0.3, 0)) * CFrame.Angles(0, 0, math.pi / 2),
	}, seconds, { Transparency = 1 })
end

-- วงบอกระยะยิงรอบตึก ติดไปกับโมเดล (ลากไปไหนก็ตาม); nil = ตึกนี้ไม่ยิง หรือมีวงอยู่แล้ว
-- ponytail: ระยะจริงวัดจากขอบตึก จึงเป็นสี่เหลี่ยมมุมมนที่เลยวงกลมนี้ไปไม่ถึงช่องตรงทิศเฉียง
function Effects.range(model: Model, buildingEnum: number, level: number): Folder?
	local data = BuildingConfig:GetBuildingDataByEnum(buildingEnum, math.max(level, 1))
	local size = BuildingConfig:GetBuildingDimensionByEnum(buildingEnum)
	if not data or not data.FireRange or not size or model:FindFirstChild(CONFIG.RANGE) then
		return nil
	end
	local folder: Folder = Ui.new("Folder", model, { Name = CONFIG.RANGE })
	local function disc(cells: number, lineWidth: number?, color: Color3, transparency: number)
		local radius = (size.Length / 2 + cells) * CONFIG.CELL_SIZE
		Ui.new("CylinderHandleAdornment", folder, {
			Adornee = model.PrimaryPart,
			-- ต่ำกว่าลายพื้นใต้ตึกนิดหนึ่ง วงจึงอยู่บนหญ้าแต่ไม่ทับตึกอื่น
			CFrame = CFrame.new(0, -0.15, 0) * CFrame.Angles(math.pi / 2, 0, 0),
			Height = 0.1,
			Radius = radius,
			InnerRadius = if lineWidth then radius - lineWidth else 0,
			Color3 = color,
			Transparency = transparency,
		})
	end
	disc(data.FireRange, nil, CONFIG.RANGE_COLOR, 0.88)
	disc(data.FireRange, CONFIG.RANGE_LINE, CONFIG.RANGE_COLOR, 0.1)
	if data.MinRange then
		disc(data.MinRange - 1, CONFIG.RANGE_LINE, CONFIG.TOO_CLOSE_COLOR, 0.1)
	end
	return folder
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
	local fill = Ui.new("Frame", back, { Name = "Fill", BorderSizePixel = 0 })
	for _, part in { back, fill } do
		Ui.new("UICorner", part, { CornerRadius = UDim.new(0.5, 0) })
	end
	return bar
end

function Effects.setHealth(bar: BillboardGui, ratio: number)
	local fill = bar:FindFirstChild("Fill", true) :: Frame
	fill.Size = UDim2.fromScale(ratio, 1)
	fill.BackgroundColor3 = Color3.fromHSV(ratio / 3, 0.9, 0.9) -- เขียว → เหลือง → แดง
end

return Effects
