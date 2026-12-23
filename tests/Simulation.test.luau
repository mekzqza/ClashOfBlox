--!strict
--[[
	กติกาการรบ: ป้อมยิง, เงื่อนไขจบ, ดาว/เปอร์เซ็นต์
		lune run tests/Simulation.test.luau
]]

local process = require("@lune/process")
local testkit = require("./testkit")
local Harness = require("./harness")

local NEXUS, TURRET, TREE, HERO_CAMP, MINE, LOG = 1, 2, 4, 7, 10, 16
local GOBLIN = 1 -- Hp 100

local Simulation = Harness.new():require("ReplicatedStorage.Shared.Simulation")
local EVENT = Simulation.EVENT

local function building(id: string, enum: number, x: number, z: number): any
	local b = Simulation.RegisterBuilding(id, x, z, enum, 1, 0, 0)
	assert(b, `ไม่มี config ของตึก enum {enum}`)
	return b
end

local function goblin(id: string, x: number, z: number): any
	local u = Simulation.RegisterUnit(id, GOBLIN, 1, { GridX = x, GridZ = z })
	assert(u, "ไม่มี config ของ Goblin")
	return u
end

local function newState(buildings: { any }, units: { any }, troopsLeft: number?): any
	return { Tick = 0, Buildings = buildings, Units = units, Spells = {}, TroopsLeft = troopsLeft }
end

-- เดิน n tick โดยไม่มี flow field (ทหารยืนนิ่ง) แล้วนับ event ตามชนิด
local function run(state: any, ticks: number): { [number]: number }
	local counts = {}
	for _ = 1, ticks do
		local _, events = Simulation.stepTick(state, {})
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
	run(state, 40) -- Hp 400 / 10 ต่อ tick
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

process.exit(testkit.run())
