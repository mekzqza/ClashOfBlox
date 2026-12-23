--!strict

--[[
    -- เก็บ current vision ของผู้เล่นที่กำจะถูกโจมตี
    -- ถ้ากดอะรก็ตาม จะเข้าสู่ Battlemode เพื่อจัดการ Simulation ของการโจมตี

]]
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Debris = game:GetService("Debris")

local Events = require(ReplicatedStorage.Shared.Events)
local EventBus = require(ReplicatedStorage.SystemsShared.EventBus)
local Simulation = require(ReplicatedStorage.Shared.Simulation)
local GameEnum = require(ReplicatedStorage.Shared.GameEnum)
local Army = require(ReplicatedStorage.Shared.Army)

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
	TURN_SPEED = 10, -- ยิ่งมากยิ่งเลี้ยวไว (หน่วยเป็น 1/วินาที) ปรับด้วยตาได้เลย

	-- เส้นกระสุนป้อม
	SHOT_HEIGHT = 6, --stud เหนือพื้นตรงกลางป้อม
	SHOT_TIME = 0.1, -- วินาที
	SHOT_THICKNESS = 0.3, --stud
	SHOT_COLOR = Color3.fromRGB(120, 200, 255),

	CREATE_BUILDING_TEMPLATE = "CreatingBuilding",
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

	-- Dir = ทิศเดินของช่วงนี้ คำนวณตอนสร้าง entry (10Hz) ไม่ใช่ทุกเฟรม
	self._unitVisuals = {} :: {
		[string]: { Prev: Vector3, Current: Vector3, Dir: Vector3, StartTime: number, Duration: number },
	}
	-- ระยะเยื้องจากกลาง cell ตอนวาง unit ครั้งแรก (visual เท่านั้น — simulation อยู่บน grid ล้วน)
	self._unitOffsets = {} :: { [string]: Vector3 }
	-- จุดที่ unit หันหน้าเข้าหาตอนยืนนิ่ง = ตำแหน่งตึกเป้าหมาย (ตอนเดินหันตามทิศเดินแทน)
	self._unitFacing = {} :: { [string]: Vector3 }
	self._runServiceConnection = nil :: RBXScriptConnection?

	self._isFindingRaid = false
	self._isRaidStarted = false
	self._isRaiding = false
	self._macthConnection = nil
	self._matchStartTime = 0 :: number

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
	if not unit then
		warn("[BattleController] Failed to deploy unit enum: " .. unitEnum)
		return
	end
	local unitId = unit.UnitId
	EventBus:Emit(Events.C2S_DEPLOY_TROOP, {
		UnitEnum = unitEnum,
		Gridx = position.GridX,
		Gridz = position.GridZ,
		Tick = self._state.Tick,
	})

	local unitModel = self._UnitController:GetUnit(GameEnum:GetUnitTypeById(unitEnum), unitLevel)
	if not unitModel then
		warn("[BattleController] Failed to create unit model for unitId: " .. unitId)
		return
	end
	unitModel.Name = unitId
	unitModel.Parent = self._BattleFolder
	self._unitOffsets[unitId] = offset or Vector3.zero
	local worldPos = self:GridCoordsToWorld(position.GridX, position.GridZ, 1, 1) :: Vector3 + self._unitOffsets[unitId]
	-- เลือกเป้าด้วย logic เดียวกับ stepTick เพื่อให้หันถูกตัวตั้งแต่เฟรมแรก ไม่ต้องรอ tick
	local firstTargetId = Simulation.NearestBuilding(unit, self._state.Buildings)
	self._unitFacing[unitId] = if firstTargetId then self:_buildingCenterWorld(firstTargetId) else nil
	unitModel:PivotTo(lookAtFlat(worldPos, self._unitFacing[unitId]) or CFrame.new(worldPos))
	-- ท่าเริ่มต้นตาม state ที่ RegisterUnit ตั้งมา (IDLE) — tick แรกจะสลับเป็น MOVING เอง
	self._UnitController:PlayAnimation(unitModel, unit.state)
	self._unitModels[unitId] = unitModel
