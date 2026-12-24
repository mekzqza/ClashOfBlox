--!nonstrict
--[[
	บทเรียนช่วงแรก เล่นจริงตั้งแต่เซฟว่างจนจบ
		lune run tests/Tutorial.test.luau
]]
local process = require("@lune/process")
local testkit = require("./testkit")
local World = require("./world")
local test, eq, ok = testkit.test, testkit.eq, testkit.ok

local GOBLIN, NEXUS, TURRET, SIPHON, MINE = 1, 1, 2, 9, 10

-- ชื่อปุ่มที่ถูกล้อมกรอบอยู่; ต้องมีไม่เกินหนึ่ง
local function pointed(me): string?
	local names = {}
	for _, instance in me.gui:GetDescendants() do
		if instance.Name == "TutorialHint" then
			table.insert(names, instance.Parent.Name)
		end
	end
	ok(#names <= 1, table.concat(names, ", "))
	return names[1]
end

test(
	"ผู้เล่นใหม่เล่นตามบทเรียนจนจบได้จริง",
	function()
		local world = World.new()
		world:rival(8, { PlayerBuildings = { mine = { 20, 20, MINE, 1, 0, 0 } } })
		local me = world:server():join({ UserId = 7, Name = "Me" })
		eq(me:data().Gems, 50)

		-- 1: ตึกจากร้าน
		ok(me:sees("Getting started 1/5"))
		eq(pointed(me), "BuildingShop")
		me:press("BuildingShop")
		world:step(0.1)
		eq(pointed(me), "AetherSiphon", "the shop is open")
		me:press("MainButton", "AetherSiphon")
		world:step(0.1)
		eq(pointed(me), "ConfirmBnt", "choosing the place")
		me:controller("BuildingController"):_moveTo(5, 5)
		me:press("ConfirmBnt")
		world:step(0.5)

		-- 2: ทหาร
		ok(me:sees("Getting started 2/5"))
		eq(pointed(me), "Army")
		me:press("Army")
		for _ = 1, 15 do
			me:pressRow("Goblin", "5 Aethers")
			world:step(0.2)
		end

		-- 3: raid
		ok(me:sees("Getting started 3/5"))
		eq(pointed(me), "RaidButton")
		world:step(35)
		me:search()
		ok(me:sees("tap the ground"), "still visible in the raid")
		eq(pointed(me), "Troopcard")
		for z = 15, 29 do
			me:deploy(GOBLIN, 12, z)
		end
		for _ = 1, 600 do
			world:step(0.1)
			if not me:controller("BattleController"):IsAway() then
				break
			end
		end
		world:step(1)
		eq(me:data().Raids, 1)
		me:press("Return Home")

		-- 4: ป้อม
		ok(me:sees("Getting started 4/5"))
		me:place("ArcaneTurret", 30, 30)
		world:step(0.5)

		-- 5: Nexus
		ok(me:sees("Getting started 5/5"))
		eq(pointed(me), nil)
		me:give("Crystals", 1500)
		me:clickBuilding("n2")
		me:press("Upgrade")
		world:step(130)
		eq(me:sees("Getting started"), nil)
		eq(pointed(me), nil)
		local wins = 0
		for _, sound in me.sounds do
			wins += if sound.Name == "Win" then 1 else 0
		end
		eq(wins, 2, "one for the raid, one for finishing")
		world:check()
	end
)

test(
	"คนที่ทำครบแล้วไม่เห็นอะไรเลย แม้แต่คำชม",
	function()
		local me, world = World.solo({
			Raids = 3,
			PlayerBuildings = {
				nexus = { 20, 20, NEXUS, 2, 0, 0 },
				turret = { 5, 5, TURRET, 1, 0, 0 },
				siphon = { 5, 10, SIPHON, 1, 0, 0 },
			},
		})
		eq(me:sees("Getting started"), nil)
		eq(me:sees("Well done"), nil)
		eq(pointed(me), nil)
		world:check()
	end
)

test(
	"ปิดเองได้ และไม่รกจอตอน raid ถ้าขั้นนั้นไม่เกี่ยวกับ raid",
	function()
		local world = World.new()
		world:rival(8, { PlayerBuildings = { mine = { 20, 20, MINE, 1, 0, 0 } } })
		world:save(7, { Troops = World.army(3), Raids = 0 })
		local me = world:server():join({ UserId = 7, Name = "Me" })
		ok(me:sees("Getting started 1/5"))
		me:search()
		world:step(1.5)
		eq(me:sees("Getting started"), nil, "step 1 has nothing to do with raids")
		eq(pointed(me), nil)
		me:press("Btn", "GiveUpframe")
		world:step(0.1)
		ok(me:sees("Getting started 1/5"))
		eq(me:data().Raids, 0, "only looked at the base")

		me:press("Hide")
		world:step(3)
		eq(me:sees("Getting started"), nil)
		eq(pointed(me), nil)
		world:check()
	end
)

process.exit(testkit.run())
