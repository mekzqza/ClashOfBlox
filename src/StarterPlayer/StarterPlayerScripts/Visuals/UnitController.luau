local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")
local UnitConfig = require(ReplicatedStorage.Shared.UnitConfig)
local Placeholder = require(ReplicatedStorage.Utils.Placeholder)

local PLACEHOLDER_SIZE = Vector3.new(2, 4, 2)
local HERO_SCALE = 1.5

-- 1 = IDLE, 2 = MOVING, 3 = ATTACKING, 4 = DYING
local MOVING, ATTACKING = 2, 3
local HOP_HEIGHT = 1 --stud
local LUNGE_DISTANCE = 1.5 --stud
local LUNGE_TIME = 0.25 -- วินาที

local UnitController = {}
UnitController.__index = UnitController
function UnitController.new()
	local self = setmetatable({}, UnitController)
	self._unitAvaliable = {} :: { [string]: { [number]: { Model } } }

	self._pool_Unit_Floder = nil
	self._pool_Position_Floder = nil
	self._UnitsTemplate = nil

	self._tracks = {} :: { [Model]: { [number]: AnimationTrack } }
	self._currentAnimationState = {} :: { [Model]: number }
	return self
end

function UnitController:LoadAnimatioTracks(model: Model)
	if self._tracks[model] then
		return -- โหลดไปแล้ว เรียกซ้ำจาก GetUnit ได้ไม่พัง
	end

	local unitType = model:GetAttribute("UnitType") :: string

	local animationController = model:FindFirstChild("AnimationController", true)
	if not animationController then
		warn("[UnitController] AnimationController not found in model: " .. model.Name)
		return
	end

	local animator = animationController:FindFirstChildOfClass("Animator")
	if not animator then
		warn("[UnitController] Animator not found in AnimationController for model: " .. model.Name)
		return
	end

	local unitAnimationId = UnitConfig:GetAnimationId(unitType)
	if not unitAnimationId then
		warn("[UnitController] Animation ID not found for unit type: " .. unitType)
		return
	end

	local tracks: { [number]: AnimationTrack } = {}
	for state, id in unitAnimationId do
		local animation = Instance.new("Animation")
		animation.AnimationId = id
		tracks[state] = animator:LoadAnimation(animation)
	end
	self._tracks[model] = tracks
end

-- คืน track ที่กำลังเล่นอยู่ ให้ผู้เรียกอ่าน .Length ได้ (เช่นรอท่าตายจบก่อน recycle)
-- คืน nil เมื่อ model ไม่มี track หรือไม่มีท่าของ state นั้น
function UnitController:PlayAnimation(model: Model, state: number): AnimationTrack?
	-- เงียบไว้: ถูกเรียกทุก tick และท่าที่ยังไม่มีเป็นเรื่องปกติจนกว่าจะทำครบ
	local tracks = self._tracks[model]
	local trackToPlay = tracks and tracks[state]
	if not trackToPlay then
		return nil
	end

	-- อยู่ท่านี้อยู่แล้วก็ข้ามไป อย่ารีสตาร์ท แต่ยังคืน track ตัวเดิมให้ผู้เรียก
	local currentState = self._currentAnimationState[model]
	if currentState ~= state then
		local currTrack = if currentState then tracks[currentState] else nil
		if currTrack then
			currTrack:Stop(0.1)
		end

		trackToPlay:Play(0.1)
		self._currentAnimationState[model] = state
	end

	return trackToPlay
end

-- @TODO Unitpolling
function UnitController:GetUnit(unitType: string, unitLevel: number): Model
	if not self._unitAvaliable[unitType] then
		self._unitAvaliable[unitType] = {}
	end

	if not self._unitAvaliable[unitType][unitLevel] then
		self._unitAvaliable[unitType][unitLevel] = {}
	end

	local model = table.remove(self._unitAvaliable[unitType][unitLevel], 1)
	if not model then
		return self:CreateUnit(unitType, unitLevel)
	end
	model:SetAttribute("UnitType", unitType)
	model:SetAttribute("UnitLevel", unitLevel)
	-- unit ที่ใช้ซ้ำจาก pool track ยังอยู่ครบ ไม่ต้องโหลดใหม่
	-- ท่าเริ่มต้นให้ BattleController สั่งเองตอน SpawnUnit (มันรู้ state จาก simulation)
	return model
