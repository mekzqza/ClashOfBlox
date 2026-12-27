--!strict

--[[
    -- เก็บ current vision ของผู้เล่นที่กำจะถูกโจมตี
    -- ถ้ากดอะรก็ตาม จะเข้าสู่ Battlemode เพื่อจัดการ Simulation ของการโจมตี

]]
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local Events = require(ReplicatedStorage.Shared.Events)
local EventBus = require(ReplicatedStorage.SystemsShared.EventBus)
local Simulation = require(ReplicatedStorage.Shared.Simulation)
local BaseStats = require(ReplicatedStorage.Shared.BaseStats)
local BuildingConfig = require(ReplicatedStorage.Shared.BuildingConfig)
local GameEnum = require(ReplicatedStorage.Shared.GameEnum)
local RaidConfig = require(ReplicatedStorage.Shared.RaidConfig)
local SkillConfig = require(ReplicatedStorage.Shared.SkillConfig)
local UnitConfig = require(ReplicatedStorage.Shared.UnitConfig)
local CombatEffects = require(ReplicatedStorage.Utils.CombatEffects)
local Effects = require(ReplicatedStorage.Utils.Effects)
local Motion = require(ReplicatedStorage.Utils.Motion)
local Sounds = require(ReplicatedStorage.Utils.Sounds)
local Zones = require(ReplicatedStorage.Utils.Zones)

local CONFIG = {
	CELL_SIZE = 4, --stud
	INTERVAL = 1 / Simulation.TICKS_PER_SECOND, -- วินาทีต่อ tick
	COUNTDOWN = 10 * Simulation.TICKS_PER_SECOND, -- tick สุดท้ายที่มีเสียงนับถอยหลัง
	REPLAY_END_PAUSE = 2, -- วินาทีที่ค้างภาพสุดท้ายไว้ก่อนกลับบ้าน
	TURN_SPEED = 10, -- ยิ่งมากยิ่งเลี้ยวไว (หน่วยเป็น 1/วินาที) ปรับด้วยตาได้เลย

	NO_DROP = { Color = Color3.fromRGB(255, 40, 40), LineWidth = 0.5, HasGrid = true },
	NO_DROP_FLASH = 1.5, -- วินาที

	FLY_HEIGHT = 9, --stud เหนือพื้น
	GUARD_COLOR = Color3.fromRGB(255, 60, 60), -- ขอบของฮีโร่ที่เฝ้าฐาน

	SHOT_HEIGHT = 6, --stud เหนือพื้นตรงกลางป้อม ใช้เมื่อโมเดลไม่มี Attachment บนยอด
	CHEST = Vector3.new(0, 3, 0), -- จากพื้นถึงอกทหารหรือกลางตึก: กระสุนออกจากตรงนี้และโดนตรงนี้
	LOOT_PIECES = 12, -- ที่กระเด็นออกจากเหมืองหรือคลังที่พัง
	LIGHTNING_COLOR = Color3.fromRGB(120, 170, 255),
	LIGHTNING_TIME = 0.25, -- วินาที
	RUBBLE_COLOR = Color3.fromRGB(92, 84, 76),
	RUBBLE_FILL = 0.9, -- ของความกว้างตึก
	RUBBLE_HEIGHT = 0.4, --stud จากพื้นของ grid ถึงกลางแผ่น ต่ำกว่านี้จมใต้หญ้า
}

-- หันหน้าจาก position ไปหา target โดยตัดแกน Y ออก (ไม่ก้ม/เงยตอนพื้นต่างระดับ)
-- คืน nil เมื่อไม่มีเป้าหมาย หรือสองจุดทับกันจนหามุมไม่ได้ — ให้ผู้เรียกคงมุมเดิมไว้
local function lookAtFlat(position: Vector3, target: Vector3?): CFrame?
	if not target then
		return nil
	end
	local flat = Vector3.new(target.X, position.Y, target.Z)
	if (flat - position).Magnitude < 0.01 then
		return nil
	end
	return CFrame.lookAt(position, flat)
end

