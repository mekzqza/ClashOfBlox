--!strict

--[[
    -- เก็บ current vision ของผู้เล่นที่กำจะถูกโจมตี
    -- ถ้ากดอะรก็ตาม จะเข้าสู่ Battlemode เพื่อจัดการ Simulation ของการโจมตี

]]
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Events = require(ReplicatedStorage.Shared.Events)
local EventBus = require(ReplicatedStorage.SystemsShared.EventBus)
local Simulation = require(ReplicatedStorage.Shared.Simulation)
local GameEnum = require(ReplicatedStorage.Shared.GameEnum)
local Army = require(ReplicatedStorage.Shared.Army)
local Effects = require(ReplicatedStorage.Utils.Effects)
local Sounds = require(ReplicatedStorage.Utils.Sounds)

local CONFIG = {
	CELL_SIZE = 4, --stud
	KEYSTORE = {
		["Gridx"] = 1,
		["Gridz"] = 2,
		["BuildingEnum"] = 3,
		["BuildingLevel"] = 4,
		["EndTime"] = 5,
		["LastCollectedTime"] = 6,
	},
	INTERVAL = 1 / Simulation.TICKS_PER_SECOND, -- วินาทีต่อ tick
	REPLAY_END_PAUSE = 2, -- วินาทีที่ค้างภาพสุดท้ายไว้ก่อนกลับบ้าน
	TURN_SPEED = 10, -- ยิ่งมากยิ่งเลี้ยวไว (หน่วยเป็น 1/วินาที) ปรับด้วยตาได้เลย

	NO_DROP_SECONDS = 1.5,

	FLY_HEIGHT = 9, --stud เหนือพื้น

	SHOT_HEIGHT = 6, --stud เหนือพื้นตรงกลางป้อม
	BLAST_TIME = 0.25, -- วินาที
	BLAST_COLOR = Color3.fromRGB(255, 160, 60),
	SKY_HEIGHT = 60, --stud ที่สายฟ้าลงมา
	RUBBLE_COLOR = Color3.fromRGB(92, 84, 76),
	RUBBLE_FILL = 0.9, -- ของความกว้างตึก
	SPELL_COLORS = {
		Lightning = Color3.fromRGB(120, 170, 255),
		Healing = Color3.fromRGB(255, 220, 90),
		Rage = Color3.fromRGB(190, 80, 255),
	},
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
	self._unitStruckAt = {} :: { [string]: number } -- os.clock ที่ตีครั้งล่าสุด
	-- ระยะเยื้องจากกลาง cell ตอนวาง unit ครั้งแรก (visual เท่านั้น — simulation อยู่บน grid ล้วน)
	self._unitOffsets = {} :: { [string]: Vector3 }
	-- จุดที่ unit หันหน้าเข้าหาตอนยืนนิ่ง = ตำแหน่งตึกเป้าหมาย (ตอนเดินหันตามทิศเดินแทน)
	self._unitFacing = {} :: { [string]: Vector3 }
	self._runServiceConnection = nil :: RBXScriptConnection?

	self._isAway = false -- ออกจากบ้านแล้ว: กำลังหา ดูฐาน หรือรบอยู่
	self._raid = nil :: any -- ข้อมูลฐานที่ server ส่งมา; nil = ยังรออยู่
	self._isRaiding = false -- วางทหารตัวแรกแล้ว
	self._macthConnection = nil
	self._noDropShownUntil = 0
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
end

function BattleController:GridCoordsToWorld(startX: number, startZ: number, sizeX: number, sizeZ: number): Vector3
	local x = self._gridOriginX + startX * CONFIG.CELL_SIZE + sizeX * CONFIG.CELL_SIZE / 2
	local z = self._gridOriginZ + startZ * CONFIG.CELL_SIZE + sizeZ * CONFIG.CELL_SIZE / 2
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
	local unitModel = self._UnitController:GetUnit(GameEnum:GetUnitTypeById(unit.UnitEnum), unit.UnitLevel)
	unitModel.Name = unitId
	unitModel.Parent = self._BattleFolder
	self._unitOffsets[unitId] = (offset or Vector3.zero)
		+ Vector3.new(0, if unit.IsFlying then CONFIG.FLY_HEIGHT else 0, 0)
	local worldPos = self:GridCoordsToWorld(position.GridX, position.GridZ, 1, 1) :: Vector3 + self._unitOffsets[unitId]
	-- เลือกเป้าด้วย logic เดียวกับ stepTick เพื่อให้หันถูกตัวตั้งแต่เฟรมแรก ไม่ต้องรอ tick
	local firstTargetId = Simulation.NearestBuilding(unit, self._state.Buildings)
	self._unitFacing[unitId] = if firstTargetId then self:_buildingCenterWorld(firstTargetId) else nil
	unitModel:PivotTo(lookAtFlat(worldPos, self._unitFacing[unitId]) or CFrame.new(worldPos))
	-- ท่าเริ่มต้นตาม state ที่ RegisterUnit ตั้งมา (IDLE) — tick แรกจะสลับเป็น MOVING เอง
	self._UnitController:PlayAnimation(unitModel, unit.state)
	self._unitModels[unitId] = unitModel
	Sounds.play("Deploy")
end

function BattleController:CanDeploy(gridX: number, gridZ: number, unitEnum: number): boolean
	return self._raid ~= nil and Simulation.CanDeploy(self._state, gridX, gridZ, unitEnum)
end

-- ระเบิดเกิดที่พื้นเสมอ ถึงเป้าจะบินอยู่
function BattleController:_drawBlast(center: Vector3, radius: number)
	local ground = Vector3.new(center.X, self._gridSurfaceY, center.Z)
	Effects.ring(self._BattleFolder, ground, radius, CONFIG.BLAST_COLOR, CONFIG.BLAST_TIME)
	Sounds.play("Blast")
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

-- พื้นแดงตรงที่วางทหารไม่ได้ ขึ้นให้เห็นครู่หนึ่ง
function BattleController:FlashNoDropZone()
	if os.clock() < self._noDropShownUntil then
		return
	end
	self._noDropShownUntil = os.clock() + CONFIG.NO_DROP_SECONDS

	local bounds = Simulation.BOUNDS
	for z = bounds.MinZ, bounds.MaxZ do
		local from: number? = nil -- ช่องที่ติดกันในแถวเดียวกันรวมเป็นแผ่นเดียว
		for x = bounds.MinX, bounds.MaxX + 1 do
			local isClosed = x <= bounds.MaxX and not Simulation.CanDeploy(self._state, x, z)
			if isClosed then
				from = from or x
			elseif from then
				Effects.part(self._BattleFolder, {
					Color = Color3.new(1, 0, 0),
					Transparency = 0.7,
					Size = Vector3.new((x - from) * CONFIG.CELL_SIZE, 0.2, CONFIG.CELL_SIZE),
					Position = self:GridCoordsToWorld(from, z, x - from, 1),
				}, CONFIG.NO_DROP_SECONDS)
				from = nil
			end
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
	local target = if event.TargetId then self:_buildingCenterWorld(event.TargetId) else nil
	if not model or not target then
		return
	end
	self._unitStruckAt[event.UnitId] = os.clock()
	if event.IsRanged then
		Effects.shot(self._BattleFolder, model:GetPivot().Position, target)
	end
	if (event.SplashRadius or 0) > 0 then
		self:_drawBlast(target, event.SplashRadius)
	else
		Sounds.play(if event.IsRanged then "Shot" else "Hit")
	end
end

EventHandler[Simulation.EVENT.Building_Attack] = function(self, event: Simulation.SimEvent)
	local center = if event.BuildingId then self:_buildingCenterWorld(event.BuildingId) else nil
	local model = if event.UnitId then self._unitModels[event.UnitId] else nil
	if not center or not model then
		return
	end

	local hitPosition = model:GetPivot().Position
	if self._buildings[event.BuildingId].Category ~= "Trap" then
		Effects.shot(self._BattleFolder, center + Vector3.new(0, CONFIG.SHOT_HEIGHT, 0), hitPosition)
		Sounds.play("Shot")
	end
	if (event.SplashRadius or 0) > 0 then
		self:_drawBlast(hitPosition, event.SplashRadius)
	end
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
	model:Destroy()
	self._buildingModels[buildingId] = nil

	-- ซากอยู่จนจบ raid (_clearBase เก็บ)
	local size = self._buildings[buildingId].Dimensions
	local width, length = size.Width * CONFIG.CELL_SIZE, size.Length * CONFIG.CELL_SIZE
	Effects.part(self._BattleFolder, {
		Color = CONFIG.RUBBLE_COLOR,
		Size = Vector3.new(width * CONFIG.RUBBLE_FILL, 0.4, length * CONFIG.RUBBLE_FILL),
		Position = center,
	}, Simulation.MATCH_TICKS * CONFIG.INTERVAL + CONFIG.REPLAY_END_PAUSE)
	Effects.burst(self._BattleFolder, center, width, CONFIG.RUBBLE_COLOR)
	Sounds.play("Collapse")
end

EventHandler[Simulation.EVENT.Unit_Died] = function(self, event: Simulation.SimEvent)
	local unitId = event.UnitId
	if not unitId then
		return
	end

	local model = self._unitModels[unitId]
	if model then
		-- ตัดออกจาก _unitModels ทันที เพื่อไม่ให้ MatchEnd มา recycle ซ้ำระหว่างรอท่าตายจบ
		self._unitModels[unitId] = nil

		local deathTrack = self._UnitController:PlayAnimation(model, Simulation.UNIT_STATE.DIED)
		if deathTrack then
			task.delay(deathTrack.Length, function()
				self._UnitController:RecycleUnit(model)
			end)
		else
			-- ไม่มีท่าตายให้เล่น (ยังไม่ได้ใส่ id ใน UnitConfig) — คืน pool เลย
			Effects.puff(self._BattleFolder, model:GetPivot().Position)
			self._UnitController:RecycleUnit(model)
		end
		self:_drawHealth(unitId, nil, 0, 0)
		Sounds.play("Died")
	end
	self._unitStruckAt[unitId] = nil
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
				local motion = self._UnitController:Motion(
					model,
					if isWalking then alpha else nil,
					os.clock() - (self._unitStruckAt[unitId] or 0)
				)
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
	for _, event in events do
		local handler = EventHandler[event.Type]
		if handler then
			handler(self, event)
		else
			warn("[BattleController] No handler for event type: " .. event.Type)
		end
	end

	for index = self._spellsDrawn + 1, #self._state.Spells do
		local spell = self._state.Spells[index]
		local center = self:GridCoordsToWorld(spell.Position.GridX, spell.Position.GridZ, 1, 1)
		local seconds = math.max(spell.Duration / Simulation.TICKS_PER_SECOND, CONFIG.BLAST_TIME)
		local color = CONFIG.SPELL_COLORS[GameEnum:GetUnitTypeById(spell.UnitEnum)]
		Effects.ring(self._BattleFolder, center, spell.Radius, color, seconds)
		if spell.Damage > 0 then
			Effects.shot(self._BattleFolder, center + Vector3.new(0, CONFIG.SKY_HEIGHT, 0), center)
		end
		Sounds.play("Spell")
	end
	self._spellsDrawn = #self._state.Spells

	for _, building in self._state.Buildings do
		local buildingId = building.BuildingId
		self:_drawHealth(buildingId, self._buildingModels[buildingId], building.Hp, building.MaxHp)
	end

	--@Unit Loop
	for _, unit in self._state.Units do
		local unitId = unit.UnitId
		if not unitId then
			warn("[BattleController] Unit has no UnitId, skipping")
			continue
		end
		if unit.Hp <= 0 then
			continue
		end

		-- ดูย้อนหลัง: runMathc เป็นคนวางทหาร โมเดลเพิ่งมาสร้างตรงนี้
		if not self._unitModels[unitId] then
			self:_createUnitModel(unit)
		end

		-- สลับอนิเมชันตาม state — สั่งทุก tick ได้ PlayAnimation กันการเล่นซ้ำให้เองแล้ว
		-- (unit.state ใช้เลขชุดเดียวกับ key ใน UnitConfig.AnimationId)
		local unitModel = self._unitModels[unitId]
		if unitModel then
			self._UnitController:PlayAnimation(unitModel, unit.state)
		end
		self:_drawHealth(unitId, unitModel, unit.Hp, unit.MaxHp)

		local unitTargetId = unit.TargetId

		if unitTargetId then
			self._unitFacing[unitId] = self:_buildingCenterWorld(unitTargetId) or self._unitFacing[unitId]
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
				Dir = Vector3.new(delta.X, 0, delta.Z),
				StartTime = os.clock(),
				Duration = if (10 / unit.WalkSpeed) * CONFIG.INTERVAL == 0
					then CONFIG.INTERVAL
					else (10 / unit.WalkSpeed) * CONFIG.INTERVAL,
				IsMoving = false,
			}
		end
		self._unitVisuals[unitId].IsMoving = unit.state == Simulation.UNIT_STATE.MOVING
	end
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
	self._unitStruckAt = {}
	self._spellsDrawn = 0

	if self._runServiceConnection then
		self._runServiceConnection:Disconnect()
		self._runServiceConnection = nil
	end
	for _, model in self._unitModels do
		self._UnitController:RecycleUnit(model)
	end
	self._unitModels = {}
	-- ตึก ซาก หลอดเลือด และวงเวทมนตร์ที่ยังไม่หมดเวลา
	if self._BattleFolder then
		self._BattleFolder:ClearAllChildren()
	end
	self._buildingModels = {}
	self._healthBars = {}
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
function BattleController:_watch(replay: any)
	self:_leaveHome()
	self:_showBase({
		Buildings = replay.Buildings,
		MapSkin = self._PlayerDataController:Get("MapSkin"),
		Troops = {},
		Replay = replay,
	})
	self._state.TroopsLeft = replay.TroopCount
	self:StartRiding()
