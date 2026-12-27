--!strict
--[[
	กติกาการรบ: ป้อมยิง, เงื่อนไขจบ, ดาว/เปอร์เซ็นต์, เล่นซ้ำได้ผลเดิม
		lune run tests/Simulation.test.luau
]]

local process = require("@lune/process")
local testkit = require("./testkit")
local Harness = require("./harness")

local NEXUS, TURRET, TREE, HERO_CAMP, MINE, LOG, WALL = 1, 2, 4, 7, 10, 16, 17
local ARCHER_TOWER, MORTAR, SKY_BALLISTA, TRAP, STORM_SPIRE, MAGE_TOWER, EAGLE = 3, 18, 19, 20, 21, 22, 23
local GOBLIN, BARBARIAN, ZOMBIE, BOMBER, ARCHER, WIZARD, GARGOYLE = 1, 2, 3, 4, 5, 6, 7 -- Goblin: Hp 100
local LIGHTNING, HEALING, RAGE, KNIGHT, OGRE, AIRSHIP, WYVERN = 8, 9, 10, 11, 12, 13, 14
local SKY_MINE, SPRING_TRAP, EMBER_SPIRE, WIND_HORN = 38, 39, 40, 41

local Simulation = Harness.new():require("ReplicatedStorage.Shared.Simulation")
local BuildingConfig = Harness.new():require("ReplicatedStorage.Shared.BuildingConfig")
local GameEnum = Harness.new():require("ReplicatedStorage.Shared.GameEnum")
local UnitConfig = Harness.new():require("ReplicatedStorage.Shared.UnitConfig")
local SkillConfig = Harness.new():require("ReplicatedStorage.Shared.SkillConfig")
local EVENT = Simulation.EVENT
local FULL_TIME = Simulation.MATCH_TICKS

local function building(id: string, enum: number, x: number, z: number): any
	local b = Simulation.RegisterBuilding(id, x, z, enum, 1, 0, 0)
	assert(b, `ไม่มี config ของตึก enum {enum}`)
	return b
end

-- เลขของ level 1 จาก config: ปรับสมดุลเกมแล้วเทสไม่พัง
local function damageOf(unitEnum: number): number
	return UnitConfig:GetUnitLevelDataByEnum(unitEnum, 1).Damage
end

local function goblin(id: string, x: number, z: number): any
	local u = Simulation.RegisterUnit(id, GOBLIN, 1, { GridX = x, GridZ = z })
	assert(u, "ไม่มี config ของ Goblin")
	u.WalkSpeed = 0 -- ยืนนิ่ง: เทสกลุ่มนี้วัดระยะยิงจากตำแหน่งที่วาง
	return u
end

local function newState(buildings: { any }, units: { any }, troopsLeft: number?): any
	local state = Simulation.NewState(buildings)
	state.Units = units
	state.TroopsLeft = troopsLeft
	return state
end

-- เดิน n tick แล้วนับ event ตามชนิด
local function run(state: any, ticks: number): { [number]: number }
	local counts = {}
	for _ = 1, ticks do
		local _, events = Simulation.stepTick(state)
		for _, event in events do
			counts[event.Type] = (counts[event.Type] or 0) + 1
		end
	end
	return counts
end

-- ── ป้อมยิง ──────────────────────────────────────────────────────
-- ป้อม 3x3 ที่ (10,10) → ขอบขวาอยู่ช่อง 12, ระยะ 5 → ยิงถึงช่อง 17

testkit.test(
	"ป้อมยิงถึงขอบระยะพอดี แต่ไม่เกิน",
	function()
		local inside, outside = goblin("in", 17, 11), goblin("out", 18, 11)
		local turret = building("t", TURRET, 10, 10)
		run(newState({ turret }, { outside, inside }), 1)
		testkit.eq(inside.Hp, 100 - turret.Damage)
		testkit.eq(outside.Hp, 100)
	end
)

testkit.test("ป้อมยิงตาม cooldown ไม่ใช่ทุก tick", function()
	local unit = goblin("u", 17, 11)
	unit.Hp = 1000
	local turret = building("t", TURRET, 10, 10)
	local counts = run(newState({ turret }, { unit }), 30)
	testkit.eq(counts[EVENT.Building_Attack], 3)
	testkit.eq(unit.Hp, 1000 - 3 * turret.Damage)
end)

testkit.test(
	"ทหารตายแล้วยิง Unit_Died ครั้งเดียว และป้อมเลิกยิงศพ",
	function()
		local unit = goblin("u", 17, 11)
		local counts = run(newState({ building("t", TURRET, 10, 10) }, { unit }), 60)
		testkit.eq(counts[EVENT.Building_Attack], 2)
		testkit.eq(counts[EVENT.Unit_Died], 1)
		testkit.eq(unit.state, Simulation.UNIT_STATE.DIED)
	end
)

testkit.test(
	"ป้อมล็อกเป้าเดิมแม้มีตัวใกล้กว่าโผล่มา",
	function()
		local first, closer = goblin("first", 17, 11), goblin("closer", 14, 11)
		first.Hp, closer.Hp = 1000, 1000
		local turret = building("t", TURRET, 10, 10)
		local state = newState({ turret }, { first })
		run(state, 1)
		table.insert(state.Units, closer)
		run(state, 20)
		testkit.eq(closer.Hp, 1000)
		testkit.eq(first.Hp, 1000 - 3 * turret.Damage)
	end
)

testkit.test(
	"ป้อมที่พังแล้วและตึกธรรมดาไม่ยิง",
	function()
		local dead = building("t", TURRET, 10, 10)
		dead.Hp = 0
		local unit = goblin("u", 14, 11)
		local counts = run(newState({ dead, building("m", MINE, 16, 10) }, { unit }), 30)
		testkit.isNil(counts[EVENT.Building_Attack])
		testkit.eq(unit.Hp, 100)
	end
)

-- ── เงื่อนไขจบ ───────────────────────────────────────────────────

testkit.test("ตึกพังหมด = จบ แม้ทหารยังเหลือ", function()
	local mine = building("m", MINE, 10, 10)
	mine.Hp = 400
	local state = newState({ mine }, { goblin("u", 13, 10) }, 5)
	testkit.isNil(Simulation.GetEndReason(state))
	run(state, 190)
	testkit.eq(mine.Hp, 20, "Goblin ตีเหมืองวินาทีละ 20")
	run(state, 1)
	testkit.eq(mine.Hp, 0)
	testkit.eq(Simulation.GetEndReason(state), "AllDestroyed")
end)

testkit.test(
	"ทหารตายหมดจะจบก็ต่อเมื่อไม่มีเหลือให้วาง",
	function()
		local unit = goblin("u", 17, 11)
		local state = newState({ building("t", TURRET, 10, 10) }, { unit }, 0)
		testkit.isNil(Simulation.GetEndReason(state), "ยังมีทหารในสนาม")
		run(state, 20)
		testkit.eq(Simulation.GetEndReason(state), "NoTroops")
		state.TroopsLeft = 1
		testkit.isNil(Simulation.GetEndReason(state), "ยังวางได้อีก 1 ตัว")
		state.TroopsLeft = nil
		testkit.isNil(
			Simulation.GetEndReason(state),
			"ไม่รู้จำนวน = ห้ามตัดสิน"
		)
	end
)