local BattleController = {}
local EventHandler: { [number]: (any, Simulation.SimEvent) -> () } = {}
BattleController.__index = BattleController
function BattleController.new()
	local self = setmetatable({}, BattleController)
	self._BattleFolder = nil :: Folder?
	self._victem = nil :: Player?

	-- game simulation state
	self._state = Simulation.NewState({})

	-- Data Visualization
	self._buildings = {} :: { [string]: Simulation.BuildingState }

	--Model Visualization
	self._UnitsTemplate = nil
	self._unitModels = {} :: { [string]: Model }
	self._buildingModels = {} :: { [string]: Model }
	self._healthBars = {} :: { [string]: BillboardGui } -- key = UnitId หรือ BuildingId

	-- Dir = ทิศเดินของช่วงนี้ คำนวณตอนสร้าง entry (10Hz) ไม่ใช่ทุกเฟรม
	self._unitVisuals = {} :: {
		[string]: {
			Prev: Vector3,
			Current: Vector3,
			Dir: Vector3,
			StartTime: number,
			Duration: number,
			IsMoving: boolean,
		},
	}
	self._beams = {} :: { [string]: { UnitId: string, Stop: () -> () } } -- key = BuildingId ของป้อมที่ยิงค้างอยู่
	self._dying = {} :: { [Model]: thread } -- ท่าตายยังเล่นไม่จบ; thread = งานที่รอเก็บตัวนั้น
	-- ระยะเยื้องจากกลาง cell ตอนวาง unit ครั้งแรก (visual เท่านั้น — simulation อยู่บน grid ล้วน)
	self._unitOffsets = {} :: { [string]: Vector3 }
	-- จุดที่ unit หันหน้าเข้าหาตอนยืนนิ่ง = ตำแหน่งเป้าหมาย (ตอนเดินหันตามทิศเดินแทน)
	self._unitFacing = {} :: { [string]: Vector3 }
	self._runServiceConnection = nil :: RBXScriptConnection?

	self._isAway = false -- ออกจากบ้านแล้ว: กำลังหา ดูฐาน หรือรบอยู่
	self._raid = nil :: any -- ข้อมูลฐานที่ server ส่งมา; nil = ยังรออยู่
	self._isRaiding = false -- วางทหารตัวแรกแล้ว
	self._macthConnection = nil
	self._noDropFolder = nil :: Folder? -- พื้นแดงที่วางทหารไม่ได้
	self._noDropShown = nil :: any -- เขตที่วาดอยู่ตอนนี้
	self._spellsDrawn = 0

	self._isReady = false
	self._onReadyCallback = nil :: ((BasePart) -> ())?
	self._gridOriginX = 0 :: number
	self._gridOriginZ = 0 :: number
	self._gridSurfaceY = 0 :: number

	self._UnitController = nil

	return self
end

function BattleController:SetDependencies(locator)
	self._UnitController = locator:Get("UnitController")
	self._BuildingController = locator:Get("BuildingController")
	self._PlayerDataController = locator:Get("PlayerDataController")
	self._CameraController = locator:Get("CameraController")
end

function BattleController:GridCoordsToWorld(startX: number, startZ: number, sizeX: number, sizeZ: number): Vector3
	local x = (self._gridOriginX :: number) + startX * CONFIG.CELL_SIZE + sizeX * CONFIG.CELL_SIZE / 2
	local z = (self._gridOriginZ :: number) + startZ * CONFIG.CELL_SIZE + sizeZ * CONFIG.CELL_SIZE / 2
	return Vector3.new(x, self._gridSurfaceY, z)
end

-- จุดกึ่งกลางตึกในพิกัดโลก ใช้เป็นเป้าให้ unit หันหน้าเข้าหา
function BattleController:_buildingCenterWorld(buildingId: string): Vector3?
	local building = self._buildings[buildingId]
	if not building then
		return nil
	end
	return self:GridCoordsToWorld(
		building.Position.GridX,
		building.Position.GridZ,
		building.Dimensions.Width,
		building.Dimensions.Length
	)
end

-- จุดที่ต้องเล็งถ้าจะตี id นี้: กลางตึก หรืออกของทหาร; nil = ไม่อยู่บนจอแล้ว
function BattleController:_aimAt(id: string): Vector3?
	local unitModel: Model? = self._unitModels[id]
	local feet: Vector3? = if unitModel then unitModel:GetPivot().Position else self:_buildingCenterWorld(id)
	return if feet then feet + CONFIG.CHEST else nil
end

function BattleController:RegisterZone(part: BasePart)
	self._gridOriginX = part.Position.X - part.Size.X / 2
	self._gridOriginZ = part.Position.Z - part.Size.Z / 2
	self._gridSurfaceY = part.Position.Y + part.Size.Y / 2

	self._isReady = true
	if self._onReadyCallback then
		self._onReadyCallback(part)
		self._onReadyCallback = nil
	end
end

function BattleController:GetFootPrintStart(position: Vector3, sizeX: number?, sizeZ: number?): (number, number)
	local halfX = (sizeX or 1) * CONFIG.CELL_SIZE / 2
	local halfZ = (sizeZ or 1) * CONFIG.CELL_SIZE / 2
	local startX = math.floor((position.X - self._gridOriginX - halfX) / CONFIG.CELL_SIZE)
	local startZ = math.floor((position.Z - self._gridOriginZ - halfZ) / CONFIG.CELL_SIZE)
	return startX, startZ
end

