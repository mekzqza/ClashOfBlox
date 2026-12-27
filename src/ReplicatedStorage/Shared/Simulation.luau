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
local ItemConfig = require(ReplicatedStorage.Shared.ItemConfig)
local Kit = require(ReplicatedStorage.Shared.Kit)
local SkillConfig = require(ReplicatedStorage.Shared.SkillConfig)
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
	Category: BuildingConfig.Category?,
	EndTime: number,
	LastCollectedTime: number,

	MaxHp: number,
	Hp: number,

	Dimensions: { Width: number, Length: number },

	-- ป้อมยิง (ตึกที่ยิงไม่ได้ Damage = 0)
	Damage: number,
	Range: number,
	MinRange: number,
	SplashRadius: number,
	Targets: string?, -- "Ground" | "Air"; nil = ทั้งคู่
	AttackCooldown: number,
	CooldownLeft: number,
	TargetId: string?,
	HeatUp: number,
	Heat: number, -- % ที่แรงขึ้นแล้วจากการยิงเป้านี้ซ้ำ
	Push: number,
	IsFrozen: boolean, -- อยู่ในวงของสกิลที่แช่แข็ง: ยิงไม่ได้
}

export type UnitState = {
	UnitId: string,
	UnitEnum: number,
	UnitLevel: number,
	MaxHp: number,
	Hp: number,
	Damage: number,
	WalkSpeed: number,
	SpeedBonus: number, -- % จากไอเทม
	Range: number, -- ระยะตี (ช่อง); ประชิด = 1, ยิงไกล = มากกว่า
	AttackCooldown: number, -- กี่ tick ต่อการตี 1 ครั้ง (fire rate)
	HasteBonus: number, -- % จากไอเทม
	CooldownLeft: number, -- runtime: ลด tick ละ 100 + HasteBonus ถึงศูนย์เมื่อไหร่ตีได้ เศษที่เกินทบไปครั้งถัดไป
	Prefers: BuildingConfig.Category?, -- นิสัย ดู UnitConfig
	PreferredDamage: number,
	SplashRadius: number,
	DiesOnAttack: boolean,
	IsFlying: boolean,
	Boost: number, -- % จากเวทมนตร์ที่ยืนอยู่ในวงตอนนี้
	IsShielded: boolean, -- ยืนอยู่ในวงของสกิลที่กันดาเมจ
	Position: GridPosition,
	Post: GridPosition?, -- ฮีโร่ที่เฝ้าฐาน: จุดที่ยืนรอ; nil = คนบุก
	Summons: UnitConfig.Summons?,
	SummonLeft: number, -- กี่ tick ถึงเรียกครั้งถัดไป
	SummonedBy: string?, -- UnitId ของคนเรียก; nil = ผู้เล่นวางเอง

	-- สะสมกำลังในการเดิน tick ละ Simulation.Pace ครบ Simulation.STEP ให้เดิน 1 ช่อง → deterministic
	MoveProgress: number,
	state: number, -- Simulation.UNIT_STATE

	TargetId: string?, -- BuildingId หรือ UnitId ของฝั่งตรงข้าม
}

export type Guard = { UnitEnum: number, UnitLevel: number, Bonus: ItemConfig.Bonus? }

export type SpellState = {
	SpellId: string,
	UnitEnum: number, -- เวทมนตร์ชนิดไหน หรือฮีโร่ตัวไหนใช้สกิล
	Skill: string?, -- ชื่อสกิล; nil = เวทมนตร์ที่ฝึกมา
	Duration: number, -- tick ที่เหลือ

	Position: GridPosition,
	Radius: number,

	Damage: number, -- ใส่ตึกทุกหลังในวง
	Heal: number, -- HP ต่อวินาทีของทหารในวง
	Boost: number, -- % ที่เพิ่มให้ดาเมจและความเร็วของทหารในวง
	Shield: boolean, -- ทหารในวงไม่เจ็บ
	Freeze: boolean, -- ป้อมในวงไม่ยิง
}

export type State = {
	Tick: number,
	Units: { UnitState }, -- คนบุก
	Guards: { UnitState }, -- ฮีโร่ที่เฝ้าฐาน ไม่นับเป็นดาว และตึกกับเวทมนตร์ไม่มีผลกับมัน
	Buildings: { BuildingState },
	Spells: { SpellState },
	Kits: Kit.Kits, -- ไอเทมและสกิลของคนบุก
	-- ทหารที่ยังไม่ได้วาง; nil = ไม่รู้ (เช่นวางผ่านคำสั่ง debug) → ไม่ตัดสินแพ้จากทหารหมด
	TroopsLeft: number?,
	-- แผนที่ คิดใหม่ทุกครั้งที่มีอะไรพัง
	Occupied: { [number]: BuildingState }, -- ช่องที่ของยังไม่พังยืนอยู่
	Solid: { [number]: BuildingState }, -- เหมือนกันแต่ไม่นับกำแพง: ฮีโร่ที่เฝ้าฐานกระโดดข้ามกำแพงตัวเองได้
	NoDrop: { [number]: boolean }, -- ช่องที่วางทหารไม่ได้ เท่าเดิมทั้งการรบแม้ตึกพังแล้ว
	FlowFields: { [string]: Pathfinding.FlowField }, -- cache ต่อ BuildingId
}

