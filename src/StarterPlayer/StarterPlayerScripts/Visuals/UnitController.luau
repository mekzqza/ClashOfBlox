--!strict
--[[
    ตัวทหารที่เห็นบนจอ: หยิบจาก pool คืน pool และขยับท่าทาง
    ท่าของแต่ละสถานะเลือกตามลำดับนี้ อันแรกที่มีชนะ:
        1. id ที่อัปโหลดแล้ว ใน AnimationId ของ UnitConfig
        2. คลิปใน Assets.UnitsAnimations.<ชนิดทหาร> ชื่อ Idle, Moving, Attacking, Dead
        3. คลิปชื่อเดียวกันใน Assets.UnitsAnimations.Default
        4. กระโดดกับพุ่งจากโค้ด (Motion)
    แม่ทัพใช้ร่างและท่าของอวตาร ดู Avatar.luau
]]
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")
local GameEnum = require(ReplicatedStorage.Shared.GameEnum)
local Simulation = require(ReplicatedStorage.Shared.Simulation)
local UnitConfig = require(ReplicatedStorage.Shared.UnitConfig)
local Avatar = require(ReplicatedStorage.Utils.Avatar)
local Placeholder = require(ReplicatedStorage.Utils.Placeholder)
local Poses = require(ReplicatedStorage.Utils.Poses)
local Ui = require(ReplicatedStorage.Utils.Ui)

local PLACEHOLDER_SIZE = Vector3.new(2, 4, 2)
local HERO_SCALE = 1.5
local ABOVE_HEALTH = Vector3.new(0, 2.5, 0) --stud เหนือจุดแขวนป้าย: ไม่ทับหลอดเลือดของ Effects

local STATE = Simulation.UNIT_STATE
local CLIP_NAMES = {
	[STATE.IDLE] = "Idle",
	[STATE.MOVING] = "Moving",
	[STATE.ATTACKING] = "Attacking",
	[STATE.DIED] = "Dead",
}
local BLEND_SPEED = 25 -- ยิ่งมากยิ่งเปลี่ยนท่าไว (หน่วยเป็น 1/วินาที)
local OUT_OF_STEP = 2 -- วินาที; เริ่มท่าวนไม่พร้อมกัน ทั้งกองทัพจะได้ไม่ขยับเป็นจังหวะเดียว

local HOP_HEIGHT = 1 --stud
local LUNGE_DISTANCE = 1.5 --stud
local LUNGE_TIME = 0.25 -- วินาที

type Joint = { Motor: Motor6D, Name: string, Pose: CFrame }
type Body = {
	Tracks: { [number]: AnimationTrack? }, -- key = STATE
	Slash: AnimationTrack?, -- เล่นใหม่ทุกครั้งที่หมัดลง (อวตาร)
	Clips: { [number]: Poses.Clip },
	Joints: { Joint },
	IsFlying: boolean,
	Scale: number,
	State: number?,
	Since: number, -- os.clock ที่เข้าสถานะนี้
	StruckAt: number, -- os.clock ที่ตีครั้งล่าสุด
}

local UnitController = {}
UnitController.__index = UnitController
function UnitController.new()
	local self = setmetatable({}, UnitController)
	self._unitAvaliable = {} :: { [string]: { [number]: { Model } } }

	self._pool_Unit_Floder = nil :: Instance?
	self._pool_Position_Floder = Vector3.zero
	self._UnitsTemplate = nil :: Instance?
	self._animations = nil :: Instance?

	self._clips = {} :: { [Instance]: Poses.Clip } -- อ่านคลิปละครั้งพอ
	self._bodies = {} :: { [Model]: Body }
	self._awake = {} :: { [Model]: Body } -- เฉพาะตัวที่อยู่นอก pool
	return self
end

-- ดาว level กับชื่อเหนือหัวฮีโร่; โมเดลหนึ่งตัวมี level เดียวตลอด (pool แยกตาม level) จึงวาดครั้งเดียวพอ
local function addNameplate(model: Model, unitType: string, unitLevel: number)
	local name = GameEnum.Display(unitType)
	local width = Ui.measure(name, 16).X
	local point = model:FindFirstChild("Attachment", true) or model.PrimaryPart
	local canvas = Ui.billboard(model, "Nameplate", point, Vector2.new(width + 36, 30), true);
	(canvas.Parent :: BillboardGui).StudsOffsetWorldSpace = ABOVE_HEALTH
	Ui.levelStar(canvas, 30, {})(unitLevel)
	Ui.label(canvas, {
		Position = UDim2.fromOffset(28, 0),
		Size = UDim2.new(0, width + 6, 1, 0),
		Text = name,
	}, 2)