function BattleController:SpawnUnit(unitEnum: number, unitLevel, position: Simulation.GridPosition, offset: Vector3?)
	-- sim ก่อน visual เสมอ: โมเดลหายต้องไม่ทำให้ผลการรบเปลี่ยน
	local unit = Simulation.DeployUnit(self._state, unitEnum, unitLevel, position)
	EventBus:Emit(Events.C2S_DEPLOY_TROOP, {
		UnitEnum = unitEnum,
		Gridx = position.GridX,
		Gridz = position.GridZ,
		Tick = self._state.Tick,
	})
	if unit then -- เวทมนตร์ไม่มีตัว _drawTick วาดวงให้
		self:_createUnitModel(unit, offset)
	end
end

function BattleController:_createUnitModel(unit: Simulation.UnitState, offset: Vector3?)
	local unitId, position = unit.UnitId, unit.Position
	-- หน้าของแม่ทัพ: เราเป็นฝั่งบุก ยกเว้นตอนดูย้อนหลังซึ่งเราเป็นเจ้าของฐาน; nil = เรา
	local raid = self._raid
	local isMine = (unit.Post ~= nil) == (raid.Replay ~= nil)
	local unitModel: Model = self._UnitController:GetUnit(
		GameEnum:GetUnitTypeById(unit.UnitEnum),
		unit.UnitLevel,
		if isMine then nil else raid.Attacker or raid.Target.UserId
	)
	unitModel.Name = unitId
	unitModel.Parent = self._BattleFolder
	self._unitOffsets[unitId] = (offset or Vector3.zero)
		+ Vector3.new(0, if unit.IsFlying then CONFIG.FLY_HEIGHT else 0, 0)
	local worldPos = self:GridCoordsToWorld(position.GridX, position.GridZ, 1, 1) :: Vector3 + self._unitOffsets[unitId]
	if unit.Post then -- ฮีโร่ที่เฝ้าฐาน: ยืนอยู่ก่อนแล้ว มีขอบแดงให้รู้ว่าไม่ใช่ฮีโร่ของคนบุก
		local outline = Instance.new("Highlight")
		outline.FillTransparency = 1
		outline.OutlineColor = CONFIG.GUARD_COLOR
		outline.Parent = unitModel
	else
		-- เลือกเป้าด้วย logic เดียวกับ stepTick เพื่อให้หันถูกตัวตั้งแต่เฟรมแรก ไม่ต้องรอ tick
		local firstTargetId = Simulation.NearestBuilding(unit, self._state.Buildings)
		self._unitFacing[unitId] = if firstTargetId then self:_buildingCenterWorld(firstTargetId) else nil
		Sounds.play(
			if unit.SummonedBy then "Summon" elseif UnitConfig.IsHero(unit.UnitEnum) then "HeroDeploy" else "Deploy"
		)
	end
	unitModel:PivotTo(lookAtFlat(worldPos, self._unitFacing[unitId]) or CFrame.new(worldPos))
	if not unit.Post then
		CombatEffects.deploy(unitModel)
	end
	-- ท่าเริ่มต้นตาม state ที่ RegisterUnit ตั้งมา (IDLE) — tick แรกจะสลับเป็น MOVING เอง
	self._UnitController:PlayAnimation(unitModel, unit.state)
	self._unitModels[unitId] = unitModel
end

function BattleController:CanUseSkill(name: string): boolean
	return if self._isRaiding then Simulation.CanUseSkill(self._state, name) else false
end

function BattleController:CanDeploy(gridX: number, gridZ: number, unitEnum: number): boolean
	return self._raid ~= nil and Simulation.CanDeploy(self._state, gridX, gridZ, unitEnum)
end

function BattleController:_onGround(position: Vector3): Vector3
	return Vector3.new(position.X, self._gridSurfaceY, position.Z)
end

-- ภาพของเวทมนตร์ที่เพิ่งวาง หรือสกิลที่เพิ่งใช้
function BattleController:_drawSpell(spell: Simulation.SpellState)
	local center = self:GridCoordsToWorld(spell.Position.GridX, spell.Position.GridZ, 1, 1)
	local skill = if spell.Skill then SkillConfig.Get(spell.Skill) else nil
	local look = if skill then skill.Look else GameEnum:GetUnitTypeById(spell.UnitEnum)
	Sounds.play(look or "Spell")
	if not look then
		return -- เรียกทหาร: ตัวที่โผล่มามีแสงของมันเอง
	elseif look == "Meteor" then
		CombatEffects.meteor(center, Effects.radius(spell.Radius))
		return
	elseif spell.Damage > 0 then -- ดาเมจลงไปแล้ว สายฟ้าจึงผ่าทันที
		CombatEffects.lightning(center)
		Effects.ring(self._BattleFolder, center, spell.Radius, CONFIG.LIGHTNING_COLOR, CONFIG.LIGHTNING_TIME)
		return
	end
	local function troops(): { Instance } -- ไม่มีผลกับฮีโร่ที่เฝ้าฐาน
		local models = {}
		for _, unit in self._state.Units do
			table.insert(models, self._unitModels[unit.UnitId])
		end
		return models
	end
	CombatEffects.castSpell(look, center, {
		radius = Effects.radius(spell.Radius),
		time = spell.Duration / Simulation.TICKS_PER_SECOND,
		noBottle = skill ~= nil,
		units = if spell.Freeze then nil else troops,
	})
