--!nonstrict
-- ฝึกทหารผ่านหน้าจอจริง และการเสียทหารตอน raid

local process = require("@lune/process")
local testkit = require("./testkit")
local World = require("./world")
local test, eq, ok = testkit.test, testkit.eq, testkit.ok

local MINES = { a = { 10, 20, 10, 1, 0, 0 }, b = { 20, 20, 10, 1, 0, 0 } }

local function player(save, options)
	local world = World.new(options)
	world:rival(8, { PlayerBuildings = MINES })
	world:save(7, save or {})
	local server = world:server()
	return server:join({ UserId = 7, Name = "Me" }, options), world, server
end

local function train(me, unit: string, count: number?)
	for _ = 1, count or 1 do
		me:press(unit, "TroopTraining")
	end
	me.world:step(0.5)
end

local function inSync(me)
	me.world:step(0.5)
	me.world:check()
	local shown = me:controller("PlayerDataController"):Get("Troops")
	eq(#shown, #me:data().Troops, "troops on the client")
	eq(me:controller("PlayerDataController"):Get("Aethers"), me:data().Aethers)
end

test("no troops: the raid button opens training instead", function()
	local me, world = player()
	local asked = me:record("C2S_REQUEST_FINDING_RAID")
	eq(me:sees("You need troops"), nil)
	me:press("Test_Raid")
	world:step(1)
	eq(#asked, 0)
	ok(me:sees("You need troops to raid"))
	train(me, "Goblin")
	world:step(4)
	eq(me:search().IsPractice, false)
	eq(me:sees("Army"), nil, "training is hidden during a raid")
	inSync(me)
end)

test("train with the buttons, wait, raid, and the used troops are gone", function()
	local me, world = player()
	local money = me:data().Aethers
	me:press("Open", "TroopTraining")
	train(me, "Goblin", 3)
	train(me, "Barbarian")
	eq(me:data().Aethers, money - 25)
	ok(me:sees("Goblin: 0 ready, 3 training"))
	ok(me:sees("4/35 troops"))
	world:step(20)
	ok(me:sees("Goblin: 3 ready"))
	ok(me:sees("Barbarian: 1 ready"))
	me:press("Close", "TroopTraining")
	me:search()
	me:deploy(1, 2, 2)
	world:step(0.5)
	eq(#me:data().Troops, 3)
	me:press("Btn", "GiveUpframe")
	world:step(3)
	ok(me:sees("Army 3/35"))
	inSync(me)
end)

test("a full army, no money and unknown units cost nothing", function()
	local me, world = player({ Troops = World.army(33) })
	for _ = 1, 10 do
		me:forge("C2S_TRAIN_TROOP", { UnitEnum = 1 })
	end
	eq(#me:data().Troops, 35)
	eq(me:data().Aethers, 490)
	inSync(me)

	me, world = player({ Aethers = 12 })
	for unitEnum = 0, 255 do
		me.zap.C2S_TRAIN_TROOP.Fire({ UnitEnum = unitEnum })
	end
	world:step(1)
	eq(#me:data().Troops, 1)
	inSync(me)
end)

test("training continues while offline", function()
	local me, world, server = player()
	me:press("Open", "TroopTraining")
	train(me, "Zombie", 10)
	server:leave(me)
	world:step(300)
	me = server:join({ UserId = 7, Name = "Me" })
	me:press("Open", "TroopTraining")
	world:step(1)
	ok(me:sees("Zombie: 10 ready"), me:sees("Zombie:"))
	inSync(me)
end)

test("a wrong clock on the player's device does not matter", function()
	for _, skew in { -300, 300 } do
		local me, world = player(nil, { skew = skew })
		me:press("Open", "TroopTraining")
		train(me, "Goblin")
		ok(me:sees("Goblin: 0 ready, 1 training"), `skew {skew}`)
		world:step(3)
		ok(me:sees("Goblin: 1 ready"), `skew {skew}`)
	end
end)

test("quitting in the middle of a raid does not give troops back", function()
	local me, world, server = player({ Troops = World.army(5) })
	me:search()
	me:deploy(1, 2, 2)
	me:deploy(1, 2, 3)
	world:step(0.5)
	server:leave(me)
	world:step(20)
	eq(#world:saved(7).Troops, 3)
	world:check()
end)

test("first raid: train ten goblins with the starting money, win, end up richer", function()
	local me, world = player()
	local aethers, crystals = me:data().Aethers, me:data().Crystals
	local ended = me:record("LOCAL_RAID_ENDED")
	me:press("Open", "TroopTraining")
	train(me, "Goblin", 10)
	world:step(25)
	me:search()
	for index = 0, 9 do
		me:deploy(1, if index < 5 then 8 else 18, 20 + index % 3)
	end
	for _ = 1, 3000 do
		if #ended > 0 then
			break
		end
		world:step(0.1)
	end
	world:step(1)
	eq(ended[1].Stars, 3)
	eq(me:data().Aethers, aethers - 50 + 300)
	eq(me:data().Crystals, crystals + 300)
	inSync(me)
end)

process.exit(testkit.run())