export type EndReason = "AllDestroyed" | "NoTroops" | "TimeUp" | "GiveUp"

export type Result = {
	Reason: EndReason,
	DestroyedPercent: number, -- 0-100
	Stars: number, -- 0-3
	Destroyed: { string }, -- BuildingId ของตึกที่พัง
}

-- เกิดขึ้น "หลัง" Tick นั้นจบ (0 = ก่อนเริ่ม): วางทหาร 1 ตัว หรือฮีโร่ที่ลงไปแล้วใช้สกิล
-- อยู่ในรายการเดียวกันเพราะลำดับมีผล: ทหารที่สกิลเรียกมาก็ได้ id ตามลำดับ
export type Deployment = {
	Tick: number,
	Skill: string?, -- มีช่องนี้ = ใช้สกิล ไม่มีสามช่องข้างล่าง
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
	SplashRadius: number?, -- ฝั่ง visual วาดวงระเบิด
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
Simulation.VERSION = 14

Simulation.TICKS_PER_SECOND = 10
Simulation.MATCH_TICKS = 1200 -- 2 นาที

-- ขอบสนามที่ unit เดินได้ (ช่อง)
local BOUNDS: Pathfinding.Bounds = { MinX = 0, MaxX = 50, MinZ = 0, MaxZ = 50 }
Simulation.BOUNDS = BOUNDS

Simulation.MAX_HEAT = 200 -- % ที่ป้อมซึ่งยิงตัวเดิมซ้ำแรงขึ้นได้มากสุด
Simulation.STEP = 1000 -- กำลังเดินที่ใช้ต่อหนึ่งช่อง

local DEPLOY_MARGIN = 1 -- วางทหารใกล้ตึกหรือกำแพงที่ยังไม่พังไม่ได้ (ช่อง): ที่ว่าง 3x3 ในฐานจึงวางได้
local BREAK_STEPS = 12 -- ยอมเดินอ้อมของที่ขวางทางได้ไม่เกินกี่ก้าว
local HALF_DESTROYED = 50 -- เปอร์เซ็นต์ที่ได้ดาวแรก
local GUARD_RADIUS = 8 -- ฮีโร่ที่เฝ้าฐานไล่ตีคนที่เข้ามาใกล้จุดที่ยืนรอไม่เกินกี่ช่อง
local NEXUS_ENUM = GameEnum:GetBuildingTypeIdByName("Nexus")
local HERO_CAMP_ENUM = GameEnum:GetBuildingTypeIdByName("HeroCamp")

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
		Category = BuildingConfig:GetCategoryByEnum(buildingEnum),
		EndTime = endTime,
		LastCollectedTime = lastCollectedTime,

		MaxHp = buildingData.MaxHp,
		Hp = buildingData.MaxHp,

		Dimensions = {
			Width = dimensions.Width,
			Length = dimensions.Length,
		},

		Damage = if (endTime or 0) == 0 then buildingData.Damage or 0 else 0,
		Push = if (endTime or 0) == 0 then buildingData.Push or 0 else 0,
		HeatUp = buildingData.HeatUp or 0,
		Heat = 0,
		Range = buildingData.FireRange or 0,
		MinRange = buildingData.MinRange or 0,
		SplashRadius = buildingData.SplashRadius or 0,
		Targets = buildingData.Targets,
		AttackCooldown = buildingData.AttackCooldown or 0,
		CooldownLeft = 0,
		IsFrozen = false,
	}
end

-- bonus = จากไอเทม ปัดเป็นเลขเต็มทุกค่า → ทุกเครื่องได้เท่ากัน
function Simulation.RegisterUnit(
	unitId: string,
	unitEnum: number,
	unitLevel: number,
	position: GridPosition,
	bonus: ItemConfig.Bonus?
): UnitState?
	local unitData: any = UnitConfig:GetUnitLevelDataByEnum(unitEnum, unitLevel)
	local traits = UnitConfig:GetUnitData(GameEnum:GetUnitTypeById(unitEnum))
	if not unitData or not traits then
		warn("[Simulation] Unit data not found for unitId: " .. unitId)
		return nil
	end
	local extra: ItemConfig.Bonus = bonus or {}
	local maxHp = unitData.MaxHp * (100 + (extra.Hp or 0)) // 100
	return {
		UnitId = unitId,
		UnitEnum = unitEnum,
		UnitLevel = unitLevel,
		MaxHp = maxHp,
		Hp = maxHp,
		Damage = unitData.Damage * (100 + (extra.Damage or 0)) // 100,
		WalkSpeed = unitData.WalkSpeed,
		SpeedBonus = extra.Speed or 0,
		MoveProgress = 0,
		state = Simulation.UNIT_STATE.IDLE,
		Range = unitData.Range,
		AttackCooldown = unitData.AttackCooldown,
		HasteBonus = extra.Haste or 0,
		CooldownLeft = 100, -- ถึงเป้าแล้วตีเลย
		Position = position,
		Prefers = traits.Prefers,
		PreferredDamage = traits.PreferredDamage or 1,
		SplashRadius = traits.SplashRadius or 0,
		DiesOnAttack = traits.DiesOnAttack == true,
		IsFlying = traits.IsFlying == true,
		Boost = 0,
		IsShielded = false,
		Summons = traits.Summons,
		SummonLeft = 0, -- ลงสนามแล้วเรียกเลย
	}