end

-- หลอดเลือดขึ้นเมื่อโดนตีแล้วเท่านั้น; model = nil: กับดักที่คนบุกมองไม่เห็น
function BattleController:_drawHealth(id: string, model: Model?, hp: number, maxHp: number)
	local bar: BillboardGui? = self._healthBars[id]
	if not model or hp <= 0 or hp >= maxHp then
		if bar then
			bar:Destroy()
			self._healthBars[id] = nil
		end
		return
	end
	local shown = bar or Effects.healthBar(self._BattleFolder, model)
	self._healthBars[id] = shown
	Effects.setHealth(shown, hp / maxHp)
end

-- พื้นแดงตรงที่วางทหารไม่ได้ เท่าเดิมแม้ตึกพัง และหายไปเมื่อวางทหารหมดแล้ว
function BattleController:_drawNoDrop()
	local cells = if self._state.TroopsLeft == 0 then {} else self._state.NoDrop
	if self._noDropFolder and cells ~= self._noDropShown then
		self._noDropShown = cells
		Zones.draw(self._noDropFolder, self, cells, CONFIG.NO_DROP)
	end
end

-- เน้นให้เห็นครู่หนึ่ง เมื่อผู้เล่นแตะในเขต
function BattleController:FlashNoDropZone()
	for _, piece in (if self._noDropFolder then self._noDropFolder:GetChildren() else {}) :: { any } do
		if piece:FindFirstChildOfClass("Texture") then
			piece.Transparency = 0.4
			TweenService:Create(piece, TweenInfo.new(CONFIG.NO_DROP_FLASH), { Transparency = 1 }):Play()
		end
	end
end

-- ── สิ่งที่หน้าจออ่านไปแสดง ──────────────────────────────────────
function BattleController:IsAway(): boolean
	return self._isAway
end

function BattleController:GetRaid(): any
	return self._raid
end

-- ผลถ้าจบตอนนี้; nil = ยังไม่เริ่มสู้
function BattleController:GetResult(): Simulation.Result?
	return if self._isRaiding then Simulation.GetResult(self._state, "GiveUp") else nil
end

function BattleController:GetSecondsLeft(): number
	return (Simulation.MATCH_TICKS - self._state.Tick) / Simulation.TICKS_PER_SECOND
end

-- event นี้ยิงตรงจังหวะที่ดาเมจลงจริง ใช้กับสิ่งที่ต้องตรงจังหวะ
-- ส่วนท่าตีที่เป็นอนิเมชันเปลี่ยนตาม state ใน _drawTick
EventHandler[Simulation.EVENT.Unit_Attack] = function(self, event: Simulation.SimEvent)
	local model = if event.UnitId then self._unitModels[event.UnitId] else nil
	local target = if event.TargetId then self:_aimAt(event.TargetId) else nil
	if not model or not target then
		return
	end
	self._UnitController:Strike(model)
	local unitData: any = UnitConfig:GetUnitData(model:GetAttribute("UnitType"))
	local blast = event.SplashRadius or 0
	Effects.attack(self._BattleFolder, {
		Look = unitData.Look,
		Level = model:GetAttribute("UnitLevel"),
		From = model:GetPivot() + CONFIG.CHEST,
		To = if blast > 0 then self:_onGround(target) else target,
		Blast = blast,
	})
end

-- ลำแสงเส้นเดียวค้างที่เป้าเดิมและร้อนขึ้นเรื่อยๆ ไม่ใช่เส้นใหม่ทุกนัด
function BattleController:_holdBeam(building: Simulation.BuildingState, unitId: string, from: Vector3)
	local beam = self._beams[building.BuildingId]
	if beam and beam.UnitId == unitId then
		return
	end
	self:_stopBeam(building.BuildingId)
	Sounds.play("Beam")
	self._beams[building.BuildingId] = {
		UnitId = unitId,
		Stop = CombatEffects.beam(from, function(): Vector3?
			return if self._unitModels[unitId] then self:_aimAt(unitId) else nil
		end, {
			heatTime = Simulation.MAX_HEAT / building.HeatUp * building.AttackCooldown * CONFIG.INTERVAL,
		}),
	}
end

function BattleController:_stopBeam(buildingId: string)
	local beam = self._beams[buildingId]
	if beam then
		beam.Stop()
		self._beams[buildingId] = nil
	end
