--!nonstrict
--[[
	บทเรียนช่วงแรก เล่นจริงตั้งแต่เซฟว่างจนจบ
		lune run tests/Tutorial.test.luau
]]
local process = require("@lune/process")
local testkit = require("./testkit")
local World = require("./world")
local test, eq, ok = testkit.test, testkit.eq, testkit.ok

local GOBLIN, NEXUS, TURRET, CAMP, SIPHON, MINE = 1, 1, 2, 7, 9, 10

-- ชื่อปุ่มที่เห็นอยู่และถูกล้อมกรอบ หรือ id ของตึกที่มีมือชี้; ต้องมีไม่เกินหนึ่ง
local function pointed(me): string?
	local names = {}
	for _, button in me:buttons() do
		if button:FindFirstChild("TutorialHint") then
			table.insert(names, button.Name)
		end
	end
	for _, screen in me.gui:GetChildren() do
		if screen.Name == "TutorialHand" then
			for id, building in me:controller("BuildingStore"):GetBuildings() do
				if screen.Adornee:IsDescendantOf(building.BuildingModel) then
					table.insert(names, id)
				end
			end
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

		-- 1: เหมืองที่มีมาตั้งแต่แรก
		ok(me:sees("Getting started 1/10", "Tap the Crystal Mine"))
		eq(pointed(me), "n4")
		me:clickBuilding("n4")
		world:step(0.5)
		eq(me:data().Crystals, 600, "the first mine is full")

		-- 2: ตึกจากร้าน
		ok(me:sees("Getting started 2/10"))
		eq(pointed(me), "BuildingShop")
		me:press("BuildingShop")
		world:step(0.1)
		eq(pointed(me), "AetherSiphon", "the shop is open")
		me:press("AetherSiphon", "Shop")
		world:step(0.1)
		eq(pointed(me), "ConfirmBnt", "choosing the place")
		me:controller("BuildingController"):_moveTo(5, 5)
		me:press("ConfirmBnt")
		world:step(0.5)

		-- 3: ทหาร
		ok(me:sees("Getting started 3/10"))
		eq(pointed(me), "Army")
		me:press("Army", "Menu")
		world:step(0.1)
		eq(pointed(me), "Goblin")
		for _ = 1, 15 do
			me:press("Goblin", "Your Army")
			world:step(0.2)
		end

		-- 4: raid
		ok(me:sees("Getting started 4/10"))
		eq(pointed(me), "My army", "the window is still open")
		me:press("My army", "Your Army")
		world:step(0.1)
		eq(pointed(me), "Attack!")
		me:press("Close", "Your Army")
		eq(pointed(me), "RaidButton")
		world:step(35)
		me:search()
		ok(me:sees("tap the ground"), "still visible in the raid")
		eq(pointed(me), "Troopcard")
		for z = 15, 29 do
			me:deploy(GOBLIN, 12, z)
		end
		for _ = 1, 1300 do -- raid ยาวได้ถึง 120 วินาที
			world:step(0.1)
			if not me:controller("BattleController"):IsAway() then
				break
			end
		end
		world:step(1)
		eq(me:data().Raids, 1)
		me:press("Return home")

		-- 5: ไอเทมที่เพิ่งเจอ
		ok(me:sees("Getting started 5/10"))
		eq(pointed(me), "Bag")
		me:press("Bag", "Menu")
		world:step(0.1)
		eq(pointed(me), "Give Goblin")
		me:press("Give Goblin")
		world:step(0.5)
		me:press("Close", "Your Bag")

		-- 6: ป้อม
		ok(me:sees("Getting started 6/10"))
		me:place("ArcaneTurret", 30, 30)
		world:step(0.5)

		-- 7: Nexus ชี้เมื่อเงินพอแล้วเท่านั้น และเลิกชี้เมื่อกดไปแล้ว
		ok(me:sees("Getting started 7/10"))
		me:give("Crystals", 500)
		eq(pointed(me), nil)
		me:give("Crystals", 1500)
		eq(pointed(me), "n2")
		me:clickBuilding("n2")
		me:press("Upgrade")
		world:step(1)
		eq(pointed(me), nil)
		world:step(130)

		-- 8: ค่ายฮีโร่
		ok(me:sees("Getting started 8/10", "Knight"))
		me:give("Aethers", 2000)
		eq(pointed(me), "n1")
		me:clickBuilding("n1")
		me:press("Upgrade")
		world:step(60)
		eq(me:data().PlayerBuildings.n1[4], 2)
		eq(me:sees("Getting started"), nil)
		eq(pointed(me), nil)
		local wins = 0
		for _, sound in me.sounds do
			wins += if sound.Name == "Win" then 1 else 0
		end
		eq(wins, 2, "one for the raid, one for finishing")

		-- 9: มาทีหลัง เมื่อเป็นแม่ทัพแล้ว
		me:give("Moonstones", 3) -- raid ข้างบนอาจได้ไม่ครบสามดาว
		me:give("PlayerBuildings.n1", { 18, 24, CAMP, 3, 0, 0 })
		me:give("PlayerBuildings.n2", { 23, 20, NEXUS, 3, 0, 0 })
		me:give("Aethers", 2000)
		world:step(0.1)
		ok(me:sees("Getting started 9/10", "Commander"))
		eq(pointed(me), "BuildingShop")
		me:press("BuildingShop")
		world:step(0.1)
		eq(pointed(me), "ArmyTab")
		me:press("ArmyTab", "Shop")
		world:step(0.1)
		eq(pointed(me), "SkillShrine")
		me:press("SkillShrine", "Shop")
		me:controller("BuildingController"):_moveTo(40, 40)
		me:press("ConfirmBnt")
		world:step(1)
		eq(me:sees("Getting started"), nil, "until it is built")
		world:step(45)

		-- 10: สุ่มที่ตึก
		ok(me:sees("Getting started 10/10"))
		local shrine = pointed(me)
		eq(me:data().PlayerBuildings[shrine][3], 47)
		me:clickBuilding(shrine)
		world:step(0.1)
		eq(pointed(me), "Skills")
		me:press("Skills", "BuildingPanel")
		world:step(0.1)
		eq(pointed(me), "Roll")
		me:press("Roll")
		world:step(3)
		eq(me:sees("Getting started"), nil)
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
				camp = { 10, 30, CAMP, 2, 0, 0 },
				n4 = { 26, 26, MINE, 1, 0, 0 }, -- เหมืองแรกที่เคยเก็บแล้ว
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
		ok(me:sees("Getting started 1/10"))
		me:search()
		world:step(1.5)
		eq(me:sees("Getting started"), nil, "step 1 has nothing to do with raids")
		eq(pointed(me), nil)
		me:giveUp()
		world:step(0.1)
		ok(me:sees("Getting started 1/10"))
		eq(me:data().Raids, 0, "only looked at the base")

		me:press("Hide")
		world:step(3)
		eq(me:sees("Getting started"), nil)
		eq(pointed(me), nil)
		world:check()
	end
)

process.exit(testkit.run())