testkit.test("ฐานเปล่าไม่นับว่าชนะ", function()
	local state = newState({}, {})
	testkit.isNil(Simulation.GetEndReason(state))
	local result = Simulation.GetResult(state, "TimeUp")
	testkit.eq(result.DestroyedPercent, 0)
	testkit.eq(result.Stars, 0)
end)

testkit.test("หมดเวลาที่ MATCH_TICKS พอดี", function()
	local state = newState({ building("m", MINE, 10, 10) }, {})
	run(state, Simulation.MATCH_TICKS - 1)
	testkit.isNil(Simulation.GetEndReason(state))
	run(state, 1)
	testkit.eq(Simulation.GetEndReason(state), "TimeUp")
end)

-- ── เล่นซ้ำได้ผลเดิม ─────────────────────────────────────────────

-- { tick, enum, x, z }: วาง "หลัง" tick นั้นจบ
local DEPLOYS = {
	{ 0, 1, 16, 21 }, -- ห่างจาก a กับ b เท่ากัน → ลำดับตึกเป็นคนเลือกเป้า
	{ 0, 1, 16, 22 },
	{ 7, 2, 35, 26 }, -- เจอฮีโร่ที่เฝ้าฐาน
	{ 7, 3, 30, 30 },
	{ 40, 1, 16, 5 },
}

local function newBase(): { any }
	return {
		building("a", MINE, 10, 20),
		building("b", MINE, 20, 20),
		building("t", TURRET, 15, 12),
		building("n", NEXUS, 24, 30),
		building("tree", TREE, 15, 25),
		building("camp", HERO_CAMP, 28, 24),
	}
end
local GUARDS = { { UnitEnum = KNIGHT, UnitLevel = 1 } }

-- เล่นจนจบ แล้วคืนบันทึกของทุก tick (ตำแหน่ง/เลือด/เป้า/event ทั้งหมด)
local function play(buildingOrder: { number }): (string, any, any)
	local base = newBase()
	local buildings = {}
	for _, i in buildingOrder do
		table.insert(buildings, base[i])
	end

	local state = Simulation.NewState(buildings, GUARDS)
	local log, nextDeploy = {}, 1
	local reason
	repeat
		while DEPLOYS[nextDeploy] and DEPLOYS[nextDeploy][1] == state.Tick do
			local d = DEPLOYS[nextDeploy]
			assert(Simulation.DeployUnit(state, d[2], 1, { GridX = d[3], GridZ = d[4] }))
			nextDeploy += 1
		end
		state.TroopsLeft = #DEPLOYS - nextDeploy + 1
		local _, events = Simulation.stepTick(state)
		for _, units in { state.Units, state.Guards } do
			for _, u in units do
				table.insert(log, `{u.UnitId}:{u.Position.GridX},{u.Position.GridZ} hp{u.Hp} s{u.state} >{u.TargetId}`)
			end
		end
		for _, e in events do
			table.insert(log, `e{e.Type} {e.UnitId} {e.BuildingId} {e.TargetId}`)
		end
		reason = Simulation.GetEndReason(state)
	until reason
	return table.concat(log, "\n"), Simulation.GetResult(state, reason), state
end

-- เล่นซ้ำจากรายการวางทหารอย่างเดียว แบบที่ server ทำ
local function replay(deploys: { { number } }, endTick: number, army: number): (any, any)
	local list = {}
	for _, d in deploys do
		table.insert(list, { Tick = d[1], UnitEnum = d[2], UnitLevel = 1, Position = { GridX = d[3], GridZ = d[4] } })
	end
	local state = Simulation.NewState(newBase(), GUARDS)
	state.TroopsLeft = army
	return Simulation.runMathc(state, list, endTick), state
end