end

EventHandler[Simulation.EVENT.Building_Attack] = function(self, event: Simulation.SimEvent)
	local center = if event.BuildingId then self:_buildingCenterWorld(event.BuildingId) else nil
	local unitModel: Model? = if event.UnitId then self._unitModels[event.UnitId] else nil
	if not center or not unitModel then
		return
	end

	local target = self:_aimAt(event.UnitId)
	local building = self._buildings[event.BuildingId]
	local model = self._buildingModels[event.BuildingId]
	local top = if model then model:FindFirstChildWhichIsA("Attachment", true) else nil
	local muzzle = if model then Motion.fire(model, target) else nil
	local from: Vector3 = muzzle
		or if top and top.Parent:IsA("BasePart")
			then top.Parent.CFrame:PointToWorldSpace(top.Position)
			elseif building.Category == "Trap" then center
			else center + Vector3.new(0, CONFIG.SHOT_HEIGHT, 0)
	local unitData: any = UnitConfig:GetUnitData(unitModel:GetAttribute("UnitType") :: string)
	local buildingData: any = BuildingConfig:GetBuildingDataByEnum(building.BuildingEnum, building.BuildingLevel)
	if buildingData.Look == "Beam" then
		self:_holdBeam(building, event.UnitId, from)
		return
	end
	local blast = event.SplashRadius or 0
	Effects.attack(self._BattleFolder, {
		Look = buildingData.Look,
		Level = building.BuildingLevel,
		From = CFrame.new(from),
		-- ระเบิดกลางฝูงที่บินอยู่ ไม่ใช่บนพื้นข้างใต้
		To = if blast > 0 and not unitData.IsFlying then self:_onGround(target) else target,
		Blast = blast,
		InAir = unitData.IsFlying,
	})
end

EventHandler[Simulation.EVENT.Building_Destroyed] = function(self, event: Simulation.SimEvent)
	local buildingId = event.BuildingId
	if not buildingId then
		return
	end

	local model = self._buildingModels[buildingId]
	local center: Vector3? = self:_buildingCenterWorld(buildingId)
	if not model or not center then
		return
	end
	CombatEffects.collapse(model)
	local target = self._raid.Target -- nil = ดูย้อนหลัง รู้แค่ว่าตึกแบบนี้เก็บอะไร
	for _, resource in BaseStats.Holds(self._raid.Buildings[buildingId]) do
		if not target or ((target.Loot[buildingId] or {})[resource] or 0) > 0 then
			CombatEffects.loot(resource, model, { pieces = CONFIG.LOOT_PIECES })
		end
	end
	model:Destroy()
	self._buildingModels[buildingId] = nil

	-- ซากอยู่จนจบ raid (_clearBase เก็บ)
	local size = self._buildings[buildingId].Dimensions
	local width, length = size.Width * CONFIG.CELL_SIZE, size.Length * CONFIG.CELL_SIZE
	Effects.part(self._BattleFolder, {
		Color = CONFIG.RUBBLE_COLOR,
		Size = Vector3.new(width * CONFIG.RUBBLE_FILL, 0.4, length * CONFIG.RUBBLE_FILL),
		Position = center + Vector3.new(0, CONFIG.RUBBLE_HEIGHT, 0),
	})
	Sounds.play("Collapse")
end

EventHandler[Simulation.EVENT.Unit_Died] = function(self, event: Simulation.SimEvent)
	local unitId = event.UnitId
	if not unitId then
		return
	end

	local model = self._unitModels[unitId]
	if model then
		self._unitModels[unitId] = nil
		local position = model:GetPivot().Position
		local seconds = self._UnitController:PlayAnimation(model, Simulation.UNIT_STATE.DIED)
		if seconds then
			-- _clearBase เก็บให้ ถ้าการรบจบก่อนท่าตายจบ
			self._dying[model] = task.delay(seconds, function()
				self._dying[model] = nil
				CombatEffects.defeat(self:_onGround(position))
				self._UnitController:RecycleUnit(model)
			end)
		else
			CombatEffects.defeat(position)
			self._UnitController:RecycleUnit(model)
		end
		self:_drawHealth(unitId, nil, 0, 0)
		Sounds.play("Died")
	end
	self._unitVisuals[unitId] = nil
	self._unitOffsets[unitId] = nil
	self._unitFacing[unitId] = nil
end

