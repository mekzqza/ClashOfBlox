--!strict
-- [[
-- ภาพโดยรวมของ เกมในช่วงเวลาหนึ่ง
-- ทหารแต่ละตัวอยู่ตำแหน่งไหน, เลือดเท่าไหร่, กำลังตีใคร
-- ตึกแต่ละหลังเลือดเหลือเท่าไหร่
-- ]]
--[[
    @ TODO:
    -- เปลี่ยน Vector type เป็น GridPosition เพื่อให้ deterministic
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local BuildingConfig = require(ReplicatedStorage.Shared.BuildingConfig)
local UnitConfig = require(ReplicatedStorage.Shared.UnitConfig)
local GameEnum = require(ReplicatedStorage.Shared.GameEnum)
local Pathfinding = require(ReplicatedStorage.Shared.Pathfinding)

export type GridPosition = {
	GridX: number,
	GridZ: number,
}

export type BuildingState = {
	BuildingId: string,
	Position: GridPosition,
	BuildingEnum: number,
	BuildingLevel: number,
	EndTime: number,
	LastCollectedTime: number,

	MaxHp: number,
	Hp: number,

	Dimensions: { Width: number, Length: number },

	-- ป้อมยิง (ตึกที่ยิงไม่ได้ Damage = 0)
	Damage: number,
	Range: number,
	AttackCooldown: number,
	CooldownLeft: number,
	TargetId: string?,
}

export type UnitState = {
	UnitId: string,
	UnitEnum: number,
	UnitLevel: number,
	MaxHp: number,
	Hp: number,
	Damage: number,
	WalkSpeed: number,
	Range: number, -- ระยะตี (ช่อง); ประชิด = 1, ยิงไกล = มากกว่า
	AttackCooldown: number, -- กี่ tick ต่อการตี 1 ครั้ง (fire rate)
	CooldownLeft: number, -- runtime: นับถอยหลังถึงยิงครั้งถัดไป
	Position: GridPosition,

	-- 1-10 เพื่อสะสมกำลังในการเดิน ถึง10 ให้เดิน 1 ช่อง (ถ้า WalkSpeed=1) → deterministic
	MoveProgress: number,
	state: number, -- Simulation.UNIT_STATE

	TargetId: string?,
}

export type SpellState = {
	SpellId: string,
	Duration: number,

	Position: GridPosition,
	Radius: number,
}

export type State = {
	Tick: number,
	Units: { UnitState },
	Buildings: { BuildingState },
	Spells: { SpellState },
	-- ทหารที่ยังไม่ได้วาง; nil = ไม่รู้ (เช่นวางผ่านคำสั่ง debug) → ไม่ตัดสินแพ้จากทหารหมด
	TroopsLeft: number?,
	Occupied: Pathfinding.Occupied, -- ช่องที่ตึกยังไม่พังยืนอยู่
	FlowFields: { [string]: Pathfinding.FlowField }, -- cache ต่อ BuildingId, ทิ้งทั้งหมดเมื่อมีตึกพัง
}

export type EndReason = "AllDestroyed" | "NoTroops" | "TimeUp" | "GiveUp"

export type Result = {
	Reason: EndReason,
	DestroyedPercent: number, -- 0-100
	Stars: number, -- 0-3
	Destroyed: { string }, -- BuildingId ของตึกที่พัง
}

-- วางทหาร 1 ตัว "หลัง" Tick นั้นจบ (0 = ก่อนเริ่ม)
export type Deployment = {
	Tick: number,
	UnitEnum: number,
	UnitLevel: number,
	Position: GridPosition,
}

export type SimEvent = {
	Type: number, --State Enum
	UnitId: string?,
	TargetId: string?,
	BuildingId: string?,
	Damage: number?,
}

local Simulation = {}

-- source of truth ทั้ง sim และฝั่ง visual — อย่าคัดลอกไปไว้ที่อื่น
Simulation.UNIT_STATE = {
	IDLE = 1,
	MOVING = 2,
	ATTACKING = 3,
	DIED = 4,
}

Simulation.EVENT = {
	Unit_Attack = 1,
	Building_Destroyed = 2,
	Unit_Died = 3,
	Building_Attack = 4, -- BuildingId ยิงใส่ UnitId
}

-- บวกหนึ่งทุกครั้งที่กติกาหรือตัวเลขของทหารและตึกเปลี่ยน: การรบเก่าเล่นซ้ำแล้วจะไม่เหมือนเดิม
-- (ลืมบวก = tests/Simulation.test.luau ฟ้อง)
Simulation.VERSION = 1

Simulation.TICKS_PER_SECOND = 10
Simulation.MATCH_TICKS = 1200 -- 2 นาที

-- ขอบสนามที่ unit เดินได้ (ช่อง)
local BOUNDS: Pathfinding.Bounds = { MinX = 0, MaxX = 50, MinZ = 0, MaxZ = 50 }
local HALF_DESTROYED = 50 -- เปอร์เซ็นต์ที่ได้ดาวแรก
local NEXUS_ENUM = GameEnum:GetBuildingTypeIdByName("Nexus")

function Simulation.RegisterBuilding(
	buildingId: string,
	gridx: number,
	gridz: number,
	buildingEnum: number,
	buildingLevel: number,
	endTime: number,
	lastCollectedTime: number
): BuildingState?
	-- กำลังสร้างครั้งแรก (level 0) แข็งแรงเท่า level 1; กำลังสร้างหรืออัปเกรด = ยิงไม่ได้
	local buildingData = BuildingConfig:GetBuildingDataByEnum(buildingEnum, math.max(buildingLevel, 1))
	if not buildingData then
		warn("Building data not found for buildingEnum: " .. buildingEnum .. ", level: " .. buildingLevel)
		return nil
	end
	local dimensions = BuildingConfig:GetBuildingDimensionByEnum(buildingEnum)
	if not dimensions then
		warn("Building dimensions not found for buildingEnum: " .. buildingEnum)
		return nil
	end

	return {
		BuildingId = buildingId,
		Position = {
			GridX = gridx,
			GridZ = gridz,
		},
		BuildingEnum = buildingEnum,
		BuildingLevel = buildingLevel,
		EndTime = endTime,
		LastCollectedTime = lastCollectedTime,

		MaxHp = buildingData.MaxHp,
		Hp = buildingData.MaxHp,

		Dimensions = {
			Width = dimensions.Width,
			Length = dimensions.Length,
		},

		Damage = if (endTime or 0) == 0 then buildingData.Damage or 0 else 0,
		Range = buildingData.FireRange or 0,
		AttackCooldown = buildingData.AttackCooldown or 0,
		CooldownLeft = 0,
	}
end
function Simulation.RegisterUnit(
	unitId: string,
	unitEnum: number,
	unitLevel: number,
	position: GridPosition
): UnitState?
	local unitData = UnitConfig:GetUnitLevelDataByEnum(unitEnum, unitLevel)
	if not unitData then
		warn("[Simulation] Unit data not found for unitId: " .. unitId)
		return nil
	end
	return {
		UnitId = unitId,
		UnitEnum = unitEnum,
		UnitLevel = unitLevel,
		MaxHp = unitData.MaxHp,
		Hp = unitData.MaxHp,
		Damage = unitData.Damage,
		WalkSpeed = unitData.WalkSpeed,
		MoveProgress = 0,
		state = Simulation.UNIT_STATE.IDLE,
		Range = unitData.Range,
		AttackCooldown = unitData.AttackCooldown,
		CooldownLeft = 0,
		Position = position,
	}
end

local function footprint(building: BuildingState): { GridPosition }
	local cells: { GridPosition } = {}
	for x = 0, building.Dimensions.Width - 1 do
		for z = 0, building.Dimensions.Length - 1 do
			table.insert(cells, { GridX = building.Position.GridX + x, GridZ = building.Position.GridZ + z })
		end
	end
	return cells
end

local function occupiedCells(buildings: { BuildingState }): Pathfinding.Occupied
	local occupied: Pathfinding.Occupied = {}
	for _, building in buildings do
		if building.Hp > 0 then
			for _, cell in footprint(building) do
				occupied[Pathfinding.key(cell.GridX, cell.GridZ)] = true
			end
		end
	end
	return occupied
end

-- ลำดับตึกตัดสินว่าใครโดนก่อนเมื่อระยะเท่ากัน แต่ลำดับจาก pairs ต่างกันได้ทุกเครื่อง → เรียงตาม id เสมอ
function Simulation.NewState(buildings: { BuildingState }): State
	table.sort(buildings, function(a, b)
		return a.BuildingId < b.BuildingId
	end)
	return {
		Tick = 0,
		Units = {},
		Buildings = buildings,
		Spells = {},
		Occupied = occupiedCells(buildings),
		FlowFields = {},
	}
end

-- วางได้เฉพาะช่องที่เดินต่อได้จริง ไม่งั้นทหารจะติดอยู่กับที่จนหมดเวลา
function Simulation.CanDeploy(state: State, gridX: number, gridZ: number): boolean
	return gridX >= BOUNDS.MinX
		and gridX <= BOUNDS.MaxX
		and gridZ >= BOUNDS.MinZ
		and gridZ <= BOUNDS.MaxZ
		and not state.Occupied[Pathfinding.key(gridX, gridZ)]
end

-- id มาจากลำดับการวาง (state.Units ไม่เคยถูกลบออก) → วางลำดับเดิมได้ id เดิม
function Simulation.DeployUnit(state: State, unitEnum: number, unitLevel: number, position: GridPosition): UnitState?
	local unit = Simulation.RegisterUnit(`Unit_{#state.Units + 1}`, unitEnum, unitLevel, position)
	if unit then
		table.insert(state.Units, unit)
	end
	return unit
end

-- ระยะกำลังสองถึงจุดที่ใกล้สุดบน footprint ของตึก
-- (clamp พิกัดเข้ากรอบตึก → ได้ระยะถึงขอบด้านใกล้สุด, integer ล้วน ไม่ sqrt → deterministic)
local function distanceSqToBuilding(pos: GridPosition, building: BuildingState): number
	local nearestX =
		math.clamp(pos.GridX, building.Position.GridX, building.Position.GridX + building.Dimensions.Width - 1)
	local nearestZ =
		math.clamp(pos.GridZ, building.Position.GridZ, building.Position.GridZ + building.Dimensions.Length - 1)
	local dx = pos.GridX - nearestX
	local dz = pos.GridZ - nearestZ
	return dx * dx + dz * dz
end

local function findBuilding(buildings: { BuildingState }, id: string): BuildingState?
	for _, b in buildings do
		if b.BuildingId == id then
			return b
		end
	end
	return nil
end

local function nearestBuilding(unit: UnitState, buildings: { BuildingState }): string?
	local bestId: string? = nil
	local bestDist = math.huge
	for _, b in buildings do
		if b.Hp > 0 then
			local d = distanceSqToBuilding(unit.Position, b)
			if d < bestDist then
				bestDist = d
				bestId = b.BuildingId
			end
		end
	end
	return bestId
end

local function findUnit(units: { UnitState }, id: string): UnitState?
	for _, u in units do
		if u.UnitId == id then
			return u
		end
	end
	return nil
end

local function canHit(building: BuildingState, unit: UnitState): boolean
	return unit.Hp > 0 and distanceSqToBuilding(unit.Position, building) <= building.Range * building.Range
end

-- strict < : ระยะเท่ากัน ตัวที่วางก่อนโดนก่อน → deterministic
local function nearestUnitInRange(building: BuildingState, units: { UnitState }): UnitState?
	local best: UnitState? = nil
	local bestDist = math.huge
	for _, u in units do
		if canHit(building, u) then
			local d = distanceSqToBuilding(u.Position, building)
			if d < bestDist then
				bestDist = d
				best = u
			end
		end
	end
	return best
end

-- ป้อมยิงหลังทหารขยับเสร็จ ล็อกเป้าเดิมจนตายหรือหลุดระยะ
-- Hp ที่หมดตรงนี้จะกลายเป็น Unit_Died ตอนต้น tick ถัดไป (ที่เดียวกับดาเมจทุกแหล่ง)
local function stepDefenses(state: State, stateEvents: { SimEvent })
	for _, building in state.Buildings do
		if building.Hp <= 0 or building.Damage <= 0 then
			continue
		end
		building.CooldownLeft = math.max(0, building.CooldownLeft - 1)

		local target = if building.TargetId then findUnit(state.Units, building.TargetId) else nil
		if not target or not canHit(building, target) then
			target = nearestUnitInRange(building, state.Units)
			building.TargetId = if target then target.UnitId else nil
		end

		if target and building.CooldownLeft <= 0 then
			target.Hp = math.max(0, target.Hp - building.Damage)
			building.CooldownLeft = building.AttackCooldown
			table.insert(stateEvents, {
				Type = Simulation.EVENT.Building_Attack,
				BuildingId = building.BuildingId,
				UnitId = target.UnitId,
				Damage = building.Damage,
			})
		end
	end
end

-- เปิดให้ฝั่ง visual เรียกตอน spawn เพื่อหันหน้าเข้าเป้าหมายได้ทันที ไม่ต้องรอ tick แรก
-- (ใช้ logic เดียวกับที่ stepTick เลือกเป้า จะได้ไม่หันคนละตัวกับที่ยูนิตจะเดินไปจริง)
Simulation.NearestBuilding = nearestBuilding

local function flowTo(state: State, building: BuildingState): Pathfinding.FlowField
	local flow = state.FlowFields[building.BuildingId]
	if not flow then
		flow = Pathfinding.buildFlowField(footprint(building), BOUNDS, state.Occupied)
		state.FlowFields[building.BuildingId] = flow
	end
	return flow
end

function Simulation.stepTick(state: State): (State, { SimEvent })
	state.Tick += 1
	local stateEvents: { SimEvent } = {}

	for _, unit in state.Units do
		if unit.state == Simulation.UNIT_STATE.DIED then
			continue
		end
		if unit.Hp <= 0 then
			unit.state = Simulation.UNIT_STATE.DIED
			table.insert(stateEvents, {
				Type = Simulation.EVENT.Unit_Died,
				UnitId = unit.UnitId,
			})
			continue
		end

		local target = if unit.TargetId then findBuilding(state.Buildings, unit.TargetId) else nil
		if not target or target.Hp <= 0 then
			unit.TargetId = nearestBuilding(unit, state.Buildings)
			target = if unit.TargetId then findBuilding(state.Buildings, unit.TargetId) else nil
		end
		if not target then
			-- ตึกพังหมดแล้ว ไม่มีอะไรให้ตี
			unit.state = Simulation.UNIT_STATE.IDLE
			continue
		end

		if distanceSqToBuilding(unit.Position, target) <= unit.Range * unit.Range then
			-- เข้าระยะ → หยุดเดิน แล้วตีตามจังหวะ cooldown
			-- state ต้อง set ที่หัว branch: ยืนจ่อ = ATTACKING ทุก tick ไม่ใช่เฉพาะ tick ที่หมัดลง
			unit.state = Simulation.UNIT_STATE.ATTACKING
			unit.CooldownLeft -= 1
			if unit.CooldownLeft <= 0 then
				table.insert(stateEvents, {
					Type = Simulation.EVENT.Unit_Attack,
					UnitId = unit.UnitId,
					TargetId = target.BuildingId,
					Damage = unit.Damage,
				})
				target.Hp = math.max(0, target.Hp - unit.Damage)
				if target.Hp <= 0 then
					table.insert(stateEvents, {
						Type = Simulation.EVENT.Building_Destroyed,
						BuildingId = target.BuildingId,
					})
					-- ตึกหาย → ทางเดินเปลี่ยน ทหารตัวถัดไปใน tick นี้เห็นทางใหม่ทันที
					state.Occupied = occupiedCells(state.Buildings)
					state.FlowFields = {}
				end
				unit.CooldownLeft = unit.AttackCooldown
			end
		else
			unit.state = Simulation.UNIT_STATE.MOVING
			unit.MoveProgress += unit.WalkSpeed
			if unit.MoveProgress >= 10 then
				unit.MoveProgress -= 10
				local nxt = Pathfinding.nextStep(flowTo(state, target), unit.Position)
				if nxt then
					unit.Position = nxt
				end
			end
		end
	end

	stepDefenses(state, stateEvents)

	return state, stateEvents
end

-- ตึกนี้นับรวมใน % ที่ทำลาย / ดาว / เงื่อนไข "พังหมดฐาน" ไหม
-- (ต้นไม้/หิน/ตอไม้ ไม่นับ ไม่งั้นฟันต้นไม้ก็ได้ดาว)
local function countsForScore(building: BuildingState): boolean
	return BuildingConfig:GetCategoryByEnum(building.BuildingEnum) ~= "Obstacle"
end

local function countDestroyed(state: State): (number, number)
	local destroyed, total = 0, 0
	for _, building in state.Buildings do
		if countsForScore(building) then
			total += 1
			if building.Hp <= 0 then
				destroyed += 1
			end
		end
	end
	return destroyed, total
end

-- nil = ยังสู้กันอยู่ (ยอมแพ้ ผู้เรียกเป็นคนตัดสินเอง)
function Simulation.GetEndReason(state: State): EndReason?
	local destroyed, total = countDestroyed(state)
	if total > 0 and destroyed == total then
		return "AllDestroyed"
	end
	if state.Tick >= Simulation.MATCH_TICKS then
		return "TimeUp"
	end

	if state.TroopsLeft ~= 0 then
		return nil
	end
	for _, unit in state.Units do
		if unit.state ~= Simulation.UNIT_STATE.DIED then
			return nil
		end
	end
	return "NoTroops"
end

-- ดาว: พังครึ่งฐาน +1, Nexus แตก +1, พังหมด = 3
function Simulation.GetResult(state: State, reason: EndReason): Result
	local destroyed, total = countDestroyed(state)
	local percent = if total > 0 then destroyed * 100 // total else 0

	local stars = if percent >= HALF_DESTROYED then 1 else 0
	for _, building in state.Buildings do
		if building.BuildingEnum == NEXUS_ENUM and building.Hp <= 0 then
			stars += 1
			break
		end
	end
	if percent == 100 then
		stars = 3
	end

	local destroyedIds = {}
	for _, building in state.Buildings do
		if building.Hp <= 0 then
			table.insert(destroyedIds, building.BuildingId)
		end
	end

	return { Reason = reason, DestroyedPercent = percent, Stars = stars, Destroyed = destroyedIds }
end

-- loop เรียก stepTick ตั้งแต่เริ่ม จนจบ → ผลการรบ (deployments ต้องเรียงตาม Tick)
-- ผู้เรียกตั้ง state.TroopsLeft = จำนวนทหารทั้งกองทัพมาก่อน
-- ถึง endTick แล้วยังไม่จบเอง = ผู้เล่นกดยอมแพ้ตรงนั้น
-- afterTick ให้ผู้เรียกพักหรือวาดภาพระหว่าง tick ได้ (sim เองไม่ yield)
function Simulation.runMathc(
	state: State,
	deployments: { Deployment },
	endTick: number,
	afterTick: ((events: { SimEvent }) -> ())?
): Result
	local nextDeploy = 1
	while true do
		while nextDeploy <= #deployments and deployments[nextDeploy].Tick <= state.Tick do
			local deploy = deployments[nextDeploy]
			nextDeploy += 1
			-- วางผิดช่อง = เสียทหารตัวนั้นไปเฉยๆ ไม่ล้มทั้งแมตช์
			if Simulation.CanDeploy(state, deploy.Position.GridX, deploy.Position.GridZ) then
				Simulation.DeployUnit(state, deploy.UnitEnum, deploy.UnitLevel, deploy.Position)
			end
			if state.TroopsLeft then
				state.TroopsLeft -= 1
			end
		end

		if state.Tick >= endTick then
			return Simulation.GetResult(state, "GiveUp")
		end
		local _, events = Simulation.stepTick(state)
		if afterTick then
			afterTick(events)
		end
		local reason: EndReason? = Simulation.GetEndReason(state)
		if reason then
			return Simulation.GetResult(state, reason)
		end
	end
end

return Simulation