end

-- ป้ายวาดทับทุกอย่าง ตัวที่รออยู่ใน pool จึงต้องซ่อน ไม่งั้นเห็นทะลุแมพ
local function showNameplate(model: Model, isShown: boolean)
	local nameplate = model:FindFirstChild("Nameplate") :: BillboardGui?
	if nameplate then
		nameplate.Enabled = isShown
	end
end

-- ── ท่าทาง ───────────────────────────────────────────────────────
local function loadTracks(model: Model, unitType: string): { [number]: AnimationTrack }
	local tracks: { [number]: AnimationTrack } = {}
	local animator = model:FindFirstChildWhichIsA("Animator", true)
	for state, id in UnitConfig:GetAnimationId(unitType) or {} :: UnitConfig.AnimationId do
		if animator then
			local animation = Instance.new("Animation")
			animation.AnimationId = id
			tracks[state] = animator:LoadAnimation(animation)
		else
			warn(`[UnitController] {unitType} has an animation id but no Animator`)
		end
	end
	return tracks
end

-- ข้อต่อที่ขยับได้ และปล่อยให้ชิ้นส่วนขยับตามได้: ตรึงไว้แค่ HumanoidRootPart (ไม่มีชื่อนี้ = PrimaryPart)
-- ชิ้นที่ไม่ได้ต่อกับใครไม่ถูกแตะ ไม่งั้นมันร่วงหายไปจากแมพ
local function freeJoints(model: Model): { Joint }
	local joints: { Joint } = {}
	local root = model:FindFirstChild("HumanoidRootPart", true) or model.PrimaryPart
	if not root then
		return joints
	end
	for _, joint: any in model:GetDescendants() do
		if not joint:IsA("JointInstance") and not joint:IsA("WeldConstraint") then
			continue
		end
		for _, part in { joint.Part0, joint.Part1 } do
			part.Anchored = part == root
		end
		if joint:IsA("Motor6D") and joint.Part1 then
			table.insert(joints, { Motor = joint, Name = joint.Part1.Name, Pose = CFrame.identity })
		end
	end
	return joints
end

-- nil = ไม่มีคลิปของสถานะนี้ที่ขยับข้อต่อของตัวนี้ได้สักข้อ
function UnitController:_findClip(unitType: string, state: number, joints: { Joint }): Poses.Clip?
	for _, folderName in { unitType, "Default" } do
		local folder = if self._animations then self._animations:FindFirstChild(folderName) else nil
		local sequence = if folder then folder:FindFirstChild(CLIP_NAMES[state]) else nil
		if not sequence or not sequence:IsA("KeyframeSequence") then
			continue
		end
		local clip: Poses.Clip = self._clips[sequence] or Poses.read(sequence)
		self._clips[sequence] = clip
		for _, joint in joints do
			if clip.Tracks[joint.Name] then
				return clip
			end
		end
	end
	return nil
end

-- เปลี่ยนสถานะ สั่งซ้ำได้ทุก tick สถานะเดิมไม่เริ่มท่าใหม่
-- คืนความยาวของท่า (วินาที) ให้ผู้เรียกรอท่าตายจบได้; nil = ไม่มีท่านี้
function UnitController:PlayAnimation(model: Model, state: number): number?
	local body: Body = self._bodies[model]
	local track, clip = body.Tracks[state], body.Clips[state]
	if body.State ~= state then
		local old = if body.State then body.Tracks[body.State] else nil
		if old then
			old:Stop(0.1)
		end
		if track then
			track:Play(0.1)
		end
		body.State = state
		body.Since = os.clock() - (if state == STATE.DIED then 0 else math.random() * OUT_OF_STEP)
	end
	return if track then track.Length elseif clip then clip.Length else nil
end

-- หมัดลงตอนนี้: ท่าตีเริ่มนับจากตรงนี้
function UnitController:Strike(model: Model)
	local body: Body = self._bodies[model]
	body.StruckAt = os.clock()
	if body.Slash then
		body.Slash:Play(0.05)
	end
end