function BattleController:StartRiding()
	self._isRaiding = true

	self._runServiceConnection = RunService.Heartbeat:Connect(function(deltaTime: number)
		local turnAlpha = math.min(deltaTime * CONFIG.TURN_SPEED, 1)
		for unitId, visual in self._unitVisuals do
			local alpha = math.clamp((os.clock() - visual.StartTime) / visual.Duration, 0, 1)
			local model = self._unitModels[unitId]
			if model then
				local prevPos = visual.Prev
				local currentPos = visual.Current
				local interpolatedPos = prevPos:Lerp(currentPos, alpha)

				-- กำลังเดิน → หันตามทิศเดิน, ยืนนิ่ง (เช่นตอนตีตึก) → หันเข้าหาเป้าหมาย
				-- alpha ครบ 1 ก่อนก้าวถัดไปได้หนึ่งเฟรม ถ้ายังเดินอยู่ต้องไม่หันกลับไปกลับมา
				local isWalking = visual.Dir.Magnitude > 0.01 and (alpha < 1 or visual.IsMoving)
				local desired = if isWalking
					then CFrame.lookAt(interpolatedPos, interpolatedPos + visual.Dir)
					else lookAtFlat(interpolatedPos, self._unitFacing[unitId])

				local rotation: CFrame = (model :: Model):GetPivot().Rotation
				if desired then
					rotation = rotation:Lerp(desired.Rotation, turnAlpha)
				end
				local motion = self._UnitController:Motion(model, if isWalking then alpha else nil)
				model:PivotTo((rotation + interpolatedPos) * motion)
			end
		end
	end)

	self._macthConnection = task.spawn(function()
		local nextTickAt = os.clock()
		local function waitForTick()
			-- นับจากเวลาที่ควรเป็น ไม่ใช่รอทีละ 0.1: task.wait เกินทุกครั้ง สะสม 200 tick จะช้าไปหลายวินาที
			nextTickAt += CONFIG.INTERVAL
			task.wait(math.max(0, nextTickAt - os.clock()))
		end

		local replay = self._raid.Replay
		if replay then
			local result = Simulation.runMathc(self._state, replay.Deployments, replay.EndTick, function(events)
				self:_drawTick(events)
				waitForTick()
			end)
			task.wait(CONFIG.REPLAY_END_PAUSE)
			self:MatchEnd(result.Reason)
			return
		end

		local endReason: any = nil
		while not endReason do
			waitForTick()
			local _, events = Simulation.stepTick(self._state)
			self:_drawTick(events)
			endReason = Simulation.GetEndReason(self._state)
		end
		self:MatchEnd(endReason)
	end)
end

-- วาดสิ่งที่เกิดขึ้นใน tick ที่เพิ่งผ่านไป
function BattleController:_drawTick(events: { Simulation.SimEvent })
	-- ดูย้อนหลัง: runMathc วางทหารแล้วเดินไปหนึ่ง tick ต้องมีโมเดลก่อนวาดสิ่งที่เกิดกับตัวนั้นใน tick นี้
	for _, unit in self._state.Units do
		if unit.state ~= Simulation.UNIT_STATE.DIED and not self._unitModels[unit.UnitId] then
			self:_createUnitModel(unit)
		end
	end

	for _, event in events do
		local handler = EventHandler[event.Type]
		if handler then
			handler(self, event)
		else
			warn("[BattleController] No handler for event type: " .. event.Type)
		end
	end

	for index = self._spellsDrawn + 1, #self._state.Spells do
		self:_drawSpell(self._state.Spells[index])
	end
	self._spellsDrawn = #self._state.Spells
	self:_drawNoDrop()
	local ticksLeft = Simulation.MATCH_TICKS - self._state.Tick
	if ticksLeft > 0 and ticksLeft <= CONFIG.COUNTDOWN and ticksLeft % Simulation.TICKS_PER_SECOND == 0 then
		Sounds.play("Countdown")
	end

	for _, building in self._state.Buildings do
		local buildingId = building.BuildingId
		local model = self._buildingModels[buildingId]
		self:_drawHealth(buildingId, model, building.Hp, building.MaxHp)
		-- ป้อมหันตามเป้าตลอด กระสุนนัดต่อไปจะได้ออกจากลำกล้องที่ชี้ถูกทางแล้ว
		local target = if model and building.TargetId then self:_aimAt(building.TargetId) else nil
		if target then
			Motion.aim(model, target)
		end
		local beam = self._beams[buildingId]
		if beam and (building.Hp <= 0 or building.TargetId ~= beam.UnitId) then
			self:_stopBeam(buildingId)
		end
	end

	for _, unit in self._state.Units do
		self:_drawUnit(unit)
	end
	for _, guard in self._state.Guards do
		self:_drawUnit(guard)
	end
end