local function sameFight(state: any, expected: any)
	testkit.eq(state.Tick, expected.Tick)
	testkit.eq(#state.Units, #expected.Units)
	for i, unit in state.Units do
		local other = expected.Units[i]
		testkit.eq(unit.Hp, other.Hp, unit.UnitId)
		testkit.eq(unit.Position.GridX, other.Position.GridX, unit.UnitId)
		testkit.eq(unit.Position.GridZ, other.Position.GridZ, unit.UnitId)
	end
	testkit.eq(state.Guards[1].Hp, expected.Guards[1].Hp)
	testkit.ok(state.Guards[1].Hp < state.Guards[1].MaxHp, "ฮีโร่ได้สู้ด้วย")
	for i, b in state.Buildings do
		testkit.eq(b.Hp, expected.Buildings[i].Hp, b.BuildingId)
	end
end

testkit.test(
	"ลำดับตึกที่ได้รับมาไม่มีผลกับการรบ",
	function()
		local expected, result = play({ 1, 2, 3, 4, 5, 6 })
		testkit.ok(
			result.DestroyedPercent > 0,
			"ต้องมีตึกพัง ไม่งั้นเทสนี้ไม่ได้วัดอะไร"
		)
		for _, order in { { 1, 2, 3, 4, 5, 6 }, { 6, 5, 4, 3, 2, 1 }, { 2, 1, 4, 5, 6, 3 }, { 3, 6, 5, 2, 1, 4 } } do
			testkit.ok(
				play(order) == expected,
				`ลำดับ {table.concat(order, ",")} ให้ผลต่าง`
			)
		end
	end
)

testkit.test("runMathc ได้ผลเดียวกับที่ผู้เล่นเห็น", function()
	local _, expected, live = play({ 1, 2, 3, 4, 5, 6 })
	local result, state = replay(DEPLOYS, live.Tick, #DEPLOYS)
	sameFight(state, live)
	testkit.eq(result.Reason, expected.Reason)
	testkit.eq(result.Stars, expected.Stars)
	testkit.eq(result.DestroyedPercent, expected.DestroyedPercent)
end)

testkit.test(
	"runMathc ข้ามทหารที่วางผิดช่อง แต่ทหารตัวนั้นหายไปจากกองทัพ",
	function()
		local _, _, live = play({ 1, 2, 3, 4, 5, 6 })
		local cheated = {
			{ 0, 1, 11, 21 }, -- บนตึก a
			DEPLOYS[1],
			DEPLOYS[2],
			DEPLOYS[3],
			{ 7, 1, 51, 0 }, -- นอกสนาม
			DEPLOYS[4],
			DEPLOYS[5],
		}
		local _, state = replay(cheated, live.Tick, #cheated)
		sameFight(state, live)
		testkit.eq(state.TroopsLeft, 0)
	end
)

testkit.test("runMathc หยุดที่ endTick = ยอมแพ้", function()
	local result, state = replay(DEPLOYS, 20, #DEPLOYS)
	testkit.eq(result.Reason, "GiveUp")
	testkit.eq(state.Tick, 20)
	testkit.eq(#state.Units, 4, "ตัวที่วางตอน tick 40 ยังไม่ถูกวาง")
	testkit.eq(replay({ DEPLOYS[1] }, 0, 1).Reason, "GiveUp", "ยอมแพ้ก่อน tick แรก")
end)

testkit.test("runMathc จบเองได้แม้ endTick เกินจริง", function()
	local result, state = replay({ DEPLOYS[5] }, 9999, 2)
	testkit.eq(result.Reason, "TimeUp")
	testkit.eq(state.Tick, Simulation.MATCH_TICKS)
end)

testkit.test(
	"ตึกพังแล้วเดินผ่านได้ทันที แต่ยังวางทหารตรงนั้นไม่ได้",
	function()
		local mine = building("m", MINE, 10, 10)
		mine.Hp = 10
		local state = newState({ mine, building("n", NEXUS, 20, 10) }, {})
		testkit.eq(Simulation.CanDeploy(state, 11, 11), false)
		testkit.eq(Simulation.CanDeploy(state, 9, 11), false, "ชิดตึกเกินไป")
		testkit.eq(Simulation.CanDeploy(state, 8, 11), true)
		testkit.eq(Simulation.CanDeploy(state, 13, 13), false, "มุมก็นับ")
		testkit.eq(Simulation.CanDeploy(state, 14, 13), true)
		testkit.eq(Simulation.CanDeploy(state, 51, 0), false)
		testkit.eq(Simulation.CanDeploy(state, 0, -1), false)

		local unit = Simulation.DeployUnit(state, GOBLIN, 1, { GridX = 9, GridZ = 11 })
		run(state, 1)
		testkit.eq(mine.Hp, 0)
		testkit.eq(Simulation.CanDeploy(state, 11, 11), false)
		testkit.eq(Simulation.CanDeploy(state, 9, 11), false)
		run(state, 4) -- WalkSpeed 5 = ก้าวทุก 2 tick
		testkit.eq(unit.Position.GridX, 11, "เดินตัดผ่านซากตึก")
		testkit.eq(unit.Position.GridZ, 11)
	end
)

testkit.test(
	"ทหารที่เดินอยู่แล้วเปลี่ยนไปใช้ทางใหม่เมื่อตึกพัง",
	function()
		local mine = building("m", MINE, 10, 10)
		mine.Hp = 10
		local state = newState({ mine, building("n", NEXUS, 20, 10) }, {})
		local walker = Simulation.DeployUnit(state, GOBLIN, 1, { GridX = 5, GridZ = 11 })
		walker.TargetId = "n"
		run(state, 2)
		testkit.ok(
			state.FlowFields.n,
			"ต้องมีเส้นทางเดิมก่อนตึกพัง"
		)
		Simulation.DeployUnit(state, GOBLIN, 1, { GridX = 11, GridZ = 9 }) -- ตีทีเดียวพัง
		run(state, 10)
		testkit.eq(mine.Hp, 0)
		local pos = walker.Position -- ซากตึกคือช่อง 10-12; ทางเดิมอ้อมไปแถว 13
		testkit.ok(
			pos.GridX == 11 and pos.GridZ >= 10 and pos.GridZ <= 12,
			`เดินอ้อมซากตึก: {pos.GridX},{pos.GridZ}`
		)
	end
)

-- ── กำแพง และเป้าที่ชอบ ──────────────────────────────────────────

-- กำแพง 7x7 ล้อมตึก 3x3 ที่ (22,22): มุมซ้ายบนของกำแพงคือ (20,20)
local function ring(): { any }
	local walls = {}
	for x = 20, 26 do
		for z = 20, 26 do
			if x == 20 or x == 26 or z == 20 or z == 26 then
				table.insert(walls, building(`w{x}_{z}`, WALL, x, z))
			end
		end
	end
	return walls
end

local function standingWalls(state: any): number
	local count = 0
	for _, b in state.Buildings do
		count += if b.BuildingEnum == WALL and b.Hp > 0 then 1 else 0
	end
	return count
end

testkit.test("กำแพงสั้น: เดินอ้อม ไม่เสียเวลาตี", function()
	local buildings = { building("m", MINE, 22, 10) }
	for z = 9, 13 do
		table.insert(buildings, building(`w{z}`, WALL, 18, z))
	end
	local state = newState(buildings, {})
	Simulation.DeployUnit(state, BARBARIAN, 1, { GridX = 10, GridZ = 11 })
	run(state, 200)
	testkit.eq(standingWalls(state), 5)
	testkit.ok(state.Buildings[1].Hp < state.Buildings[1].MaxHp, "ถึงเหมืองแล้ว")
end)

testkit.test(
	"ล้อมมิด: พังกำแพงชิ้นเดียวแล้วเข้าไป กำแพงไม่นับดาว",
	function()
		local buildings = ring()
		table.insert(buildings, building("m", MINE, 22, 22))
		local state = newState(buildings, {})
		local unit = Simulation.DeployUnit(state, BARBARIAN, 1, { GridX = 10, GridZ = 23 })
		unit.Damage = 100
		run(state, 220)
		testkit.eq(standingWalls(state), 23)
		testkit.eq(
			Simulation.GetEndReason(state),
			"AllDestroyed",
			"กำแพงเหลือก็ถือว่าพังหมดฐาน"
		)
		testkit.eq(Simulation.GetResult(state, "AllDestroyed").Stars, 3)
	end
)

testkit.test(
	"เป้าที่ชอบถูกตึกอื่นล้อมมิด: ไม่ติดอยู่กับที่ พังเข้าไป",
	function()
		local buildings = { building("mine", MINE, 20, 20) }
		for x = 17, 23, 3 do
			for z = 17, 23, 3 do
				if x ~= 20 or z ~= 20 then
					table.insert(buildings, building(`t{x}{z}`, MINE, x, z))
					buildings[#buildings].Category = "Army"
				end
			end
		end
		local state = newState(buildings, {})
		Simulation.DeployUnit(state, GOBLIN, 1, { GridX = 10, GridZ = 21 }).Damage = 100
		run(state, 150)
		testkit.eq(state.Buildings[1].BuildingId, "mine")
		testkit.eq(state.Buildings[1].Hp, 0)
	end
)

testkit.test("แต่ละตัวเลือกเป้าตามนิสัย", function()
	local function target(unitEnum: number, buildings: { any }): string?
		local unit = Simulation.RegisterUnit("u", unitEnum, 1, { GridX = 0, GridZ = 0 })
		return Simulation.NearestBuilding(unit, buildings)
	end
	local tree, wall = building("tree", TREE, 2, 0), building("wall", WALL, 4, 0)
	local camp, mine, turret =
		building("camp", HERO_CAMP, 8, 0), building("mine", MINE, 20, 0), building("t", TURRET, 30, 0)
	local all = { turret, mine, camp, wall, tree }
	testkit.eq(
		target(BARBARIAN, all),
		"camp",
		"ใกล้สุด ไม่นับต้นไม้กับกำแพง"
	)
	testkit.eq(target(GOBLIN, all), "mine")
	testkit.eq(target(ZOMBIE, all), "t")
	testkit.eq(target(BOMBER, all), "wall")
	testkit.eq(
		target(BOMBER, { turret, camp }),
		"camp",
		"ไม่มีที่ชอบแล้ว = ใกล้สุด"
	)
	testkit.isNil(target(GOBLIN, { tree, wall }))
end)

testkit.test("Bomber เปิดกำแพงสามชิ้นแล้วตาย", function()
	local buildings = ring()
	table.insert(buildings, building("m", MINE, 22, 22))
	local state = newState(buildings, {}, 0)
	local unit = Simulation.DeployUnit(state, BOMBER, 1, { GridX = 10, GridZ = 23 })
	local events = run(state, 40)
	testkit.eq(standingWalls(state), 21)
	testkit.eq(unit.state, Simulation.UNIT_STATE.DIED)
	testkit.eq(events[EVENT.Unit_Died], 1)
	testkit.eq(Simulation.GetEndReason(state), "NoTroops")
end)

-- ── ยิงไกล โดนเป็นวง และบินได้ ───────────────────────────────────

testkit.test("Archer ยิงข้ามกำแพงจากข้างนอก", function()
	local buildings = ring()
	table.insert(buildings, building("m", MINE, 22, 22))
	local state = newState(buildings, {})
	local unit = Simulation.DeployUnit(state, ARCHER, 1, { GridX = 10, GridZ = 23 })
	run(state, 100)
	testkit.eq(unit.Position.GridX, 18)
	testkit.eq(standingWalls(state), 24)
	testkit.ok(state.Buildings[1].Hp < state.Buildings[1].MaxHp)
end)

testkit.test(
	"Wizard โดนตึกที่ติดกันด้วย แต่ไม่โดนหลังที่ห่างออกไป",
	function()
		local near, beside, far = building("a", MINE, 20, 10), building("b", MINE, 20, 13), building("c", MINE, 20, 17)
		local state = newState({ near, beside, far }, {})
		Simulation.DeployUnit(state, WIZARD, 1, { GridX = 17, GridZ = 12 })
		run(state, 1)
		testkit.eq(near.Hp, near.MaxHp - damageOf(WIZARD))
		testkit.eq(beside.Hp, beside.MaxHp - damageOf(WIZARD))
		testkit.eq(far.Hp, far.MaxHp)
	end
)

testkit.test(
	"Mortar โดนทั้งกลุ่มบนพื้น ไม่โดนตัวที่ชิดป้อมหรือตัวที่บิน",
	function()
		local close, first, second = goblin("close", 14, 11), goblin("first", 18, 11), goblin("second", 19, 12)
		local above = Simulation.RegisterUnit("above", GARGOYLE, 1, { GridX = 18, GridZ = 12 })
		above.WalkSpeed = 0
		local mortar = building("t", MORTAR, 10, 10)
		local state = newState({ mortar }, { close, first, second, above })
		local events = run(state, 40)
		testkit.eq(events[EVENT.Building_Attack], 1)
		testkit.eq(first.Hp, 100 - mortar.Damage)
		testkit.eq(second.Hp, 100 - mortar.Damage)
		testkit.eq(close.Hp, 100)
		testkit.eq(above.Hp, above.MaxHp)
	end
)

testkit.test(
	"ตัวบินข้ามกำแพง ป้อมพื้นยิงไม่ถึง ป้อมอากาศยิงได้",
	function()
		local buildings = ring()
		table.insert(buildings, building("m", MINE, 22, 22))
		table.insert(buildings, building("t", TURRET, 14, 26))
		local state = newState(buildings, {})
		local unit = Simulation.DeployUnit(state, GARGOYLE, 1, { GridX = 10, GridZ = 21 })
		unit.TargetId = "m"
		run(state, 60)
		testkit.eq(standingWalls(state), 24)
		testkit.ok(
			state.Buildings[1].Hp < state.Buildings[1].MaxHp,
			"ถึงเหมืองข้างในแล้ว"
		)
		testkit.eq(unit.Hp, unit.MaxHp)

		for _, defence in { ARCHER_TOWER, SKY_BALLISTA } do
			local flying = Simulation.RegisterUnit("u", GARGOYLE, 1, { GridX = 16, GridZ = 11 })
			flying.WalkSpeed = 0
			run(newState({ building("t", defence, 10, 10) }, { flying }), 1)
			testkit.ok(flying.Hp < flying.MaxHp, `ป้อม {defence}`)
		end
		local walking = goblin("g", 16, 11)
		run(newState({ building("t", SKY_BALLISTA, 10, 10) }, { walking }), 30)
		testkit.eq(walking.Hp, 100)
	end
)

-- ── เวทมนตร์และกับดัก ────────────────────────────────────────────

testkit.test(
	"Lightning โดนตึกทุกหลังในวงครั้งเดียว วางทับตึกได้",
	function()
		local mine, wall, far = building("m", MINE, 10, 10), building("w", WALL, 14, 11), building("f", MINE, 15, 10)
		local state = newState({ mine, wall, far }, {}, 0)
		testkit.eq(Simulation.CanDeploy(state, 12, 11), false)
		testkit.eq(Simulation.CanDeploy(state, 12, 11, LIGHTNING), true)
		testkit.eq(Simulation.CanDeploy(state, 51, 11, LIGHTNING), false)
		testkit.isNil(Simulation.DeployUnit(state, LIGHTNING, 1, { GridX = 12, GridZ = 11 }))
		run(state, 20)
		testkit.eq(mine.Hp, mine.MaxHp - damageOf(LIGHTNING))
		testkit.eq(wall.Hp, wall.MaxHp - damageOf(LIGHTNING))
		testkit.eq(far.Hp, far.MaxHp)
		testkit.eq(#state.Units, 0)
		testkit.eq(Simulation.GetEndReason(state), "NoTroops")
	end
)

testkit.test(
	"Healing รักษาเฉพาะตัวในวงที่ยังไม่ตาย ไม่เกินเลือดเต็ม",
	function()
		local weak, fresh, dead, outside = goblin("a", 5, 5), goblin("b", 5, 6), goblin("c", 5, 5), goblin("d", 10, 5)
		weak.Hp, fresh.Hp, dead.Hp, outside.Hp = 10, 95, 0, 10
		local state = newState({ building("m", MINE, 40, 40) }, { weak, fresh, dead, outside })
		Simulation.DeployUnit(state, HEALING, 1, { GridX = 5, GridZ = 5 })
		run(state, 30)
		testkit.eq(weak.Hp, 58)
		testkit.eq(fresh.Hp, 100)
		testkit.eq(dead.state, Simulation.UNIT_STATE.DIED)
		testkit.eq(dead.Hp, 0)
		testkit.eq(outside.Hp, 10)
		run(state, 200)
		testkit.eq(weak.Hp, 100)
	end
)

testkit.test(
	"Rage: ตีแรงขึ้นและวิ่งเร็วขึ้น จนหมดเวลา",
	function()
		local mine = building("m", MINE, 10, 10)
		local fighter = goblin("g", 13, 10)
		local state = newState({ mine }, { fighter })
		Simulation.DeployUnit(state, RAGE, 1, { GridX = 13, GridZ = 10 })
		run(state, 80)
		testkit.eq(mine.Hp, mine.MaxHp - 8 * 30)
		run(state, 10)
		testkit.eq(mine.Hp, mine.MaxHp - 8 * 30 - 20, "หมดฤทธิ์แล้ว")

		state = newState({ building("m", MINE, 30, 10) }, {})
		local zombie = Simulation.DeployUnit(state, ZOMBIE, 1, { GridX = 5, GridZ = 10 })
		Simulation.DeployUnit(state, RAGE, 1, { GridX = 8, GridZ = 10 })
		run(state, 30)
		testkit.eq(
			zombie.Position.GridX,
			9,
			"ปกติ 3 ช่องใน 3 วินาที เร็วขึ้นครึ่งหนึ่ง = 4 ช่องกว่า"
		)
	end
)

testkit.test(
	"กับดัก: ซ่อนอยู่ ระเบิดครั้งเดียวใส่ตัวที่เดินบนพื้น",
	function()
		local trap, mine = building("trap", TRAP, 15, 11), building("m", MINE, 20, 10)
		local state = newState({ trap, mine }, {})
		testkit.eq(
			Simulation.CanDeploy(state, 15, 11),
			true,
			"พื้นที่วางทหารไม่บอกใบ้"
		)

		local above = Simulation.DeployUnit(state, GARGOYLE, 1, { GridX = 13, GridZ = 11 })
		run(state, 60)
		testkit.eq(trap.Hp, trap.MaxHp)
		above.Hp = 0

		local first = Simulation.DeployUnit(state, GOBLIN, 1, { GridX = 11, GridZ = 11 })
		local second = Simulation.DeployUnit(state, GOBLIN, 1, { GridX = 11, GridZ = 11 })
		local events = run(state, 20)
		testkit.eq(events[EVENT.Building_Attack], 1)
		testkit.eq(events[EVENT.Building_Destroyed], 1)
		testkit.eq(first.Hp, 40)
		testkit.eq(second.Hp, 40)
		testkit.eq(Simulation.GetResult(state, "TimeUp").DestroyedPercent, 0, "กับดักไม่นับ")

		local unfinished = Simulation.RegisterBuilding("trap", 15, 11, TRAP, 0, 2e9, 0)
		local walker = Simulation.RegisterUnit("u", GOBLIN, 1, { GridX = 15, GridZ = 11 })
		run(newState({ unfinished, building("m", MINE, 20, 10) }, { walker }), 5)
		testkit.eq(walker.Hp, 100, "ยังสร้างไม่เสร็จ")
	end
)

testkit.test(
	"เวทมนตร์และระเบิดของทหารไม่ทำลายกับดัก",
	function()
		local trap = building("trap", TRAP, 10, 10)
		local state = newState({ trap, building("m", MINE, 11, 10) }, {})
		Simulation.DeployUnit(state, LIGHTNING, 1, { GridX = 10, GridZ = 10 })
		Simulation.DeployUnit(state, WIZARD, 1, { GridX = 11, GridZ = 7 })
		run(state, 1)
		local mine = state.Buildings[1]
		testkit.eq(mine.Hp, mine.MaxHp - damageOf(LIGHTNING) - damageOf(WIZARD))
		testkit.eq(trap.Hp, trap.MaxHp)
	end
)

-- ── ดาว / เปอร์เซ็นต์ ────────────────────────────────────────────

local function score(destroyed: { number }, standing: { number }): any
	local buildings = {}
	for i, enum in destroyed do
		local b = building(`d{i}`, enum, 0, 0)
		b.Hp = 0
		table.insert(buildings, b)
	end
	for i, enum in standing do
		table.insert(buildings, building(`s{i}`, enum, 0, 0))
	end
	return Simulation.GetResult(newState(buildings, {}), "TimeUp")
end

local function expect(result: any, percent: number, stars: number)
	testkit.eq(result.DestroyedPercent, percent, "percent")
	testkit.eq(result.Stars, stars, "stars")
	testkit.eq(result.Reason, "TimeUp")
end

testkit.test("ไม่ถึงครึ่ง = 0 ดาว", function()
	expect(score({ MINE }, { NEXUS, HERO_CAMP }), 33, 0)
end)

testkit.test("ครึ่งพอดี = 1 ดาว", function()
	expect(score({ MINE }, { NEXUS }), 50, 1)
end)

testkit.test(
	"Nexus แตกอย่างเดียว = 1 ดาว, รวมครึ่งฐาน = 2 ดาว",
	function()
		expect(score({ NEXUS }, { MINE, HERO_CAMP }), 33, 1)
		expect(score({ NEXUS, MINE }, { HERO_CAMP }), 66, 2)
	end
)

testkit.test("พังหมด = 3 ดาว แม้ฐานไม่มี Nexus", function()
	expect(score({ NEXUS, MINE }, {}), 100, 3)
	expect(score({ MINE }, {}), 100, 3)
end)

testkit.test(
	"สิ่งกีดขวางไม่นับคะแนน และไม่ขวางการชนะ",
	function()
		expect(score({ TREE, LOG }, { NEXUS, MINE }), 0, 0)
		expect(score({ NEXUS, MINE }, { TREE, LOG }), 100, 3)

		local mine = building("m", MINE, 10, 10)
		mine.Hp = 0
		testkit.eq(Simulation.GetEndReason(newState({ mine, building("t", TREE, 0, 0) }, {})), "AllDestroyed")
		testkit.isNil(Simulation.GetEndReason(newState({ building("t", TREE, 0, 0) }, {})))
	end
)

testkit.test(
	"ป้อมที่กำลังสร้างหรืออัปเกรดยืนอยู่แต่ไม่ยิง",
	function()
		local ready = Simulation.RegisterBuilding("a", 0, 0, TURRET, 2, 0, 0)
		local upgrading = Simulation.RegisterBuilding("b", 0, 0, TURRET, 2, 2e9, 0)
		local new = Simulation.RegisterBuilding("c", 0, 0, TURRET, 0, 2e9, 0)
		testkit.eq(ready.Damage, BuildingConfig:GetBuildingData("ArcaneTurret", 2).Damage)
		testkit.eq(upgrading.Damage, 0)
		testkit.eq(upgrading.Hp, ready.Hp)
		testkit.eq(new.Damage, 0)
		testkit.eq(new.Hp, building("d", TURRET, 0, 0).MaxHp)
	end
)

-- ── ฮีโร่ที่เฝ้าฐาน ──────────────────────────────────────────────
-- ค่ายอยู่ที่ (20,20) ฮีโร่ยืนรอที่มุมข้างนอก (19,19) และเฝ้ารัศมี 8 ช่อง
local function guarded(others: { any }, camp: any?): (any, any)
	table.insert(others, camp or building("camp", HERO_CAMP, 20, 20))
	local state = Simulation.NewState(others, GUARDS)
	return state, state.Guards[1]
end

local function at(unit: any): string
	return `{unit.Position.GridX},{unit.Position.GridZ}`
end

testkit.test(
	"ฮีโร่เฝ้าฐาน: รออยู่ข้างค่าย ออกไปตีคนที่เข้ามาใกล้ แล้วเดินกลับ",
	function()
		local state, guard = guarded({})
		run(state, 30)
		testkit.eq(at(guard), "19,19")
		testkit.eq(guard.state, Simulation.UNIT_STATE.IDLE)

		local intruder = Simulation.DeployUnit(state, BARBARIAN, 1, { GridX = 12, GridZ = 19 })
		run(state, 15)
		testkit.eq(guard.TargetId, intruder.UnitId)
		testkit.ok(at(guard) ~= "19,19", "ออกไปหา")
		local events = run(state, 60)
		testkit.eq(events[EVENT.Unit_Died], 1)
		testkit.eq(intruder.Hp, 0)
		testkit.ok(guard.Hp < 800, "คนบุกสู้กลับ")
		testkit.eq(state.Buildings[1].Hp, state.Buildings[1].MaxHp, "ยังไม่ถึงค่าย")
		run(state, 40)
		testkit.eq(at(guard), "19,19")
		testkit.eq(guard.state, Simulation.UNIT_STATE.IDLE)
	end
)

testkit.test(
	"ฮีโร่เฝ้าฐาน: ไม่สนใจคนที่อยู่ไกลหรือบินอยู่ และไม่ตามออกไปนอกเขต",
	function()
		local state, guard = guarded({ building("far", MINE, 5, 19) })
		local far = Simulation.DeployUnit(state, BARBARIAN, 1, { GridX = 4, GridZ = 19 })
		local flying = Simulation.DeployUnit(state, GARGOYLE, 1, { GridX = 19, GridZ = 18 })
		run(state, 50)
		testkit.eq(at(guard), "19,19")
		testkit.eq(guard.Hp, 800)
		testkit.eq(far.Hp, far.MaxHp)
		testkit.eq(flying.Hp, flying.MaxHp)

		-- วิ่งผ่านเขตไป: ไล่ได้แค่ในเขต
		local runner = Simulation.DeployUnit(state, GOBLIN, 1, { GridX = 14, GridZ = 14 })
		runner.Hp, runner.MaxHp = 100000, 100000
		local wasChased = false
		for _ = 1, 200 do
			Simulation.stepTick(state)
			wasChased = wasChased or guard.TargetId == runner.UnitId
			local dx, dz = guard.Position.GridX - 19, guard.Position.GridZ - 19
			testkit.ok(math.max(math.abs(dx), math.abs(dz)) <= 8, at(guard))
		end
		testkit.ok(wasChased)
	end
)

testkit.test(
	"ฮีโร่เฝ้าฐาน: ข้ามกำแพงตัวเองได้ แต่เดินอ้อมตึก",
	function()
		local buildings = { building("mine", MINE, 15, 18) } -- ขวางทางตรงไปหาคนบุก
		for x = 17, 25 do
			for z = 17, 25 do
				if x == 17 or x == 25 or z == 17 or z == 25 then
					if x ~= 17 or z < 18 or z > 20 then
						table.insert(buildings, building(`w{x}_{z}`, WALL, x, z))
					end
				end
			end
		end
		local state, guard = guarded(buildings)
		local intruder = Simulation.DeployUnit(state, ARCHER, 1, { GridX = 12, GridZ = 19 })
		intruder.Damage = 0
		for _ = 1, 60 do
			Simulation.stepTick(state)
			local x, z = guard.Position.GridX, guard.Position.GridZ
			testkit.ok(x < 15 or x > 17 or z < 18 or z > 20, `ทะลุเหมือง {x},{z}`)
		end
		testkit.eq(intruder.Hp, 0)
		testkit.eq(standingWalls(state), 29)
	end
)

testkit.test(
	"ฮีโร่เฝ้าฐาน: ตัวที่มีเป้าในใจไม่หยุดสู้ด้วย",
	function()
		local state, guard = guarded({ building("mine", MINE, 15, 18) })
		local goblin = Simulation.DeployUnit(state, GOBLIN, 1, { GridX = 14, GridZ = 19 })
		run(state, 60)
		testkit.eq(goblin.Hp, 0)
		testkit.eq(guard.Hp, guard.MaxHp)
		testkit.ok(
			state.Buildings[2].Hp < state.Buildings[2].MaxHp,
			"ตีเหมืองไปเรื่อยๆ จนตาย"
		)
	end
)

testkit.test(
	"ฮีโร่เฝ้าฐาน: ตายแล้วประกาศครั้งเดียว ไม่มีผลกับดาวและการจบ",
	function()
		local state, guard = guarded({})
		state.TroopsLeft = 0
		guard.Hp = 1
		Simulation.DeployUnit(state, BARBARIAN, 1, { GridX = 18, GridZ = 19 }).Hp = 1000
		testkit.eq(run(state, 100)[EVENT.Unit_Died], 1)
		testkit.eq(guard.state, Simulation.UNIT_STATE.DIED)
		testkit.eq(Simulation.GetEndReason(state), nil)
		testkit.eq(Simulation.GetResult(state, "GiveUp").DestroyedPercent, 0)

		state, guard = guarded({})
		state.Buildings[1].Hp = 0
		testkit.eq(Simulation.GetEndReason(state), "AllDestroyed", "ยังยืนอยู่ก็แพ้")
	end
)

testkit.test("ฮีโร่เฝ้าฐาน: ที่ยืนรอ", function()
	testkit.eq(
		#Simulation.NewState({ building("mine", MINE, 20, 20) }, GUARDS).Guards,
		0,
		"ไม่มีค่าย"
	)
	local _, guard = guarded({}, building("camp", HERO_CAMP, 0, 0))
	testkit.ok(guard.Position.GridX >= 0 and guard.Position.GridZ >= 0, at(guard))
	testkit.ok(at(guard) ~= "0,0", "ไม่ทับค่าย")

	local size = BuildingConfig:GetBuildingDimensionByEnum(HERO_CAMP).Length
	local walls = {}
	for x = 19, 20 + size do
		for z = 19, 20 + size do
			if x == 19 or z == 19 or x == 20 + size or z == 20 + size then
				table.insert(walls, building(`w{x}_{z}`, WALL, x, z))
			end
		end
	end
	local _, squeezed = guarded(walls)
	testkit.eq(at(squeezed), "20,20", "ล้อมมิด = ยืนบนค่าย")
end)

-- ── ทหารและป้อมชุดใหม่ ───────────────────────────────────────────
testkit.test("Airship ไปลอยเหนือป้อมแล้วทิ้งระเบิด", function()
	local mine, turret, beside = building("a", MINE, 10, 10), building("t", TURRET, 30, 10), building("w", WALL, 29, 11)
	local state = newState({ mine, turret, beside }, {})
	local airship = Simulation.DeployUnit(state, AIRSHIP, 1, { GridX = 8, GridZ = 11 })
	run(state, 150)
	testkit.eq(
		at(airship),
		"30,11",
		"ข้ามเหมืองที่อยู่ใกล้กว่าไป"
	)
	testkit.eq(mine.Hp, mine.MaxHp)
	testkit.ok(turret.Hp < turret.MaxHp)
	testkit.ok(beside.Hp < beside.MaxHp, "โดนของข้างๆ ด้วย")
	testkit.eq(airship.Hp, airship.MaxHp, "ป้อมพื้นยิงไม่ถึง")
end)

testkit.test(
	"Storm Spire โดนทั้งฝูงที่บิน ไม่โดนตัวบนพื้น",
	function()
		local spire = building("s", STORM_SPIRE, 10, 10)
		local state = newState({ spire, building("m", MINE, 40, 40) }, {})
		local units = {}
		for index, enum in { GARGOYLE, WYVERN, AIRSHIP, OGRE } do
			units[index] = Simulation.DeployUnit(state, enum, 1, { GridX = 16, GridZ = 10 + index })
			units[index].WalkSpeed = 0
		end
		local far = Simulation.DeployUnit(state, GARGOYLE, 1, { GridX = 16, GridZ = 16 })
		far.WalkSpeed = 0
		run(state, 1)
		for index = 1, 3 do
			testkit.eq(units[index].Hp, units[index].MaxHp - spire.Damage, `{index}`)
		end
		testkit.eq(units[4].Hp, units[4].MaxHp)
		testkit.eq(far.Hp, far.MaxHp)
	end
)

testkit.test(
	"Mage Tower โดนทั้งกลุ่ม ทั้งบนพื้นและที่บินอยู่",
	function()
		local tower = building("t", MAGE_TOWER, 10, 10)
		local state = newState({ tower, building("m", MINE, 40, 40) }, {})
		local units = {}
		-- สองตัวแรกอยู่ช่องติดกัน ตัวที่สามห่างจากเป้าสองช่อง
		for index, enum in { OGRE, WYVERN, OGRE } do
			units[index] = Simulation.DeployUnit(state, enum, 1, { GridX = 18, GridZ = 10 + index })
			units[index].WalkSpeed = 0
		end
		run(state, 1)
		testkit.eq(units[1].Hp, units[1].MaxHp - tower.Damage)
		testkit.eq(units[2].Hp, units[2].MaxHp - tower.Damage)
		testkit.eq(units[3].Hp, units[3].MaxHp)
	end
)

testkit.test(
	"Eagle Artillery ยิงถึงมุมสนาม ทั้งพื้นและฟ้า แต่ไม่โดนตัวที่เข้ามาใกล้",
	function()
		local close, far, beside = goblin("close", 18, 11), goblin("far", 49, 49), goblin("beside", 48, 48)
		local above = Simulation.RegisterUnit("above", GARGOYLE, 1, { GridX = 49, GridZ = 48 })
		above.WalkSpeed = 0
		local eagle = building("e", EAGLE, 10, 10)
		run(newState({ eagle }, { close, far, beside, above }), 1)
		testkit.eq(close.Hp, 100)
		testkit.eq(far.Hp, 100 - eagle.Damage)
		testkit.eq(beside.Hp, 100 - eagle.Damage)
		testkit.eq(above.Hp, above.MaxHp - eagle.Damage)
	end
)

testkit.test(
	"กับดักสปริงดีดตัวเดินตัวเดียว ทุ่นลอยฟ้าโดนทั้งฝูงที่บิน อย่างละครั้ง",
	function()
		local spring, mine = building("spring", SPRING_TRAP, 10, 10), building("sky", SKY_MINE, 10, 10)
		local walkers, flyers = {}, {}
		local units = {}
		for index = 1, 2 do
			walkers[index] = Simulation.RegisterUnit(`w{index}`, OGRE, 1, { GridX = 10, GridZ = 10 })
			flyers[index] = Simulation.RegisterUnit(`f{index}`, GARGOYLE, 1, { GridX = 10, GridZ = 10 })
			walkers[index].WalkSpeed, flyers[index].WalkSpeed = 0, 0
			walkers[index].Hp, flyers[index].Hp = 5000, 5000
			table.insert(units, walkers[index])
			table.insert(units, flyers[index])
		end
		local events = run(newState({ spring, mine, building("m", MINE, 40, 40) }, units), 30)
		testkit.eq(events[EVENT.Building_Attack], 2)
		testkit.eq(walkers[1].Hp, 5000 - spring.Damage)
		testkit.eq(walkers[2].Hp, 5000)
		testkit.eq(flyers[1].Hp, 5000 - mine.Damage)
		testkit.eq(flyers[2].Hp, 5000 - mine.Damage)
	end
)

testkit.test(
	"Ember Spire แรงขึ้นเรื่อยๆ ใส่ตัวเดิม ถึงเพดาน แล้วเริ่มใหม่เมื่อเปลี่ยนเป้า",
	function()
		local spire = building("s", EMBER_SPIRE, 10, 10)
		local first, second = goblin("first", 13, 10), goblin("second", 14, 10)
		first.Hp, second.Hp = 1e6, 1e6
		local state = newState({ spire, building("m", MINE, 40, 40) }, { first, second })
		local function hits(unit: any, count: number): { number }
			local damages = {}
			while #damages < count do
				local before = unit.Hp
				Simulation.stepTick(state)
				if unit.Hp < before then
					table.insert(damages, before - unit.Hp)
				end
			end
			return damages
		end
		local damages = hits(first, 60)
		testkit.eq(damages[1], spire.Damage)
		testkit.eq(
			damages[11],
			spire.Damage * (100 + 10 * spire.HeatUp) // 100,
			"หลังยิงไป 10 นัด"
		)
		testkit.eq(damages[60], spire.Damage * 3, "ไม่เกินสามเท่า")
		testkit.eq(second.Hp, 1e6, "ทีละตัว")
		first.Hp = 0
		testkit.eq(hits(second, 1)[1], spire.Damage, "เป้าใหม่เริ่มเย็น")
	end
)

testkit.test(
	"Wind Horn ผลักทั้งฝูงที่บินถอยไปทางที่มา ไม่เจ็บ ไม่พ้นสนาม และไม่โดนตัวบนพื้น",
	function()
		local horn = building("h", WIND_HORN, 10, 10)
		local state = newState({ horn, building("m", MINE, 40, 40) }, {})
		local units = {}
		for name, at in
			{
				target = { 14, 10 },
				beside = { 15, 11 },
				alone = { 14, 17 },
				walker = { 14, 10 },
			}
		do
			local unit = Simulation.RegisterUnit(
				name,
				if name == "walker" then OGRE else GARGOYLE,
				1,
				{ GridX = at[1], GridZ = at[2] }
			)
			unit.WalkSpeed = 0
			units[name] = unit
		end
		state.Units = { units.target, units.beside, units.alone, units.walker }
		testkit.eq(run(state, horn.AttackCooldown - 1)[EVENT.Building_Attack], 1)
		testkit.eq(at(units.target), "17,10")
		testkit.eq(at(units.beside), "18,11")
		testkit.eq(at(units.alone), "14,17", "ไกลจากเป้าเกินไป")
		testkit.eq(at(units.walker), "14,10")
		testkit.eq(units.target.Hp, units.target.MaxHp)

		-- ป้อมที่ x, z เป่าตัวที่ flyerX, flyerZ แล้วไปอยู่ที่ไหน
		local function blownTo(x: number, z: number, flyerX: number, flyerZ: number, endTime: number): string
			local tower = Simulation.RegisterBuilding("h", x, z, WIND_HORN, 1, endTime, 0)
			local flyer = Simulation.RegisterUnit("f", GARGOYLE, 1, { GridX = flyerX, GridZ = flyerZ })
			flyer.WalkSpeed = 0
			run(newState({ tower, building("m", MINE, 25, 25) }, { flyer }), 1)
			return at(flyer)
		end
		testkit.eq(blownTo(1, 1, 0, 3, 0), "0,6", "ไม่พ้นขอบซ้าย")
		testkit.eq(blownTo(3, 1, 5, 0, 0), "8,0", "ไม่พ้นขอบล่าง")
		testkit.eq(blownTo(47, 47, 50, 49, 0), "50,50", "ไม่พ้นมุมบน")
		testkit.eq(blownTo(10, 10, 14, 10, 2e9), "14,10", "ยังสร้างไม่เสร็จ")
	end
)

testkit.test("the Witch calls Skeletons at once and every 7 seconds, never more than 6 alive", function()
	local WITCH, SKELETON = 18, 19
	local mine = building("mine", MINE, 40, 40)
	mine.Hp = 1e6
	local state = newState({ mine }, {})
	local witch = Simulation.DeployUnit(state, WITCH, 3, { GridX = 10, GridZ = 10 })
	witch.WalkSpeed = 0
	local function skeletons(): { any }
		local alive = {}
		for _, unit in state.Units do
			if unit.UnitEnum == SKELETON and unit.Hp > 0 then
				unit.WalkSpeed = 0
				table.insert(alive, unit)
			end
		end
		return alive
	end
	run(state, 1)
	testkit.eq(#skeletons(), 2)
	testkit.eq(skeletons()[1].UnitLevel, 3, "as strong as she is")
	run(state, 69)
	testkit.eq(#skeletons(), 2)
	run(state, 1)
	testkit.eq(#skeletons(), 4)
	run(state, 200)
	testkit.eq(#skeletons(), 6)
	skeletons()[1].Hp = 0
	run(state, 70)
	testkit.eq(#skeletons(), 6, "a new one for the one that fell")

	-- เธอล้มแล้ว: ไม่มีตัวใหม่ แต่ตัวที่ยืนอยู่สู้ต่อ การรบจึงยังไม่จบ
	state.TroopsLeft = 0
	witch.Hp = 0
	skeletons()[1].Hp = 0
	run(state, 100)
	testkit.eq(#skeletons(), 5)
	testkit.eq(Simulation.GetEndReason(state), nil)
	for _, unit in skeletons() do
		unit.Hp = 0
	end
	run(state, 1)
	testkit.eq(Simulation.GetEndReason(state), "NoTroops")
end)

-- การรบเก่าที่เก็บไว้ให้ดูย้อนหลังเล่นซ้ำด้วยกติกาปัจจุบัน: กติกาเปลี่ยนแล้วไม่บวก VERSION = ผู้เล่นเห็นภาพผิด
-- แค่เพิ่มตึกหรือทหารชนิดใหม่ (การรบเก่าไม่มีมัน): แก้ GOLDEN อย่างเดียว ถ้าเอาชนิดใหม่ออกจากลูปแล้วได้ค่าเดิม
testkit.test("กติกาเปลี่ยน ต้องบวก Simulation.VERSION", function()
	local GOLDEN = "v14: tick 383, AllDestroyed, 100%, 936016"

	-- ตึกทุกชนิดและทหารทุกชนิด ทั้ง level แรกและสูงสุด พร้อมทุกสกิลและโบนัสทุกอย่างจากไอเทม
	local buildings, deployments = {}, {}
	for enum = 1, GameEnum.BUILDINGS do
		for _, level in { 1, 5 } do
			local index = #buildings
			local found = BuildingConfig:GetBuildingDataByEnum(enum, level)
				and Simulation.RegisterBuilding(
					`{enum}_{level}`,
					2 + index % 9 * 5,
					5 + index // 9 * 5,
					enum,
					level,
					0,
					0
				)
			if found then
				table.insert(buildings, found)
			end
		end
	end
	for x = Simulation.BOUNDS.MinX, Simulation.BOUNDS.MaxX do
		table.insert(buildings, building(`wall{x}`, WALL, x, 3)) -- กั้นทั้งสนาม ต้องพังถึงจะผ่านได้
	end
	for index, enum in UnitConfig.ALL do
		for _, level in { 1, 5 } do
			for copy = 1, 4 do
				table.insert(deployments, {
					Tick = index * 10,
					UnitEnum = enum,
					UnitLevel = level,
					Position = { GridX = copy * 11 + level, GridZ = if UnitConfig.SpellOf(enum) then 5 else 0 },
				})
			end
		end
	end

	local bonus = { Hp = 12, Damage = 9, Speed = 18, Haste = 14 }
	local kits, troops = {}, #deployments
	for index, name in SkillConfig.ALL do
		local caster = SkillConfig.CasterOf(name)
		kits[caster] = kits[caster] or { Bonus = bonus, Skills = {} }
		table.insert(kits[caster].Skills, { Name = name, Level = 1 + index % 5 })
		table.insert(deployments, { Tick = #UnitConfig.ALL * 10 + index * 7, Skill = name })
	end
	local state = Simulation.NewState(
		buildings,
		{ { UnitEnum = KNIGHT, UnitLevel = 1 }, { UnitEnum = KNIGHT, UnitLevel = 5, Bonus = bonus } },
		kits
	)
	state.TroopsLeft = troops
	local hash = 0
	local result = Simulation.runMathc(state, deployments, FULL_TIME, function(events)
		for _, units in { state.Units, state.Guards } do
			for _, unit in units do
				hash = (hash * 31 + unit.Hp * 7 + unit.Position.GridX * 3 + unit.Position.GridZ) % 1000003
			end
		end
		hash = (hash * 31 + #events) % 1000003
	end)
	local fight = `v{Simulation.VERSION}: tick {state.Tick}, {result.Reason}, {result.DestroyedPercent}%, {hash}`
	testkit.eq(
		fight,
		GOLDEN,
		"การรบเดิมให้ผลไม่เหมือนเดิม: บวก Simulation.VERSION แล้วแก้ GOLDEN ให้ตรง"
	)
end)

process.exit(testkit.run())