-- ต้องทำทุกเฟรมก่อนฟิสิกส์: Motor6D.Transform มีผลแค่เฟรมเดียวและโดน Animator เขียนทับก่อนหน้านี้
function UnitController:_animate(deltaTime: number)
	local now = os.clock()
	local blend = 1 - math.exp(-BLEND_SPEED * deltaTime)
	for _, body: Body in self._awake do
		local state, at = body.State or STATE.IDLE, now - body.Since
		if state == STATE.ATTACKING then
			at = now - body.StruckAt
			local strike = body.Clips[state]
			if body.IsFlying and strike and at > strike.Length then
				state, at = STATE.IDLE, at - strike.Length -- ระหว่างหมัดยังต้องกระพือปีก ไม่งั้นค้างกลางอากาศ
			end
		end
		if body.Tracks[state] then
			continue
		end
		local clip = body.Clips[state]
		-- ท่าตายของตัวบินตกถึงพื้นพอดี ไม่ว่าตัวจะใหญ่ขึ้นแค่ไหน
		local scale = if body.IsFlying and state == STATE.DIED then 1 else body.Scale
		for _, joint in body.Joints do
			local pose = if clip then Poses.sample(clip, joint.Name, at) else CFrame.identity
			joint.Pose = joint.Pose:Lerp(pose.Rotation + pose.Position * scale, blend)
			joint.Motor.Transform = joint.Pose
		end
	end
end

-- ท่าสำรองของสถานะที่ไม่มีทั้ง id และคลิป: กระโดดทีละช่องตอนเดิน พุ่งเข้าใส่ตอนตี
-- step = เดินก้าวนี้ไปแล้วเท่าไหร่ 0-1 (nil = ยืนอยู่)
function UnitController:Motion(model: Model, step: number?): CFrame
	local body: Body = self._bodies[model]
	local state = if step then STATE.MOVING else STATE.ATTACKING
	if body.Tracks[state] or body.Clips[state] then
		return CFrame.identity
	end
	if step then
		return CFrame.new(0, math.sin(step * math.pi) * HOP_HEIGHT, 0)
	end
	local progress = math.min((os.clock() - body.StruckAt) / LUNGE_TIME, 1)
	return CFrame.new(0, 0, -math.sin(progress * math.pi) * LUNGE_DISTANCE)
end

-- ── pool ─────────────────────────────────────────────────────────
function UnitController:_poolOf(unitType: string, unitLevel: number): { Model }
	local byLevel = self._unitAvaliable[unitType] or {}
	self._unitAvaliable[unitType] = byLevel
	byLevel[unitLevel] = byLevel[unitLevel] or {}
	return byLevel[unitLevel]
end

-- userId = เจ้าของกองทัพ (nil = เรา) มีผลกับแม่ทัพเท่านั้น
function UnitController:GetUnit(unitType: string, unitLevel: number, userId: number?): Model
	local unitData = UnitConfig:GetUnitData(unitType)
	local isGuest = unitData and unitData.IsPlayer and userId and userId ~= Players.LocalPlayer.UserId
	local pooled = if isGuest then nil else table.remove(self:_poolOf(unitType, unitLevel))
	local model: Model = pooled or self:CreateUnit(unitType, unitLevel, if isGuest then userId else nil)
	self._awake[model] = self._bodies[model]
	showNameplate(model, true)
	return model
end

function UnitController:RecycleUnit(unitModel: Model)
	if unitModel:GetAttribute("IsGuest") then -- หน้าของคนอื่นใช้ครั้งเดียว
		self._awake[unitModel], self._bodies[unitModel] = nil, nil
		unitModel:Destroy()
		return
	end
	local body: Body = self._bodies[unitModel]
	local track = if body.State then body.Tracks[body.State] else nil
	if track then
		track:Stop()
	end
	body.State = nil
	body.StruckAt = 0
	for _, joint in body.Joints do
		joint.Pose = CFrame.identity
		joint.Motor.Transform = CFrame.identity
	end
	self._awake[unitModel] = nil
	showNameplate(unitModel, false)
	local outline = unitModel:FindFirstChildOfClass("Highlight")
	if outline then
		outline:Destroy()
	end

	unitModel.Parent = self._pool_Unit_Floder
	unitModel:PivotTo(CFrame.new(self._pool_Position_Floder))
	table.insert(
		self:_poolOf(unitModel:GetAttribute("UnitType") :: string, unitModel:GetAttribute("UnitLevel") :: number),
		unitModel
	)