function BattleController:_drawUnit(unit: Simulation.UnitState)
	if unit.Hp <= 0 then
		return
	end
	local unitId = unit.UnitId
	-- สลับอนิเมชันตาม state — สั่งทุก tick ได้ PlayAnimation กันการเล่นซ้ำให้เองแล้ว
	-- (unit.state ใช้เลขชุดเดียวกับ key ใน UnitConfig.AnimationId)
	local unitModel = self._unitModels[unitId]
	self._UnitController:PlayAnimation(unitModel, unit.state)
	self:_drawHealth(unitId, unitModel, unit.Hp, unit.MaxHp)

	if unit.TargetId then
		self._unitFacing[unitId] = self:_aimAt(unit.TargetId) or self._unitFacing[unitId]
	end

	local currentWorld = self:GridCoordsToWorld(unit.Position.GridX, unit.Position.GridZ, 1, 1) :: Vector3
		+ (self._unitOffsets[unitId] or Vector3.zero)
	local oldVisual = self._unitVisuals[unitId]
	if not oldVisual or (oldVisual.Current :: Vector3) ~= currentWorld then
		local prevWorld: Vector3 = oldVisual and oldVisual.Current or currentWorld
		local delta = currentWorld - prevWorld
		self._unitVisuals[unitId] = {
			Prev = prevWorld,
			Current = currentWorld,
			-- เดินได้ทีละช่อง (ทแยง = 1.4) ไกลกว่านั้น = โดนลมพัด: ปลิวถอยหลังโดยยังหันหน้าหาเป้า
			Dir = if delta.Magnitude > CONFIG.CELL_SIZE * 1.5 then Vector3.zero else Vector3.new(delta.X, 0, delta.Z),
			StartTime = os.clock(),
			Duration = Simulation.STEP / Simulation.Pace(unit) * CONFIG.INTERVAL,
			IsMoving = false,
		}
	end
	self._unitVisuals[unitId].IsMoving = unit.state == Simulation.UNIT_STATE.MOVING
end

-- ออกจาก raid ทันที ไม่ว่าจะเริ่มสู้แล้วหรือยังแค่ดูฐานอยู่
function BattleController:GiveUp()
	-- หยุด loop ก่อน ไม่งั้นมันจะตื่นมาเรียก MatchEnd ซ้ำ
	local matchThread = self._macthConnection
	if matchThread and coroutine.status(matchThread) == "suspended" then
		task.cancel(matchThread)
	end
	self:MatchEnd("GiveUp")
end

function BattleController:MatchEnd(reason: Simulation.EndReason)
	-- ต้องคิดผลก่อนล้าง state; ยังไม่ได้วางทหารสักตัว = ไม่มีผลให้โชว์
	local result = if self._isRaiding then Simulation.GetResult(self._state, reason) else nil
	if self._raid and self._raid.Replay then
		result = nil
	else
		EventBus:Emit(Events.C2S_RAID_ENDED, { Tick = self._state.Tick })
	end
	self:_clearBase()
	self._isAway = false
	if result and result.Stars > 0 then
		CombatEffects.victory(self._CameraController:GetFocus())
	end
	EventBus:Emit(Events.LOCAL_RAID_ENDED, result)
	EventBus:Emit(Events.LOCAL_MODE_CHANGED, "OwnHome")
end

-- เก็บฐานคู่ต่อสู้และทหารออกจากจอ
function BattleController:_clearBase()
	self._raid = nil
	self._isRaiding = false
	self._macthConnection = nil
	self._state = Simulation.NewState({})
	self._buildings = {}
	self._unitVisuals = {}
	self._unitOffsets = {}
	self._unitFacing = {}
	self._spellsDrawn = 0

	if self._runServiceConnection then
		self._runServiceConnection:Disconnect()
		self._runServiceConnection = nil
	end
	for _, model in self._unitModels do
		self._UnitController:RecycleUnit(model)
	end
	self._unitModels = {}
	for model, waiting in self._dying do
		task.cancel(waiting)
		self._UnitController:RecycleUnit(model)
	end
	self._dying = {}
	self._beams = {}
	-- ตึก ซาก หลอดเลือด และภาพที่ยังไม่หมดเวลา
	CombatEffects.clear()
	if self._BattleFolder then
		self._BattleFolder:ClearAllChildren()
	end
	self._buildingModels = {}
	self._healthBars = {}
	self._noDropFolder = nil
	self._noDropShown = nil
end

-- ออกจากบ้านไปหาคู่ต่อสู้ หรือเปลี่ยนคู่ถ้ายังไม่เริ่มสู้
function BattleController:Next()
	if self._isAway and not self._raid or self._isRaiding then
		return -- กำลังหาอยู่ หรือเริ่มสู้ไปแล้ว
	end
	self:_clearBase()
	self:_leaveHome()
	EventBus:Emit(Events.C2S_REQUEST_FINDING_RAID)
end

function BattleController:_leaveHome()
	if not self._isAway then
		self._isAway = true
		EventBus:Emit(Events.LOCAL_MODE_CHANGED, "Raid")
	end
end