end

-- เอาฐานคู่ต่อสู้ขึ้นจอและเข้าการจำลอง
function BattleController:_showBase(data: any)
	self._raid = data
	local buildings = data.Buildings

	local buildingStates: { Simulation.BuildingState } = {}
	for buildingId, buildingdata in buildings do
		local building = Simulation.RegisterBuilding(
			buildingId,
			buildingdata[CONFIG.KEYSTORE["Gridx"]],
			buildingdata[CONFIG.KEYSTORE["Gridz"]],
			buildingdata[CONFIG.KEYSTORE["BuildingEnum"]],
			buildingdata[CONFIG.KEYSTORE["BuildingLevel"]],
			buildingdata[CONFIG.KEYSTORE["EndTime"]],
			buildingdata[CONFIG.KEYSTORE["LastCollectedTime"]]
		)
		if not building then
			warn("[BattleController] Failed to register building with ID: " .. buildingId)
			continue
		end

		self._buildings[buildingId] = building
		table.insert(buildingStates, building)
	end
	self._state = Simulation.NewState(buildingStates)

	-- sim ครบแล้วค่อยสร้างโมเดล: โมเดลหาย 1 หลังต้องไม่ทำให้ตึกที่เหลือหายจากการรบ
	for _, building in buildingStates do
		-- คนบุกไม่เห็นกับดัก; ไม่มี Target = เจ้าของฐานกำลังดูย้อนหลัง
		if building.Category == "Trap" and data.Target then
			continue
		end
		local model = self._BuildingController:CreateModel(buildings[building.BuildingId])
		if model then
			model.Name = building.BuildingId
			model.Parent = self._BattleFolder
			self._buildingModels[building.BuildingId] = model
		end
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
			self:_watch(data.Replay)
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

	EventBus:On(Events.LOCAL_TOGGLE_UI, function(targetWindow)
		if targetWindow == "Test_Raid" then
			-- ไม่มีทหาร: TroopTrainingVisualize เปิดหน้าฝึกให้แทน
			local troops = self._PlayerDataController:Get("Troops") or {}
			if not next(Army.CountReady(troops, workspace:GetServerTimeNow())) then
				return
			end
			if not self._isAway then
				self:Next()
			end
		end
	end)
end

return BattleController.new()