end

-- guest = UserId ของแม่ทัพที่ไม่ใช่เรา
function UnitController:CreateUnit(unitType: string, unitLevel: number, guest: number?): Model
	local unitData = UnitConfig:GetUnitData(unitType)
	local isHero = unitData and unitData.IsHero
	local isPlayer = unitData and unitData.IsPlayer
	local newUnitModel = Placeholder.forLevel(
		if self._UnitsTemplate and not isPlayer then self._UnitsTemplate:FindFirstChild(unitType) else nil,
		unitType,
		unitLevel,
		PLACEHOLDER_SIZE * (if isHero then HERO_SCALE else 1)
	)
	newUnitModel.Parent = self._pool_Unit_Floder
	newUnitModel:PivotTo(CFrame.new(self._pool_Position_Floder))
	newUnitModel:SetAttribute("UnitType", unitType)
	newUnitModel:SetAttribute("UnitLevel", unitLevel)
	newUnitModel:SetAttribute("IsGuest", if guest then true else nil)
	if isHero then
		addNameplate(newUnitModel, unitType, unitLevel)
	end

	for _, part in newUnitModel:GetDescendants() do
		if part:IsA("BasePart") then
			part.CanQuery = false -- แตะทะลุตัวทหารไปโดนตึกข้างหลังได้
		end
	end

	local joints = freeJoints(newUnitModel)
	local clips: { [number]: Poses.Clip } = {}
	for state in CLIP_NAMES do
		clips[state] = self:_findClip(unitType, state, joints)
	end
	self._bodies[newUnitModel] = {
		Tracks = loadTracks(newUnitModel, unitType),
		Clips = clips,
		Joints = joints,
		IsFlying = unitData ~= nil and unitData.IsFlying == true,
		Scale = newUnitModel:GetScale(),
		State = nil,
		Since = 0,
		StruckAt = 0,
	}
	if isPlayer then
		task.spawn(function()
			self:_dress(newUnitModel, guest or Players.LocalPlayer.UserId)
		end)
	end
	return newUnitModel
end

-- อวตารมาถึงเมื่อไหร่ก็ทำท่าที่ควรทำอยู่ตอนนั้นต่อ
function UnitController:_dress(model: Model, userId: number)
	local tracks, isReal = Avatar.dress(model, userId)
	if not isReal then
		model:SetAttribute("IsGuest", true) -- ไม่เก็บใน pool: คราวหน้าลองโหลดหน้าจริงใหม่
	end
	local body: Body? = self._bodies[model]
	if not tracks or not body then
		return
	end
	body.Tracks = {
		[STATE.IDLE] = tracks.Idle,
		[STATE.MOVING] = tracks.Walk,
		[STATE.ATTACKING] = tracks.Idle, -- ระหว่างหมัด; ตัวหมัดคือ Slash
	}
	body.Slash = tracks.Slash
	local state = body.State
	body.State = nil
	if state then
		self:PlayAnimation(model, state)
	end
end

function UnitController:Init()
	local Assets = ReplicatedStorage:WaitForChild("Assets", 30)
	if not Assets then
		warn("[UnitController] Assets folder not found in ReplicatedStorage")
		return
	end

	self._UnitsTemplate = Assets:WaitForChild("Units", 30)
	if not self._UnitsTemplate then
		warn("[UnitController] Units template not found in Assets")
		return
	end
	self._animations = Assets:WaitForChild("UnitsAnimations", 5) -- ไม่มี = ใช้ท่าจากโค้ด

	local poolFolder = Workspace:WaitForChild("Pool", 30)
	if not poolFolder then
		warn("[UnitController] Pool folder not found in Workspace")
		return
	end

	self._pool_Unit_Floder = poolFolder:WaitForChild("Units", 30)
	if not self._pool_Unit_Floder then
		warn("[UnitController] Units pool folder not found in Pool")
		return
	end

	local positionPart = poolFolder:WaitForChild("Position", 30)
	if not positionPart or not positionPart:IsA("BasePart") then
		warn("[UnitController] Positions part not found in Pool")
		return
	end
	self._pool_Position_Floder = positionPart.Position + Vector3.new(0, 10, 0)
end

function UnitController:Start()
	RunService.PreSimulation:Connect(function(deltaTime: number)
		self:_animate(deltaTime)
	end)
end

return UnitController.new()
