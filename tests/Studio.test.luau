--!nonstrict
-- เล่นครั้งแรกใน Studio (Server & Clients, 2 คน: UserId ติดลบ) ตามตาราง "play it" ใน ROADMAP.md
local process = require("@lune/process")
local testkit = require("./testkit")
local World = require("./world")
local test, eq, ok = testkit.test, testkit.eq, testkit.ok

local GOBLIN = 1

local function open(me, button: string, window: string)
	if not me.gui:FindFirstChild(window).Enabled then
		me:press(button, "Menu")
		me.world:step(1)
	end
end

local function train(me, count: number)
	open(me, "Army", "Your Army")
	me:press("Train", "Your Army")
	for _ = 1, count do
		me:pressRow("Goblin 5 Aethers")
		me.world:step(0.3)
	end
	me.world:step(count * 2)
end

local function untilHome(me)
	for _ = 1, 1300 do
		if not me:controller("BattleController"):IsAway() then
			break
		end
		me.world:step(0.1)
	end
	eq(me:controller("BattleController"):IsAway(), false, "back home")
	me.world:step(3)
end

local function fight(me, troops: number)
	for index = 1, troops do
		me:deploy(GOBLIN, 1, 3 * index)
		me.world:step(0.5)
	end
	untilHome(me)
end

-- ผู้เล่นใหม่สองคน ผ่านบทเรียนมาแล้ว และคนแรกตีคนที่สองไปแล้ว
local function firstRaid(ds: string?)
	local world = World.new({ studio = true })
	world.ds = ds
	local server = world:server()
	local one = server:join({ UserId = -1, Name = "Player1" })
	local two = server:join({ UserId = -2, Name = "Player2" })
	world:step(8)
	for _, me in { one, two } do
		ok(me:sees("Getting started 1/10"))
		me:clickBuilding("n4")
		world:step(1)
		eq(me:data().Crystals, 800, "the first mine is full")
		me:place("AetherSiphon", 5, 5)
		world:step(1)
		ok(me:sees("Getting started 3/10"))
		train(me, 15)
		ok(me:sees("Getting started 4/10"))
		eq(me:search().Target.UserId, 0, "the computer")
		fight(me, 15)
		ok(me:sees("Getting started 5/10"))
		me:give("Raids", 3) -- F2: setdata me Raids 3
	end
	train(one, 15)
	eq(one:search().Target.UserId, -2)
	fight(one, 15)
	eq(one:data().Trophies, 30)
	ok(two:sees("Player1 Won against you"))
	return world, one, two
end

test("the playtest list in the roadmap", function()
	local world, one, two = firstRaid()

	two:pressRow("Player1 Won against you", "Replay")
	world:step(1)
	ok(two:sees("This is how the raid on your base went"))
	untilHome(two)
	train(two, 5)
	open(two, "Raid log", "Raid log")
	two:pressRow("Player1 Won against you", "Revenge")
	world:step(4)
	eq(two:match().Target.UserId, -1)
	fight(two, 5)
	ok(one:sees("Player2 Won against you"))

	for _, me in { one, two } do
		me:give("Crystals", 100000)
		me:clickBuilding("n2")
		me:pressRow("Nexus, level 1", "Upgrade")
	end
	world:step(125)
	eq(one:data().PlayerBuildings.n2[4], 2)

	for x = 1, 8 do
		two:place("Wall", x, 12)
		world:step(0.2)
	end
	train(one, 5)
	local target = one:search()
	eq(target.Target.UserId, -2, "the revenge ended the shield")
	fight(one, 5)

	open(one, "Clan", "Clan")
	one:type("Start your own clan", "Bears")
	world:step(3)
	open(two, "Clan", "Clan")
	two:type("Search a clan", "Bears")
	world:step(3)
	two:pressRow("Bears", "Join")
	world:step(3)
	two:press("Ask for troops")
	world:step(3)
	train(one, 1)
	open(one, "Clan", "Clan")
	one:pressRow("Player2 needs troops", "Give")
	one:pressRow("Goblin 2 ready", "Give 1")
	world:step(5)
	ok(two:data().Troops[1].IsGift, "gifts stand in front")

	two:press("Members", "Clan")
	two:press("Leave clan")
	eq(two:data().ClanId, "Bears", "asks first")
	two:press("Leave clan")
	world:step(3)
	two:type("Start your own clan", "Foxes")
	world:step(3)
	for _, me in { one, two } do
		open(me, "Clan", "Clan")
		me:press("War", "Clan")
		world:step(1)
		me:press("Start a war")
		world:step(3)
	end
	world:step(25)
	train(one, 5)
	open(one, "Clan", "Clan")
	one:pressRow("Player2", "Attack")
	world:step(4)
	ok(one:sees("Player2", "War attack: win stars for Bears!"))
	fight(one, 5)
	ok(one:sees("% destroyed", "War attack for Bears."))
	world:check()
end)

test("a place that isn't published: everything but clans and rankings", function()
	local world, one = firstRaid("unpublished")
	open(one, "Clan", "Clan")
	one:type("Start your own clan", "Bears")
	world:step(2)
	ok(one:sees("The clan service is busy, try again"))
	eq(one:data().ClanId, "")
	world:check()
end)

process.exit(testkit.run())