end

function UnitController:RecycleUnit(unitModel: Model)
	local unitType = unitModel:GetAttribute("UnitType")
	local unitLevel = unitModel:GetAttribute("UnitLevel")

	if not unitType or not unitLevel then
		warn("[UnitController] Unit model missing UnitType or UnitLevel attributes")
		return
	end

	if not self._unitAvaliable[unitType] then
		self._unitAvaliable[unitType] = {}
	end

	if not self._unitAvaliable[unitType][unitLevel] then
		self._unitAvaliable[unitType][unitLevel] = {}
	end

	-- หยุดท่าที่ค้างอยู่ก่อนโยนเข้า pool แล้วล้าง state ทิ้ง
	-- (ต้องล้าง ไม่งั้น PlayAnimation ตอนถูกหยิบไปใช้ใหม่จะเห็นว่า state เดิมแล้ว return ทันที = ยืนแข็ง)
	local currentState = self._currentAnimationState[unitModel]
	local tracks = self._tracks[unitModel]
	if currentState and tracks and tracks[currentState] then
		tracks[currentState]:Stop()
	end
	self._currentAnimationState[unitModel] = nil

	unitModel.Parent = self._pool_Unit_Floder
	unitModel:PivotTo(CFrame.new(self._pool_Position_Floder))
	table.insert(self._unitAvaliable[unitType][unitLevel], unitModel)
end

function UnitController:CreateUnit(unitType: string, unitLevel: number): Model
	local unitData = UnitConfig:GetUnitData(unitType)
	local isHero = unitData and unitData.IsHero
	local newUnitModel = Placeholder.forLevel(
		self._UnitsTemplate:FindFirstChild(unitType),
		unitType,
		unitLevel,
		PLACEHOLDER_SIZE * (if isHero then HERO_SCALE else 1)
	)
	newUnitModel.Parent = self._pool_Unit_Floder
	newUnitModel:PivotTo(CFrame.new(self._pool_Position_Floder))
	newUnitModel:SetAttribute("UnitType", unitType)
	newUnitModel:SetAttribute("UnitLevel", unitLevel)

	self:LoadAnimatioTracks(newUnitModel)

	return newUnitModel
end

-- ท่าจากโค้ด: กระโดดทีละช่องตอนเดิน พุ่งเข้าใส่ตอนตี; ใส่ id ของท่านั้นใน UnitConfig เมื่อไหร่ก็เลิกใช้
-- step = เดินก้าวนี้ไปแล้วเท่าไหร่ 0-1 (nil = ยืนอยู่), sinceAttack = วินาทีตั้งแต่ตีครั้งล่าสุด
function UnitController:Motion(model: Model, step: number?, sinceAttack: number): CFrame
	local tracks = self._tracks[model]
	if tracks and tracks[if step then MOVING else ATTACKING] then
		return CFrame.identity
	end
	if step then
		return CFrame.new(0, math.sin(step * math.pi) * HOP_HEIGHT, 0)
	end
	local progress = math.min(sinceAttack / LUNGE_TIME, 1)
	return CFrame.new(0, 0, -math.sin(progress * math.pi) * LUNGE_DISTANCE)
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
	if not positionPart then
		warn("[UnitController] Positions part not found in Pool")
		return
	end
	self._pool_Position_Floder =
		Vector3.new(positionPart.Position.X, positionPart.Position.Y + 10, positionPart.Position.Z)
end

function UnitController:Start()

	-- @TODO ในอนาคต ดึง playLoadUnit player data มาใช้ในการ spawn unit
end

return UnitController.new()