-- ดูการรบเก่าที่ฐานตัวเอง: ทุกอย่างเกิดในเครื่องนี้ ไม่ส่งอะไรให้ server
function BattleController:_watch(replay: any, attacker: number)
	self:_leaveHome()
	self:_showBase({
		Buildings = replay.Buildings,
		Guards = replay.Guards,
		MapSkin = self._PlayerDataController:Get("MapSkin"),
		Kits = replay.Kits,
		Troops = {},
		Replay = replay,
		Attacker = attacker,
	})
	self._state.TroopsLeft = replay.TroopCount
	self:StartRiding()
end

-- เอาฐานคู่ต่อสู้ขึ้นจอและเข้าการจำลอง
function BattleController:_showBase(data: any)
	self._raid = data
	self._state = Simulation.Load(data.Buildings, data.Guards, data.Kits)
	if data.Target and data.Target.UserId == RaidConfig.COMPUTER then
		Simulation.CloseInside(self._state)
	end

	-- sim ครบแล้วค่อยสร้างโมเดล: โมเดลหาย 1 หลังต้องไม่ทำให้ตึกที่เหลือหายจากการรบ
	for _, building in self._state.Buildings do
		self._buildings[building.BuildingId] = building
		-- คนบุกไม่เห็นกับดัก; ไม่มี Target = เจ้าของฐานกำลังดูย้อนหลัง
		if building.Category == "Trap" and data.Target then
			continue
		end
		local model = self._BuildingController:CreateModel(data.Buildings[building.BuildingId])
		if model then
			model.Name = building.BuildingId
			model.Parent = self._BattleFolder
			self._buildingModels[building.BuildingId] = model
		end
	end
	for _, guard in self._state.Guards do
		self:_createUnitModel(guard)
	end
	if not data.Replay then
		local folder = Instance.new("Folder")
		folder.Name = "NoDrop"
		folder.Parent = self._BattleFolder
		self._noDropFolder = folder
		self:_drawNoDrop()
	end
	EventBus:Emit(Events.LOCAL_RAID_FOUND, data)
end

function BattleController:Init()
	if not self._UnitController then
		warn("[BattleController] UnitController dependency not set")
		return
	end
end

function BattleController:Start()
	EventBus:On(Events.S2C_FOUND_RAID_TARGET, function(data)
		EventBus:Emit(Events.C2S_RAID_TARGET_ARRIVED)
		-- แก้แค้นหรือสงคราม: ยังอยู่บ้านจนกว่า server จะตกลง
		if data.Target and (data.Target.RevengeId or data.Target.War) then
			self:_leaveHome()
		end
		if self._isAway and not self._raid then
			self:_showBase(data)
		end
	end)

	EventBus:On(Events.S2C_REPLAY, function(data)
		if data.Replay and not self._isAway then
			self:_watch(data.Replay, data.Attacker)
		end
	end)

	EventBus:On(Events.LOCAL_USE_SKILL, function(name: string)
		if self._isRaiding and Simulation.UseSkill(self._state, name) then
			EventBus:Emit(Events.C2S_USE_SKILL, { Skill = name, Tick = self._state.Tick })
		end
	end)

	EventBus:On(Events.LOCAL_DEPLOY_UNIT, function(data)
		if not self._isRaiding then
			self:StartRiding()
		end

		local unitEnum = data.UnitEnum
		if not unitEnum then
			warn("[BattleController] No unit enum data received for deployment")
			return
		end

		local girdPosition = data.GirdPosition
		if not girdPosition then
			warn("[BattleController] No grid position data received for unit deployment")
			return
		end
		local unitLevel = data.UnitLevel or 1
		self._state.TroopsLeft = data.TroopsLeft
		self:SpawnUnit(unitEnum, unitLevel, girdPosition, data.Offset)
	end)

	EventBus:On(Events.LOCAL_FOLDER_READY, function(data)
		local folder = data.Folder
		local gridPart = folder:WaitForChild("GridPart", 30)
		if not gridPart then
			warn(`[BattleController] Grid part not found for folder: {data.FolderName}`)
			return
		end
		local logicPart = gridPart:WaitForChild("LogicPart", 30)
		if not logicPart or not logicPart:IsA("BasePart") then
			warn(`[BattleController] Logic part not found or not a BasePart for folder: {data.FolderName}`)
			return
		end

		self._BattleFolder = folder:WaitForChild("BattleFolder", 30)
		if not self._BattleFolder or not self._BattleFolder:IsA("Folder") then
			warn(`[BattleController] Battle folder not found or not a Folder for folder: {data.FolderName}`)
			return
		end
		self:RegisterZone(logicPart)
	end)

	EventBus:On(Events.LOCAL_TOGGLE_UI, function(target)
		if target == "Attack" and not self._isAway then -- ปุ่มในหน้ากองทัพ กดได้เมื่อมีทหารแล้วเท่านั้น
			self:Next()
		end
	end)
end

return BattleController.new()