end

-- กำลังเดินที่ได้ต่อ tick ตอนนี้ (ฝั่ง visual ใช้คิดว่าหนึ่งช่องใช้เวลาเท่าไหร่)
function Simulation.Pace(unit: UnitState): number
	return unit.WalkSpeed * (100 + unit.Boost) * (100 + unit.SpeedBonus) // 100
end

-- ช่องที่ตึกยืนอยู่ บวกขอบรอบตึกอีก margin ช่อง
local function footprint(building: BuildingState, margin: number): { GridPosition }
	local cells: { GridPosition } = {}
	for x = -margin, building.Dimensions.Width - 1 + margin do
		for z = -margin, building.Dimensions.Length - 1 + margin do
			table.insert(cells, { GridX = building.Position.GridX + x, GridZ = building.Position.GridZ + z })
		end
	end
	return cells
end

-- กับดักไม่อยู่ในแผนที่: เดินทับได้
local function updateMap(state: State)
	state.Occupied, state.Solid, state.FlowFields = {}, {}, {}
	for _, building in state.Buildings do
		if building.Hp > 0 and building.Category ~= "Trap" then
			-- ไม่ใช้ footprint: คิดใหม่ทั้งฐานทุกครั้งที่มีอะไรพัง table ต่อช่องจึงแพงเกินไป
			local x, z = building.Position.GridX, building.Position.GridZ
			local lastX, lastZ = x + building.Dimensions.Width - 1, z + building.Dimensions.Length - 1
			for cellX = x, lastX do
				for cellZ = z, lastZ do
					local key = Pathfinding.key(cellX, cellZ)
					state.Occupied[key] = building
					if building.Category ~= "Wall" then
						state.Solid[key] = building
					end
				end
			end
		end
	end
end

-- ที่ยืนรอของฮีโร่ตัวที่ index: ช่องว่างข้างค่ายฮีโร่ คนละช่อง; nil = ไม่มีค่าย
local function postOf(state: State, index: number): GridPosition?
	for _, building in state.Buildings do
		if building.BuildingEnum ~= HERO_CAMP_ENUM then
			continue
		end
		local free: { GridPosition } = {}
		for _, cell in footprint(building, 1) do
			local isInside = cell.GridX >= BOUNDS.MinX
				and cell.GridX <= BOUNDS.MaxX
				and cell.GridZ >= BOUNDS.MinZ
				and cell.GridZ <= BOUNDS.MaxZ
			if isInside and not state.Occupied[Pathfinding.key(cell.GridX, cell.GridZ)] then
				table.insert(free, cell)
			end
		end
		return free[index] or building.Position -- ไม่มีที่ว่าง = ยืนบนค่าย
	end
	return nil
end

-- ลำดับตึกตัดสินว่าใครโดนก่อนเมื่อระยะเท่ากัน แต่ลำดับจาก pairs ต่างกันได้ทุกเครื่อง → เรียงตาม id เสมอ
function Simulation.NewState(buildings: { BuildingState }, guards: { Guard }?, kits: Kit.Kits?): State
	table.sort(buildings, function(a, b)
		return a.BuildingId < b.BuildingId
	end)
	local state: State = {
		Tick = 0,
		Units = {},
		Guards = {},
		Buildings = buildings,
		Spells = {},
		Kits = kits or {},
		Occupied = {},
		Solid = {},
		NoDrop = {},
		FlowFields = {},
	}
	updateMap(state)
	for _, building in buildings do
		if building.Hp > 0 and building.Category ~= "Trap" then -- กับดัก: พื้นแดงต้องไม่บอกใบ้ว่าอยู่ตรงไหน
			for _, cell in footprint(building, if building.Category == "Obstacle" then 0 else DEPLOY_MARGIN) do
				state.NoDrop[Pathfinding.key(cell.GridX, cell.GridZ)] = true
			end
		end
	end
	for index, guard in guards or {} :: { Guard } do
		local post = postOf(state, index)
		local unit = if post
			then Simulation.RegisterUnit(`Guard_{index}`, guard.UnitEnum, guard.UnitLevel, post, guard.Bonus)
			else nil
		if unit then
			unit.Post = post
			table.insert(state.Guards, unit)
		end
	end
	return state
