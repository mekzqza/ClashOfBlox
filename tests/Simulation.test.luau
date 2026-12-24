--!strict
--[[
	กติกาการรบ: ป้อมยิง, เงื่อนไขจบ, ดาว/เปอร์เซ็นต์, เล่นซ้ำได้ผลเดิม
		lune run tests/Simulation.test.luau
]]

local process = require("@lune/process")
local testkit = require("./testkit")
local Harness = require("./harness")

local NEXUS, TURRET, TREE, HERO_CAMP, MINE, LOG = 1, 2, 4, 7, 10, 16
local GOBLIN = 1 -- Hp 100

local Simulation = Harness.new():require("ReplicatedStorage.Shared.Simulation")
local BuildingConfig = Harness.new():require("ReplicatedStorage.Shared.BuildingConfig")
local UnitConfig = Harness.new():require("ReplicatedStorage.Shared.UnitConfig")
local EVENT = Simulation.EVENT
local FULL_TIME = Simulation.MATCH_TICKS

local function building(id: string, enum: number, x: number, z: number): any
	local b = Simulation.RegisterBuilding(id, x, z, enum, 1, 0, 0)
	assert(b, `ไม่มี config ของตึก enum {enum}`)
	return b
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
		run(newState({ building("t", TURRET, 10, 10) }, { outside, inside }), 1)
		testkit.eq(inside.Hp, 50)
		testkit.eq(outside.Hp, 100)
	end
)

testkit.test("ป้อมยิงตาม cooldown ไม่ใช่ทุก tick", function()
	local unit = goblin("u", 17, 11)
	unit.Hp = 1000
	local counts = run(newState({ building("t", TURRET, 10, 10) }, { unit }), 30)
	testkit.eq(counts[EVENT.Building_Attack], 3)
	testkit.eq(unit.Hp, 850)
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
		local state = newState({ building("t", TURRET, 10, 10) }, { first })
		run(state, 1)
		table.insert(state.Units, closer)
		run(state, 20)
		testkit.eq(closer.Hp, 1000)
		testkit.eq(first.Hp, 850)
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
	local state = newState({ mine }, { goblin("u", 13, 10) }, 5)
	testkit.isNil(Simulation.GetEndReason(state))
	run(state, 390)
	testkit.eq(mine.Hp, 10, "Goblin ตีวินาทีละ 10")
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
	{ 7, 2, 5, 22 },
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
	}
end

-- เล่นจนจบ แล้วคืนบันทึกของทุก tick (ตำแหน่ง/เลือด/เป้า/event ทั้งหมด)
local function play(buildingOrder: { number }): (string, any, any)
	local base = newBase()
	local buildings = {}
	for _, i in buildingOrder do
		table.insert(buildings, base[i])
	end

	local state = Simulation.NewState(buildings)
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
		for _, u in state.Units do
			table.insert(log, `{u.UnitId}:{u.Position.GridX},{u.Position.GridZ} hp{u.Hp} s{u.state} >{u.TargetId}`)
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
	local state = Simulation.NewState(newBase())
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
	for i, b in state.Buildings do
		testkit.eq(b.Hp, expected.Buildings[i].Hp, b.BuildingId)
	end
end

testkit.test(
	"ลำดับตึกที่ได้รับมาไม่มีผลกับการรบ",
	function()
		local expected, result = play({ 1, 2, 3, 4, 5 })
		testkit.ok(
			result.DestroyedPercent > 0,
			"ต้องมีตึกพัง ไม่งั้นเทสนี้ไม่ได้วัดอะไร"
		)
		for _, order in { { 1, 2, 3, 4, 5 }, { 5, 4, 3, 2, 1 }, { 2, 1, 4, 5, 3 }, { 3, 5, 2, 1, 4 } } do
			testkit.ok(
				play(order) == expected,
				`ลำดับ {table.concat(order, ",")} ให้ผลต่าง`
			)
		end
	end
)

testkit.test("runMathc ได้ผลเดียวกับที่ผู้เล่นเห็น", function()
	local _, expected, live = play({ 1, 2, 3, 4, 5 })
	local result, state = replay(DEPLOYS, live.Tick, #DEPLOYS)
	sameFight(state, live)
	testkit.eq(result.Reason, expected.Reason)
	testkit.eq(result.Stars, expected.Stars)
	testkit.eq(result.DestroyedPercent, expected.DestroyedPercent)
end)

testkit.test(
	"runMathc ข้ามทหารที่วางผิดช่อง แต่ทหารตัวนั้นหายไปจากกองทัพ",
	function()
		local _, _, live = play({ 1, 2, 3, 4, 5 })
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
	"ตึกพังแล้วช่องว่างทันที: วางได้ เดินผ่านได้",
	function()
		local mine = building("m", MINE, 10, 10)
		mine.Hp = 10
		local state = newState({ mine, building("n", NEXUS, 20, 10) }, {})
		testkit.eq(Simulation.CanDeploy(state, 11, 11), false)
		testkit.eq(Simulation.CanDeploy(state, 9, 11), true)
		testkit.eq(Simulation.CanDeploy(state, 51, 0), false)
		testkit.eq(Simulation.CanDeploy(state, 0, -1), false)

		local unit = Simulation.DeployUnit(state, GOBLIN, 1, { GridX = 9, GridZ = 11 })
		run(state, 1)
		testkit.eq(mine.Hp, 0)
		testkit.eq(Simulation.CanDeploy(state, 11, 11), true)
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
		testkit.eq(ready.Damage, 60)
		testkit.eq(upgrading.Damage, 0)
		testkit.eq(upgrading.Hp, ready.Hp)
		testkit.eq(new.Damage, 0)
		testkit.eq(new.Hp, 400)
	end
)

-- การรบเก่าที่เก็บไว้ให้ดูย้อนหลังเล่นซ้ำด้วยกติกาปัจจุบัน: กติกาเปลี่ยนแล้วไม่บวก VERSION = ผู้เล่นเห็นภาพผิด
testkit.test("กติกาเปลี่ยน ต้องบวก Simulation.VERSION", function()
	local GOLDEN = "v1: tick 1091, AllDestroyed, 100%, 450988"

	-- ตึกทุกชนิดและทหารทุกชนิด ทั้ง level แรกและสูงสุด
	local buildings, deployments = {}, {}
	for enum = 1, 60 do
		for _, level in { 1, 5 } do
			local index = #buildings
			local found = BuildingConfig:GetBuildingDataByEnum(enum, level)
				and Simulation.RegisterBuilding(
					`{enum}_{level}`,
					5 + index % 7 * 6,
					5 + index // 7 * 6,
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
	for index, enum in UnitConfig.ALL do
		for _, level in { 1, 5 } do
			for copy = 1, 4 do
				table.insert(deployments, {
					Tick = index * 10,
					UnitEnum = enum,
					UnitLevel = level,
					Position = { GridX = copy * 11, GridZ = level },
				})
			end
		end
	end

	local state = Simulation.NewState(buildings)
	state.TroopsLeft = #deployments
	local hash = 0
	local result = Simulation.runMathc(state, deployments, FULL_TIME, function(events)
		for _, unit in state.Units do
			hash = (hash * 31 + unit.Hp * 7 + unit.Position.GridX * 3 + unit.Position.GridZ) % 1000003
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