end

function BattleController:CanDeploy(gridX: number, gridZ: number): boolean
	return Simulation.CanDeploy(self._state, gridX, gridZ)
end

EventHandler[Simulation.EVENT.Unit_Attack] = function(self, event: Simulation.SimEvent)
	-- @TODO [ANIM] อนิเมชันตี — ปกติ state ATTACKING จาก tick loop จะสลับ track ให้อยู่แล้ว
	--   event นี้ยิงทุกครั้งที่ "ตีโดน" จริง ใช้กับสิ่งที่ต้องตรงจังหวะดาเมจแทน:
	--   effect ฟันโดน, เสียงกระแทก, เด้งเลขดาเมจ, อัปเดตหลอดเลือดตึก
	--   ถ้าอยากให้ท่าตีเล่นจบครบรอบ ให้เล่นแบบ Looped = false ที่นี่แล้วปล่อยกลับ IDLE เอง
end

EventHandler[Simulation.EVENT.Building_Attack] = function(self, event: Simulation.SimEvent)
	local center = if event.BuildingId then self:_buildingCenterWorld(event.BuildingId) else nil
	local model = if event.UnitId then self._unitModels[event.UnitId] else nil
	if not center or not model then
		return
	end

	local from = center + Vector3.new(0, CONFIG.SHOT_HEIGHT, 0)
	local to = model:GetPivot().Position
	local length = (to - from).Magnitude

	local shot = Instance.new("Part")
	shot.Anchored = true
	shot.CanCollide = false
	shot.CanTouch = false
	shot.CanQuery = false
	shot.CastShadow = false
	shot.Material = Enum.Material.Neon
	shot.Color = CONFIG.SHOT_COLOR
	shot.Size = Vector3.new(CONFIG.SHOT_THICKNESS, CONFIG.SHOT_THICKNESS, length)
	shot.CFrame = CFrame.lookAt(from, to) * CFrame.new(0, 0, -length / 2)
	shot.Parent = self._BattleFolder
	Debris:AddItem(shot, CONFIG.SHOT_TIME)
end

EventHandler[Simulation.EVENT.Building_Destroyed] = function(self, event: Simulation.SimEvent)
	local buildingId = event.BuildingId
	if not buildingId then
		return
	end

	-- @TODO play building destroyed animation แล้วค่อยลบ model
	local model = self._buildingModels[buildingId]
	if model then
		model:Destroy()
		self._buildingModels[buildingId] = nil
	end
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
			self._UnitController:RecycleUnit(model)
		end
	end
	self._unitVisuals[unitId] = nil
	self._unitOffsets[unitId] = nil
	self._unitFacing[unitId] = nil
end

