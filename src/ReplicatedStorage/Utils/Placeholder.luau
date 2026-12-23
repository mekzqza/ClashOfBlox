--!strict
-- ของแทนโมเดลที่ยังไม่ได้ทำใน Studio: ทุกอย่างในเกมจึงเล่นได้ก่อนมีภาพจริง
-- ใส่โมเดลชื่อเดียวกันใน Assets เมื่อไหร่ ของแทนก็ไม่ถูกใช้อีก
local GROW_PER_LEVEL = 0.05 -- level ที่ยังไม่มีโมเดลของตัวเอง ใช้ของ level ก่อนหน้าขยายขึ้นทีละเท่านี้
local COLORS = {
	Color3.fromRGB(196, 116, 84),
	Color3.fromRGB(108, 140, 196),
	Color3.fromRGB(148, 116, 184),
	Color3.fromRGB(200, 164, 88),
	Color3.fromRGB(96, 160, 136),
	Color3.fromRGB(184, 104, 136),
}

local Placeholder = {}

-- กล่องติดชื่อ มี Attachment ด้านบนไว้แขวนป้ายเหมือนโมเดลจริง
function Placeholder.create(name: string, size: Vector3): Model
	local model = Instance.new("Model")
	model.Name = name

	local part = Instance.new("Part")
	part.Name = "Body"
	part.Size = size
	part.Color = COLORS[#name % #COLORS + 1]
	part.Material = Enum.Material.SmoothPlastic
	part.Anchored = true
	part.CanCollide = false
	part.Parent = model
	model.PrimaryPart = part

	local top = Instance.new("Attachment")
	top.Position = Vector3.new(0, size.Y / 2, 0)
	top.Parent = part

	local sign = Instance.new("BillboardGui")
	sign.Name = "Sign"
	sign.Size = UDim2.fromOffset(120, 20)
	sign.StudsOffsetWorldSpace = Vector3.new(0, size.Y / 2 + 1, 0)
	sign.MaxDistance = 150
	sign.Adornee = part
	sign.Parent = part
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.GothamBold
	label.TextSize = 13
	label.TextColor3 = Color3.new(1, 1, 1)
	label.TextStrokeTransparency = 0.4
	label.Text = name
	label.Parent = sign
	return model
end

-- โฟลเดอร์ของแต่ละชนิดมีโมเดลชื่อ "1", "2", ... ตาม level; ไม่มีสักอัน = กล่องติดชื่อขนาด size
function Placeholder.forLevel(folder: Instance?, name: string, level: number, size: Vector3): Model
	for existing = level, 1, -1 do
		local template: any = folder and folder:FindFirstChild(tostring(existing), true)
		if template and template:IsA("Model") then
			local model: Model = template:Clone()
			model:ScaleTo(model:GetScale() * (1 + (level - existing) * GROW_PER_LEVEL))
			return model
		end
	end
	return Placeholder.create(name, size)
end

return Placeholder
