--!strict
-- ร่างของแม่ทัพ = อวตาร Roblox ของผู้เล่นคนนั้น (ฝั่ง client เท่านั้น)
-- ห้ามหา Motor6D ในอวตาร: ข้อต่อของ R15 เป็น AnimationConstraint แล้ว ท่าทางจึงเล่นผ่าน Animator เท่านั้น
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local HEIGHT = 9.2 --stud จากพื้นถึงหัว เท่าฮีโร่ตัวอื่น

-- ใบดาบใน Assets.Weapons ชี้ไปทาง X ของมัน และด้ามอยู่หลัง pivot 2.75 stud; ในมือ ใบต้องชี้ไปทาง Y ของจุดจับ
local SWORD_IN_HAND = CFrame.fromMatrix(Vector3.new(0, 2.75, 0), Vector3.yAxis, Vector3.zAxis, Vector3.xAxis)

-- ท่าที่ผู้เล่นเลือกไว้เองอยู่ในสคริปต์ Animate ของอวตาร
local ANIMATIONS: { [string]: { string } } = {
	Idle = { "idle", "Animation1" },
	Walk = { "walk", "WalkAnim" },
	Slash = { "toolslash", "ToolSlashAnim" },
}
export type Tracks = { Idle: AnimationTrack?, Walk: AnimationTrack?, Slash: AnimationTrack? }

local Avatar = {}
local mine: Model? = nil -- ของเราใช้ทุก raid จึงโหลดครั้งเดียวแล้วคัดลอก

local function holdSword(avatar: Model)
	local weapons = ReplicatedStorage.Assets:FindFirstChild("Weapons")
	local template = if weapons then weapons:FindFirstChild("Sword") else nil
	local grip = avatar:FindFirstChild("RightGripAttachment", true)
	if not template or not template:IsA("Model") or not grip or not grip:IsA("Attachment") then
		return
	end
	local hand = grip.Parent :: BasePart
	local sword = template:Clone()
	sword:PivotTo(hand.CFrame * grip.CFrame * SWORD_IN_HAND)
	for _, part in sword:GetDescendants() do
		if part:IsA("BasePart") then
			local weld = Instance.new("Weld")
			weld.Part0, weld.Part1 = hand, part
			weld.C0 = hand.CFrame:ToObjectSpace(part.CFrame)
			weld.Parent = part
		end
	end
	sword.Parent = avatar
end

-- ให้ขยับด้วย PivotTo ได้เหมือนทหารตัวอื่น: pivot อยู่ที่เท้า ตรึงไว้แค่ชิ้นเดียว
local function prepare(avatar: Model)
	local root = avatar:FindFirstChild("HumanoidRootPart") :: BasePart
	local head = avatar:FindFirstChild("Head") :: BasePart
	local humanoid = avatar:FindFirstChildOfClass("Humanoid") :: Humanoid
	humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	humanoid.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
	humanoid.EvaluateStateMachine = false -- ไม่ต้องคิดเรื่องล้มหรือตก

	local legs = humanoid.HipHeight + root.Size.Y / 2
	local scale = HEIGHT / (legs + head.Position.Y - root.Position.Y + head.Size.Y / 2)
	avatar:ScaleTo(scale)
	avatar.PrimaryPart = root
	root.PivotOffset = CFrame.new(0, -legs * scale, 0)
	holdSword(avatar)

	local animate = avatar:FindFirstChild("Animate")
	for name, path in ANIMATIONS do
		local folder = if animate then animate:FindFirstChild(path[1]) else nil
		local animation = if folder then folder:FindFirstChild(path[2]) else nil
		if animation then
			animation.Name = name
			animation.Parent = avatar
		end
	end
	for _, thing in avatar:GetDescendants() do
		if thing:IsA("LuaSourceContainer") then
			thing:Destroy()
		elseif thing:IsA("BasePart") then
			thing.Anchored = thing == root
			thing.CanCollide, thing.CanTouch, thing.CanQuery = false, false, false
		end
	end
end

-- หน้าตาของผู้เล่นคนนี้ (nil = ร่างเปล่าของ Roblox) เป็น R15 เสมอ แม้เขาจะเลือก R6 ไว้:
-- ร่าง R6 ไม่มีท่าฟันดาบ และจุดจับในมือหันไปคนละทาง
local function create(userId: number?): Model?
	local ok, avatar = pcall(function()
		return Players:CreateHumanoidModelFromDescriptionAsync(
			if userId
				then Players:GetHumanoidDescriptionFromUserIdAsync(userId)
				else Instance.new("HumanoidDescription"),
			Enum.HumanoidRigType.R15
		)
	end)
	return if ok then avatar else nil
end

-- yield; nil = โหลดไม่ได้เลย
local function load(userId: number): (Model?, boolean)
	local isMine = userId == Players.LocalPlayer.UserId
	if isMine and mine then
		return mine:Clone(), true
	end
	local avatar = create(userId)
	local isReal = avatar ~= nil or userId <= 0 -- ผู้เล่นทดสอบใน Studio (id ติดลบ) ไม่มีหน้าตาของตัวเอง
	avatar = avatar or create()
	if not avatar then
		return nil, false
	end
	prepare(avatar)
	if isMine and isReal then
		mine = avatar:Clone()
	end
	return avatar, isReal
end

local function showBox(box: BasePart, isShown: boolean)
	box.Transparency = if isShown then 0 else 1
	local sign = box:FindFirstChild("Sign") :: BillboardGui?
	if sign then
		sign.Enabled = isShown
	end
end

-- ใส่อวตารแทนกล่องของ Placeholder ใน model ซึ่งต้องอยู่ใน Workspace แล้ว; yield ถ้ายังไม่เคยโหลด
-- nil = โหลดไม่ได้ (กล่องอยู่ต่อ) หรือ model ถูกทิ้งไประหว่างรอ
function Avatar.dress(model: Model, userId: number): (Tracks?, boolean)
	local box = model.PrimaryPart :: BasePart
	showBox(box, false)
	local avatar, isReal = load(userId)
	if not avatar then
		showBox(box, true)
		return nil, isReal
	elseif not model.Parent then
		avatar:Destroy()
		return nil, isReal
	end

	-- กล่องอยู่ต่อเป็นจุดยึดที่มองไม่เห็น: หลอดเลือดที่แขวนไว้แล้วจึงไม่หลุด แค่ย้ายขึ้นไปอยู่เหนือหัว
	box.Size = Vector3.new(1, 0.1, 1)
	local top = box:FindFirstChildOfClass("Attachment")
	if top then
		top.Position = Vector3.new(0, HEIGHT, 0)
	end
	avatar.Name = "Avatar"
	avatar:PivotTo(model:GetPivot())
	avatar.Parent = model

	local tracks: any = {}
	local animator = avatar:FindFirstChildWhichIsA("Animator", true)
	for name in ANIMATIONS do
		local animation = avatar:FindFirstChild(name)
		if animator and animation and animation:IsA("Animation") then
			local track = animator:LoadAnimation(animation)
			track.Looped = name ~= "Slash"
			track.Priority = if name == "Slash" then Enum.AnimationPriority.Action else Enum.AnimationPriority.Movement
			tracks[name] = track
		end
	end
	return tracks, isReal
end

return Avatar