function BattleController:StartRiding()
	EventBus:Emit(Events.LOCAL_MODE_CHANGED, "Raid")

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
				local desired = if visual.Dir.Magnitude > 0.01
					then CFrame.lookAt(interpolatedPos, interpolatedPos + visual.Dir)
					else lookAtFlat(interpolatedPos, self._unitFacing[unitId])

				local rotation: CFrame = (model :: Model):GetPivot().Rotation
				if desired then
					rotation = rotation:Lerp(desired.Rotation, turnAlpha)
				end
				model:PivotTo(rotation + interpolatedPos)
			end
		end
	end)

	self._macthConnection = task.spawn(function()
		local endReason: Simulation.EndReason? = nil
		local nextTickAt = os.clock()
		while not endReason do
			-- นับจากเวลาที่ควรเป็น ไม่ใช่รอทีละ 0.1: task.wait เกินทุกครั้ง สะสม 200 tick จะช้าไปหลายวินาที
			nextTickAt += CONFIG.INTERVAL
			task.wait(math.max(0, nextTickAt - os.clock()))

			local _, stateEvents = Simulation.stepTick(self._state)

			for _, event in stateEvents do
				local handler = EventHandler[event.Type]
				if handler then
					handler(self, event)
				else
					warn("[BattleController] No handler for event type: " .. event.Type)
				end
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

				-- สลับอนิเมชันตาม state — สั่งทุก tick ได้ PlayAnimation กันการเล่นซ้ำให้เองแล้ว
				-- (unit.state ใช้เลขชุดเดียวกับ key ใน UnitConfig.AnimationId)
				local unitModel = self._unitModels[unitId]
				if unitModel then
					self._UnitController:PlayAnimation(unitModel, unit.state)
				end

				local unitTargetId = unit.TargetId

				if unitTargetId then
					self._unitFacing[unitId] = self:_buildingCenterWorld(unitTargetId) or self._unitFacing[unitId]
				end

				local currentWorld = self:GridCoordsToWorld(
						unit.Position.GridX,
						unit.Position.GridZ,
						1,
						1
					) :: Vector3 + (self._unitOffsets[unitId] or Vector3.zero)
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
					}
				end
			end

			endReason = Simulation.GetEndReason(self._state)
		end
		warn(`[BattleController] Match ended after {self._state.Tick} ticks`)
		self:MatchEnd(endReason)
	end)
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

	EventBus:Emit(Events.C2S_RAID_ENDED, { Tick = self._state.Tick })

	self._isFindingRaid = false
	self._isRaiding = false
	self._isRaidStarted = false

	if self._macthConnection then
		self._macthConnection = nil
	end
	self._state = Simulation.NewState({})
	self._buildings = {}
	self._unitVisuals = {}
	self._unitOffsets = {}
	self._unitFacing = {}

	if self._runServiceConnection then
		self._runServiceConnection:Disconnect()
		self._runServiceConnection = nil
	end

	-- ในอนาคตจะทำ unit polling
	if self._unitModels then
		for _, model in self._unitModels do
			if model and model.Parent then
				self._UnitController:RecycleUnit(model)
			end
		end
		self._unitModels = {}
	end

	if self._buildingModels then
		for _, model in self._buildingModels do
			if model and model.Parent then
				model:Destroy()
				warn("[BattleController] Destroying building model: " .. model.Name)
			end
		end
		self._buildingModels = {}
	end

	self._matchStartTime = 0
	EventBus:Emit(Events.LOCAL_RAID_ENDED, result)
	EventBus:Emit(Events.LOCAL_MODE_CHANGED, "OwnHome")
end

function BattleController:Init()
	if not self._UnitController then
		warn("[BattleController] UnitController dependency not set")
		return
	end
end

function BattleController:Start()
	EventBus:On(Events.LOCAL_FOUND_RAID_TARGET, function(data)
		if not data then
			warn("[BattleController] No player data received (timeout)")
			return
		end

		local Mapskin = data.MapSkin
		if not Mapskin then
			warn("[BattleController] No map skin data found for player")
			return
		end

		local buildings = data.Buildings
		if not buildings then
			warn("[BattleController] No building data found for player")
			return
		end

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
			local size = building.Dimensions
			local buildPosion =
				self:GridCoordsToWorld(building.Position.GridX, building.Position.GridZ, size.Width, size.Length)
			local buildingType = GameEnum:GetBuildingTypeById(building.BuildingEnum)
			local model = self._BuildingController:_createBuilding(buildingType, buildPosion, building.BuildingLevel)
			if not model then
				continue
			end
			local footprint = self._BuildingController:_createFootPrints(buildPosion, size.Width * size.Length)
			footprint.Parent = model
			model.Parent = self._BattleFolder
			self._buildingModels[building.BuildingId] = model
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
			-- ปุ่มยังกดได้ตอนดูฐานอยู่ กดซ้ำแล้วฐานตัวเองจะถูกยกซ่อนสองรอบแต่ลงมารอบเดียว
			if self._isFindingRaid then
				return
			end
			-- ไม่มีทหาร: TroopTrainingVisualize เปิดหน้าฝึกให้แทน
			local troops = self._PlayerDataController:Get("Troops") or {}
			if not next(Army.CountReady(troops, workspace:GetServerTimeNow())) then
				return
			end
			self._isFindingRaid = true
			EventBus:Emit(Events.C2S_REQUEST_FINDING_RAID)
		end
	end)
end

return BattleController.new()