end

-- สถานะเริ่มต้นของฐานในรูปแบบเดียวกับในเซฟ; ตึกที่ไม่มีใน BuildingConfig ถูกข้ามเหมือนกันทุกเครื่อง
function Simulation.Load(buildings: { [string]: { number } }, guards: { Guard }?, kits: Kit.Kits?): State
	local states: { BuildingState } = {}
	for buildingId, record in buildings do
		local building =
			Simulation.RegisterBuilding(buildingId, record[1], record[2], record[3], record[4], record[5], record[6])
		if building then
			table.insert(states, building)
		end
	end
	return Simulation.NewState(states, guards, kits)
end

-- ฐานของคอมพิวเตอร์: วางทหารข้างในแนวกำแพงไม่ได้เลย (ไม่มีเจ้าของมาอุดที่ว่างเองเหมือนฐานผู้เล่น)
-- server กับจอต้องเรียกเหมือนกัน
function Simulation.CloseInside(state: State)
	local minX, minZ, maxX, maxZ = math.huge, math.huge, -math.huge, -math.huge
	for _, building in state.Buildings do
		if building.Category == "Wall" then
			local cell = building.Position
			minX, minZ = math.min(minX, cell.GridX), math.min(minZ, cell.GridZ)
			maxX, maxZ = math.max(maxX, cell.GridX), math.max(maxZ, cell.GridZ)
		end
	end
	for gridX = minX, maxX do
		for gridZ = minZ, maxZ do
			state.NoDrop[Pathfinding.key(gridX, gridZ)] = true
		end
	end
end

-- เวทมนตร์วางตรงไหนก็ได้ในสนาม
function Simulation.CanDeploy(state: State, gridX: number, gridZ: number, unitEnum: number?): boolean
	return gridX >= BOUNDS.MinX
		and gridX <= BOUNDS.MaxX
		and gridZ >= BOUNDS.MinZ
		and gridZ <= BOUNDS.MaxZ
		and (not state.NoDrop[Pathfinding.key(gridX, gridZ)] or UnitConfig.SpellOf(unitEnum or 0) ~= nil)
end

-- id มาจากลำดับการวาง (state.Units กับ Spells ไม่เคยถูกลบออก) → วางลำดับเดิมได้ id เดิม
-- เวทมนตร์คืน nil: ไม่มีตัวให้วาดหรือให้เดิน
function Simulation.DeployUnit(state: State, unitEnum: number, unitLevel: number, position: GridPosition): UnitState?
	local spell = UnitConfig.SpellOf(unitEnum)
	if spell then
		local data = UnitConfig:GetUnitLevelDataByEnum(unitEnum, unitLevel)
		if data then
			table.insert(state.Spells, {
				SpellId = `Spell_{#state.Spells + 1}`,
				UnitEnum = unitEnum,
				Duration = spell.Duration,
				Position = position,
				Radius = spell.Radius,
				Damage = data.Damage or 0,
				Heal = data.Heal or 0,
				Boost = data.Boost or 0,
				Shield = false,
				Freeze = false,
			})
		end
		return nil
	end

	local kit = state.Kits[GameEnum:GetUnitTypeById(unitEnum)]
	local bonus = if kit then kit.Bonus else nil
	local unit = Simulation.RegisterUnit(`Unit_{#state.Units + 1}`, unitEnum, unitLevel, position, bonus)
	if unit then
		table.insert(state.Units, unit)
	end
	return unit
end

-- ฮีโร่ที่ลงสนามแล้วและยังไม่ล้ม
local function findCaster(state: State, unitType: string?): UnitState?
	for _, unit in state.Units do
		if unit.Hp > 0 and GameEnum:GetUnitTypeById(unit.UnitEnum) == unitType then
			return unit
		end
	end
	return nil
end

-- สกิลใช้ได้ครั้งเดียวต่อ raid ตอนที่เจ้าของยังยืนอยู่ในสนาม
function Simulation.CanUseSkill(state: State, name: string): boolean
	for _, spell in state.Spells do
		if spell.Skill == name then
			return false
		end
	end
	return findCaster(state, SkillConfig.CasterOf(name)) ~= nil
end

-- ช่องรอบตัวเรียงตายตัว: ทหารที่เรียกมาลงช่องที่ว่างวนไป ไม่มีที่ว่างเลย = ช่องเดียวกับคนเรียก
local AROUND = { { 0, -1 }, { 1, 0 }, { 0, 1 }, { -1, 0 }, { 1, -1 }, { 1, 1 }, { -1, 1 }, { -1, -1 } }
local function summon(state: State, caster: UnitState, unitType: string, unitLevel: number, count: number)
	local free: { GridPosition } = {}
	for _, step in AROUND do
		local cell = { GridX = caster.Position.GridX + step[1], GridZ = caster.Position.GridZ + step[2] }
		local isInside = cell.GridX >= BOUNDS.MinX
			and cell.GridX <= BOUNDS.MaxX
			and cell.GridZ >= BOUNDS.MinZ
			and cell.GridZ <= BOUNDS.MaxZ
		if isInside and not state.Occupied[Pathfinding.key(cell.GridX, cell.GridZ)] then
			table.insert(free, cell)
		end
	end
	for index = 1, count do
		local cell = free[(index - 1) % math.max(#free, 1) + 1] or caster.Position
		local unit = Simulation.DeployUnit(state, GameEnum:GetUnitTypeIdByName(unitType), unitLevel, cell)
		if unit then
			unit.SummonedBy = caster.UnitId
		end
	end
end

-- เรียกพวกมาเรื่อยๆ ตราบที่ยังยืนอยู่ ไม่ว่ากำลังเดินหรือตี
local function stepSummoners(state: State)
	for index = 1, #state.Units do -- ตัวที่ถูกเรียกมาต่อท้ายรายการระหว่างวน จึงวนเท่าที่มีตอนเริ่ม
		local unit = state.Units[index]
		local summons = unit.Summons
		if not summons or unit.Hp <= 0 then
			continue
		end
		unit.SummonLeft -= 1
		if unit.SummonLeft > 0 then
			continue
		end
		unit.SummonLeft = summons.Every
		local alive = 0
		for _, other in state.Units do
			alive += if other.SummonedBy == unit.UnitId and other.Hp > 0 then 1 else 0
		end
		summon(state, unit, summons.Unit, unit.UnitLevel, math.min(summons.Count, summons.Max - alive))
	end
end

-- false = ใช้ไม่ได้ตอนนี้ (ไม่มีสกิลนี้ในชุด ใช้ไปแล้ว หรือเจ้าของล้มไปแล้ว)
function Simulation.UseSkill(state: State, name: string): boolean
	local casterType = SkillConfig.CasterOf(name) or ""
	local caster = findCaster(state, casterType)
	local kit = state.Kits[casterType]
	local skill: any = SkillConfig.Get(name)
	if not caster or not kit or not Simulation.CanUseSkill(state, name) then
		return false
	end
	for _, carried in kit.Skills do
		local data = if carried.Name == name then SkillConfig.LevelData(name, carried.Level) else nil
		if data then
			table.insert(state.Spells, {
				SpellId = `Spell_{#state.Spells + 1}`,
				UnitEnum = caster.UnitEnum,
				Skill = name,
				Duration = data.Duration,
				Position = caster.Position,
				Radius = skill.Radius,
				Damage = data.Damage or 0,
				Heal = data.Heal or 0,
				Boost = data.Boost or 0,
				Shield = skill.Shield == true,
				Freeze = skill.Freeze == true,
			})
			if skill.Summon then
				summon(state, caster, skill.Summon, carried.Level, data.Count or 1)
			end
			return true
		end
	end
	return false
end

-- จุดบน footprint ของตึกที่ใกล้ pos ที่สุด (integer ล้วน → deterministic)
local function nearestPoint(pos: GridPosition, building: BuildingState): GridPosition
	local corner, size = building.Position, building.Dimensions
	return {
		GridX = math.clamp(pos.GridX, corner.GridX, corner.GridX + size.Width - 1),
		GridZ = math.clamp(pos.GridZ, corner.GridZ, corner.GridZ + size.Length - 1),
	}
end

local function distanceSq(a: GridPosition, b: GridPosition): number
	local dx, dz = a.GridX - b.GridX, a.GridZ - b.GridZ
	return dx * dx + dz * dz
end

local function distanceSqToBuilding(pos: GridPosition, building: BuildingState): number
	-- เรียกนับแสนครั้งต่อการรบ: ไม่ผ่าน nearestPoint เพราะมันสร้าง table
	local corner, size = building.Position, building.Dimensions
	local dx = pos.GridX - math.clamp(pos.GridX, corner.GridX, corner.GridX + size.Width - 1)
	local dz = pos.GridZ - math.clamp(pos.GridZ, corner.GridZ, corner.GridZ + size.Length - 1)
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

-- ที่เหลือ (กำแพง กับดัก ต้นไม้): ไม่มีใครเดินไปหา ยกเว้นตัวที่ชอบ และไม่นับเป็นคะแนน
local function isTarget(building: BuildingState): boolean
	return building.Category == "Army" or building.Category == "Resources" or building.Category == "Defence"
end

-- หมวดที่ชอบก่อน แล้วค่อยใกล้สุด
local function nearestBuilding(unit: UnitState, buildings: { BuildingState }): string?
	local bestId: string? = nil
	local bestDist, bestIsPreferred = math.huge, false
	for _, b in buildings do
		local isPreferred = b.Category == unit.Prefers
		if b.Hp <= 0 or not (isPreferred or (isTarget(b) and not bestIsPreferred)) then
			continue
		end
		local d = distanceSqToBuilding(unit.Position, b)
		if d < bestDist or (isPreferred and not bestIsPreferred) then
			bestId, bestDist, bestIsPreferred = b.BuildingId, d, isPreferred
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

-- ป้อมนี้ยิงทหารแบบนี้ได้ไหม (ไม่ดูระยะ)
local function canAim(building: BuildingState, unit: UnitState): boolean
	return unit.Hp > 0 and (not building.Targets or (building.Targets == "Air") == unit.IsFlying)
end

local function canHit(building: BuildingState, unit: UnitState): boolean
	if not canAim(building, unit) then
		return false
	end
	local d = distanceSqToBuilding(unit.Position, building)
	return d <= building.Range * building.Range and d >= building.MinRange * building.MinRange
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

local function hurt(unit: UnitState, damage: number)
	if not unit.IsShielded then
		unit.Hp = math.max(0, unit.Hp - damage)
	end
end

-- ผลักออกจากป้อมไปทางที่ยืนอยู่ แต่ไม่พ้นขอบสนาม
local function push(building: BuildingState, unit: UnitState)
	local dx = unit.Position.GridX - building.Position.GridX - (building.Dimensions.Width - 1) / 2
	local dz = unit.Position.GridZ - building.Position.GridZ - (building.Dimensions.Length - 1) / 2
	local scale = building.Push / math.max(math.abs(dx), math.abs(dz), 1)
	unit.Position = {
		GridX = math.clamp(unit.Position.GridX + math.round(dx * scale), BOUNDS.MinX, BOUNDS.MaxX),
		GridZ = math.clamp(unit.Position.GridZ + math.round(dz * scale), BOUNDS.MinZ, BOUNDS.MaxZ),
	}
	unit.MoveProgress = 0
end

-- ป้อมยิงหลังทหารขยับเสร็จ ล็อกเป้าเดิมจนตายหรือหลุดระยะ
-- Hp ที่หมดตรงนี้จะกลายเป็น Unit_Died ตอนต้น tick ถัดไป (ที่เดียวกับดาเมจทุกแหล่ง)
local function stepDefenses(state: State, stateEvents: { SimEvent })
	for _, building in state.Buildings do
		if building.Hp <= 0 or building.IsFrozen or building.Damage + building.Push <= 0 then
			continue
		end
		building.CooldownLeft = math.max(0, building.CooldownLeft - 1)

		local target = if building.TargetId then findUnit(state.Units, building.TargetId) else nil
		if not target or not canHit(building, target) then
			target = nearestUnitInRange(building, state.Units)
			building.TargetId = if target then target.UnitId else nil
			building.Heat = 0
		end

		if target and building.CooldownLeft <= 0 then
			local splash = building.SplashRadius
			local damage = building.Damage * (100 + building.Heat) // 100
			building.Heat = math.min(building.Heat + building.HeatUp, Simulation.MAX_HEAT)
			local center = target.Position -- เป้าเองก็โดนผลัก
			for _, unit in state.Units do
				if
					unit == target
					or splash > 0
						and canAim(building, unit)
						and distanceSq(unit.Position, center) <= splash * splash
				then
					hurt(unit, damage)
					if building.Push > 0 then
						push(building, unit)
					end
				end
			end
			building.CooldownLeft = building.AttackCooldown
			table.insert(stateEvents, {
				Type = Simulation.EVENT.Building_Attack,
				BuildingId = building.BuildingId,
				UnitId = target.UnitId,
				Damage = damage,
				SplashRadius = splash,
			})
			if building.Category == "Trap" then -- ใช้ได้ครั้งเดียว
				building.Hp = 0
				table.insert(stateEvents, {
					Type = Simulation.EVENT.Building_Destroyed,
					BuildingId = building.BuildingId,
				})
			end
		end
	end
end

-- เปิดให้ฝั่ง visual เรียกตอน spawn เพื่อหันหน้าเข้าเป้าหมายได้ทันที ไม่ต้องรอ tick แรก
-- (ใช้ logic เดียวกับที่ stepTick เลือกเป้า จะได้ไม่หันคนละตัวกับที่ยูนิตจะเดินไปจริง)
Simulation.NearestBuilding = nearestBuilding

local function flowTo(state: State, building: BuildingState): Pathfinding.FlowField
	local flow = state.FlowFields[building.BuildingId]
	if not flow then
		flow = Pathfinding.buildFlowField(footprint(building, 0), BOUNDS, state.Occupied, BREAK_STEPS)
		state.FlowFields[building.BuildingId] = flow
	end
	return flow
end

-- ช่องถัดไป และของที่ขวางช่องนั้นอยู่ (ตัวบินไปตรงๆ ไม่มีอะไรขวาง)
local function nextCell(state: State, unit: UnitState, target: BuildingState): (GridPosition?, BuildingState?)
	local pos = unit.Position
	if unit.IsFlying then
		local goal = nearestPoint(pos, target)
		return {
			GridX = pos.GridX + math.sign(goal.GridX - pos.GridX),
			GridZ = pos.GridZ + math.sign(goal.GridZ - pos.GridZ),
		},
			nil
	end
	local nxt = Pathfinding.nextStep(flowTo(state, target), pos, state.Occupied)
	return nxt, if nxt then state.Occupied[Pathfinding.key(nxt.GridX, nxt.GridZ)] else nil
end

-- true = พัง: ผู้เรียกต้อง updateMap แต่ครั้งเดียวหลังตีครบทุกหลัง (อุกกาบาตลูกเดียวพังกำแพงได้หลายสิบชิ้น)
local function damageBuilding(building: BuildingState, damage: number, stateEvents: { SimEvent }): boolean
	if building.Hp <= 0 or building.Category == "Trap" then
		return false
	end
	building.Hp = math.max(0, building.Hp - damage)
	if building.Hp > 0 then
		return false
	end
	table.insert(stateEvents, {
		Type = Simulation.EVENT.Building_Destroyed,
		BuildingId = building.BuildingId,
	})
	return true
end

local function hit(unit: UnitState, building: BuildingState, stateEvents: { SimEvent }): boolean
	local damage = unit.Damage * (if building.Category == unit.Prefers then unit.PreferredDamage else 1)
	return damageBuilding(building, damage * (100 + unit.Boost) // 100, stateEvents)
end

-- เวทมนตร์ทำงานก่อนทหารขยับ
local function stepSpells(state: State, stateEvents: { SimEvent })
	for _, unit in state.Units do
		unit.Boost, unit.IsShielded = 0, false
	end
	for _, building in state.Buildings do
		building.IsFrozen = false
	end
	local isMapOld = false
	for _, spell in state.Spells do
		if spell.Duration <= 0 then
			continue
		end
		spell.Duration -= 1
		local reach = spell.Radius * spell.Radius
		if spell.Damage > 0 or spell.Freeze then
			for _, building in state.Buildings do
				if distanceSqToBuilding(spell.Position, building) <= reach then
					building.IsFrozen = building.IsFrozen or spell.Freeze
					isMapOld = damageBuilding(building, spell.Damage, stateEvents) or isMapOld
				end
			end
		end
		for _, unit in state.Units do
			if unit.Hp > 0 and distanceSq(unit.Position, spell.Position) <= reach then
				unit.Boost = math.max(unit.Boost, spell.Boost)
				unit.IsShielded = unit.IsShielded or spell.Shield
				if spell.Duration % Simulation.TICKS_PER_SECOND == 0 then
					unit.Hp = math.min(unit.MaxHp, unit.Hp + spell.Heal)
				end
			end
		end
	end
	if isMapOld then
		updateMap(state)
	end
end

-- true = หมัดลงใน tick นี้ (ยืนจ่อ = ATTACKING ทุก tick ไม่ใช่เฉพาะ tick ที่หมัดลง)
local function strikes(unit: UnitState, targetId: string, stateEvents: { SimEvent }): boolean
	unit.state = Simulation.UNIT_STATE.ATTACKING
	unit.CooldownLeft -= 100 + unit.HasteBonus
	if unit.CooldownLeft > 0 then
		return false
	end
	unit.CooldownLeft += unit.AttackCooldown * 100
	table.insert(stateEvents, {
		Type = Simulation.EVENT.Unit_Attack,
		UnitId = unit.UnitId,
		TargetId = targetId,
		Damage = unit.Damage,
		SplashRadius = unit.SplashRadius,
	})
	return true
end

local function attack(state: State, unit: UnitState, target: BuildingState, stateEvents: { SimEvent })
	if not strikes(unit, target.BuildingId, stateEvents) then
		return
	end
	local isMapOld = false
	if unit.SplashRadius > 0 then
		local center = nearestPoint(unit.Position, target)
		for _, building in state.Buildings do
			if distanceSqToBuilding(center, building) <= unit.SplashRadius * unit.SplashRadius then
				isMapOld = hit(unit, building, stateEvents) or isMapOld
			end
		end
	else
		isMapOld = hit(unit, target, stateEvents)
	end
	if isMapOld then
		updateMap(state) -- ทหารตัวถัดไปใน tick นี้เห็นทางใหม่ทันที
	end
	if unit.DiesOnAttack then
		unit.Hp = 0
	end
end

-- ── คนบุกกับฮีโร่ที่เฝ้าฐาน ──────────────────────────────────────
local function fight(unit: UnitState, foe: UnitState, stateEvents: { SimEvent })
	unit.TargetId = foe.UnitId
	if strikes(unit, foe.UnitId, stateEvents) then
		hurt(foe, unit.Damage * (100 + unit.Boost) // 100)
	end
end

-- ตัวที่ยืนบนพื้นและใกล้ที่สุดในระยะ reach ช่อง; strict < : ระยะเท่ากัน ตัวที่มาก่อนโดนก่อน
local function nearestOnGround(units: { UnitState }, from: GridPosition, reach: number): UnitState?
	local best: UnitState? = nil
	local bestDist = reach * reach + 1
	for _, unit in units do
		local d = distanceSq(unit.Position, from)
		if unit.Hp > 0 and not unit.IsFlying and d < bestDist then
			best, bestDist = unit, d
		end
	end
	return best
end

-- Hp หมด = ประกาศว่าตายครั้งเดียว แล้วไม่ทำอะไรอีก
local function isDead(unit: UnitState, stateEvents: { SimEvent }): boolean
	if unit.Hp <= 0 and unit.state ~= Simulation.UNIT_STATE.DIED then
		unit.state = Simulation.UNIT_STATE.DIED
		table.insert(stateEvents, {
			Type = Simulation.EVENT.Unit_Died,
			UnitId = unit.UnitId,
		})
	end
	return unit.state == Simulation.UNIT_STATE.DIED
end

-- ไล่ตีคนบุกที่เข้ามาใกล้จุดที่ยืนรอ ไม่มีใครแล้วเดินกลับ
local function stepGuards(state: State, stateEvents: { SimEvent })
	for _, guard in state.Guards do
		local post = guard.Post
		if not post or isDead(guard, stateEvents) then
			continue
		end
		local foe = if guard.TargetId then findUnit(state.Units, guard.TargetId) else nil
		if not foe or foe.Hp <= 0 or distanceSq(foe.Position, post) > GUARD_RADIUS * GUARD_RADIUS then
			foe = nearestOnGround(state.Units, post, GUARD_RADIUS)
			guard.TargetId = if foe then foe.UnitId else nil
		end

		if foe and distanceSq(guard.Position, foe.Position) <= guard.Range * guard.Range then
			fight(guard, foe, stateEvents)
			continue
		end
		local goal = if foe then foe.Position else post
		if distanceSq(guard.Position, goal) == 0 then
			guard.state = Simulation.UNIT_STATE.IDLE
			continue
		end
		guard.state = Simulation.UNIT_STATE.MOVING
		guard.MoveProgress += Simulation.Pace(guard)
		if guard.MoveProgress >= Simulation.STEP then
			guard.MoveProgress -= Simulation.STEP
			-- เป้าขยับตลอด จึงคิดทางใหม่ทุกก้าว แต่คิดแค่บริเวณที่เฝ้าอยู่
			local flow = Pathfinding.buildFlowField({ goal }, {
				MinX = math.max(BOUNDS.MinX, post.GridX - GUARD_RADIUS),
				MaxX = math.min(BOUNDS.MaxX, post.GridX + GUARD_RADIUS),
				MinZ = math.max(BOUNDS.MinZ, post.GridZ - GUARD_RADIUS),
				MaxZ = math.min(BOUNDS.MaxZ, post.GridZ + GUARD_RADIUS),
			}, state.Solid, BREAK_STEPS)
			guard.Position = Pathfinding.nextStep(flow, guard.Position, state.Solid) or guard.Position
		end
	end
end

function Simulation.stepTick(state: State): (State, { SimEvent })
	state.Tick += 1
	local stateEvents: { SimEvent } = {}
	stepSpells(state, stateEvents)
	stepSummoners(state)

	for _, unit in state.Units do
		if isDead(unit, stateEvents) then
			continue
		end
		-- สู้กลับเมื่อฮีโร่เจ้าบ้านอยู่ในระยะ ไม่เดินไปหา; ตัวที่มีเป้าในใจกับตัวที่บินอยู่ไม่สนใจ
		if not unit.Prefers and not unit.IsFlying then
			local guard = nearestOnGround(state.Guards, unit.Position, unit.Range)
			if guard then
				fight(unit, guard, stateEvents)
				continue
			end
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
			attack(state, unit, target, stateEvents)
			continue
		end

		unit.state = Simulation.UNIT_STATE.MOVING
		local pace = Simulation.Pace(unit)
		unit.MoveProgress += pace
		if unit.MoveProgress >= Simulation.STEP then
			local nxt, blocker = nextCell(state, unit, target)
			if blocker then
				unit.MoveProgress -= pace -- ยังไม่ได้ก้าว ของที่ขวางพังเมื่อไหร่ก้าวได้ทันที
				attack(state, unit, blocker, stateEvents)
			else
				unit.MoveProgress -= Simulation.STEP
				unit.Position = nxt or unit.Position
			end
		end
	end

	stepGuards(state, stateEvents)
	stepDefenses(state, stateEvents)

	return state, stateEvents
end

local function countDestroyed(state: State): (number, number)
	local destroyed, total = 0, 0
	for _, building in state.Buildings do
		if isTarget(building) then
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
			if deploy.Skill then
				Simulation.UseSkill(state, deploy.Skill)
				continue
			end
			-- วางผิดช่อง = เสียทหารตัวนั้นไปเฉยๆ ไม่ล้มทั้งแมตช์
			if Simulation.CanDeploy(state, deploy.Position.GridX, deploy.Position.GridZ, deploy.UnitEnum) then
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
