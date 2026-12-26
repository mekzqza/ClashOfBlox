--!nonstrict
-- จุดเล็กๆ บนหน้าจอที่เคยพลาด: แตะโดนอะไร ปุ่มไหนกดได้เมื่อไหร่ และงานที่ต้องทำแค่ครั้งเดียวต่อเฟรม
local process = require("@lune/process")
local roblox = require("@lune/roblox")
local testkit = require("./testkit")
local World = require("./world")
local test, eq, ok = testkit.test, testkit.eq, testkit.ok
local Instance, Vector3 = roblox.Instance, roblox.Vector3
pcall(function()
	roblox.implementProperty("Humanoid", "EvaluateStateMachine", function(h)
		return h:GetAttribute("ESM")
	end, function(h, v)
		h:SetAttribute("ESM", v)
	end)
end)

test("avatar: one failed request must not last", function()
	local world = World.new({})
	world:rival(8, { PlayerBuildings = { a = { 10, 20, 10, 1, 0, 0 } } })
	world:save(7, {
		Crystals = 1000,
		Troops = World.army(5),
		PlayerBuildings = { n1 = { 18, 24, 7, 3, 0, 0 }, n2 = { 23, 20, 1, 5, 0, 0 } },
	})
	local me = world:server():join({ UserId = 7, Name = "Me" }, { settle = 0 })
	local requests, failures = 0, 1
	me.side.service("Players", {
		GetHumanoidDescriptionFromUserIdAsync = function(_, userId)
			requests += 1
			if failures > 0 then
				failures -= 1
				error("HTTP 429 (Too Many Requests)")
			end
			local description = Instance.new("HumanoidDescription")
			description.Name = `look of player {userId}`
			return description
		end,
		CreateHumanoidModelFromDescriptionAsync = function(_, description)
			local model = Instance.new("Model")
			for _, name in { "HumanoidRootPart", "Head" } do
				local p = Instance.new("Part")
				p.Name, p.Size, p.Position, p.Parent = name, Vector3.one, Vector3.zero, model
			end
			local humanoid = Instance.new("Humanoid")
			humanoid.HipHeight = 2
			humanoid.Parent = model
			Instance.new("Animator").Parent = humanoid
			model:SetAttribute("Look", if description.Name:find("look of") then "REAL" else "GREY")
			return model
		end,
	})
	world:step(3)
	local function looks()
		local list = {}
		for model in me:controller("UnitController")._bodies do
			local avatar = model:FindFirstChild("Avatar")
			if avatar then
				table.insert(list, avatar:GetAttribute("Look"))
			end
		end
		return table.concat(list, ",")
	end
	for raid = 1, 2 do
		me:search()
		me:deploy(17, 2, 40)
		world:step(1)
		me:giveUp()
		world:step(4)
		me:give("HeroReadyAt", {})
	end
	eq(looks():find("GREY"), nil, "still grey")
	eq(#world.errors, 0, table.concat(world.errors, "; "))
end)

local function placing(latency)
	local world = World.new({ latency = latency })
	world:rival(8, { PlayerBuildings = { a = { 10, 20, 10, 1, 0, 0 } } })
	world:save(7, { Crystals = 1000, Troops = World.army(5), PlayerBuildings = { n2 = { 23, 20, 1, 5, 0, 0 } } })
	local me = world:server():join({ UserId = 7, Name = "Me" })
	world:step(1)
	me.bus:Emit(me.events.LOCAL_TEST_BUILDING, "Wall")
	local building = me:controller("BuildingController")
	building:_moveTo(10, 40)
	world:step(0.1)
	return me, world, building
end

for _, seconds in { 0.1, 1 } do
	test(`tap on the new wall itself, {seconds} s`, function()
		local me, world, building = placing()
		local shift = math.cos(math.rad(61)) / math.sin(math.rad(61)) * math.sin(math.rad(45)) * 5.5
		local wall = building._session.Parts[1].Model
		me.aim = { Instance = wall.PrimaryPart, Position = wall:GetPivot().Position }
		local touch = me:hold("Touch", 10.5 * 4 + shift, 40.5 * 4 + shift)
		world:step(seconds)
		touch:up()
		me.aim = nil
		world:step(0.1)
		eq(building:CountNewWalls(), 1, "walls after a tap on the wall")
		-- the grass still works, before and after
		local moved = me:_cameraMoved()
		touch = me:hold("Touch", 15.5 * 4 - moved.X, 40.5 * 4 - moved.Z)
		world:step(0.1)
		touch:up()
		world:step(0.1)
		eq(building:CountNewWalls(), 6, "walls after a tap on the grass")
	end)
end

test("Raid while everybody trains", function()
	local troops = World.army(5)
	for _, troop in troops do
		troop.DoneAt = 4e9
	end
	local me, world = World.solo({
		Troops = troops,
		PlayerBuildings = { n1 = { 18, 24, 7, 1, 0, 0 }, n2 = { 23, 20, 1, 1, 0, 0 }, n3 = { 5, 5, 6, 1, 0, 0 } },
	})
	world:step(1)
	me:press("RaidButton")
	me:press("Attack!")
	world:step(0.3)
	ok(me:sees("still training"), "no reason given")
	eq(me:controller("BattleController"):IsAway(), false)
end)

test("no wall preview in a raid", function()
	local me, world, building = placing(0.3)
	me:press("ConfirmBnt")
	world:step(0.3)
	me:press("RaidButton")
	me:press("Attack!")
	world:step(5)
	ok(me:controller("BattleController"):IsAway())
	eq(building:CountNewWalls(), 0, "preview walls in the raid")
end)

test("at home the next wall still comes", function()
	local me, world, building = placing(0.3)
	me:press("ConfirmBnt")
	world:step(2)
	eq(building:CountNewWalls(), 1)
end)

local FULL = {
	Meteor = { Level = 1, IsOn = true },
	WarDrums = { Level = 1 },
	FirstAid = { Level = 1 },
	GoblinGang = { Level = 1 },
	ThunderFist = { Level = 1 },
	FrostRing = { Level = 1 },
	SkyStrike = { Level = 1 },
	WallBreakers = { Level = 1 },
	DragonCall = { Level = 1 },
}
test("roll: nothing given away, no buttons of others, right at the end", function()
	local me, world = World.solo({
		Moonstones = 30,
		Aethers = 100000,
		Skills = FULL,
		PlayerBuildings = {
			n1 = { 18, 24, 7, 5, 0, 0 },
			n2 = { 23, 20, 1, 5, 0, 0 },
			shrine = { 40, 40, 47, 1, 0, 0 },
		},
	})
	world:step(1)
	me:press("SkillShrineSign")
	me:press("Meteor")
	world:step(0.3)
	local function levels()
		local list = {}
		for name in FULL do
			local text = me:read(me.gui:FindFirstChild(name, true))
			table.insert(list, `{name} {text:match("Level %d+")}`)
		end
		table.sort(list)
		return table.concat(list, ", ")
	end
	local before = levels()
	local sent, answers = me:record("C2S_SKILL_ACTION"), me:record("S2C_SKILL_ROLLED")
	me:press("Roll")
	world:step(0.4)
	eq(#answers, 1)
	eq(levels(), before, "0.4 s after Roll")
	local count = 0
	for _, button in me:buttons(me:window()) do
		local text = me:read(button)
		if text:sub(1, 7) == "Upgrade" or text == "Equip" or text == "Unequip" then
			count += 1
		end
	end
	eq(count, 0, "buttons of a skill while the frame runs")
	world:step(2)
	ok(levels() ~= before, "the new level shows at the end")
	ok(me:sees("is now level 2"))
	me:press("Upgrade", "Skill Shrine")
	world:step(0.3)
	eq(sent[2] and sent[2].Skill, answers[1].Skill, "upgrade is for the won skill")
end)

local BASE = {
	n1 = { 18, 24, 7, 2, 0, 0 },
	n2 = { 23, 20, 1, 3, 0, 0 },
	n3 = { 5, 5, 2, 1, 0, 0 },
	n4 = { 10, 5, 9, 1, 0, 0 },
	n5 = { 30, 5, 10, 1, 0, 0 },
}
test("taking off the only item does not restart the tutorial", function()
	local me, world =
		World.solo({ Raids = 40, Items = { IronSword = { Level = 1, On = "Goblin" } }, PlayerBuildings = BASE })
	world:step(1)
	eq(me:sees("Getting started"), nil)
	me:forge("C2S_WEAR_ITEM", { Item = "IronSword", UnitEnum = 0 })
	world:step(1)
	eq(me:sees("Getting started"), nil, "item off")
end)

test("the hand leads to the Skill Shrine, also from the page of the Commander", function()
	local base = table.clone(BASE)
	base.n1, base.n2 = { 18, 24, 7, 3, 0, 0 }, { 23, 20, 1, 5, 0, 0 }
	base.shrine = { 40, 40, 47, 1, 0, 0 }
	local me, world = World.solo({ Raids = 40, Moonstones = 5, PlayerBuildings = base })
	world:step(1)
	ok(me:sees("Getting started 10/10"))
	local function pointed()
		local hint = me.gui:FindFirstChild("TutorialHint", true)
		return hint and hint.Parent and hint.Parent.Name or "the building"
	end
	local path = { pointed() }
	local function go(name, screen)
		me:press(name, screen)
		world:step(0.2)
		table.insert(path, pointed())
	end
	go("Army", "Menu")
	go("My army", "Your Army")
	go("Big Commander")
	go("Items", "Your Army")
	go("Skills", "Your Army")
	go("Skill Shrine", "Your Army")
	eq(table.concat(path, ", "), "the building, the building, the building, Skill Shrine, Skills, Skill Shrine, Roll")
end)

test("a row of walls refreshes the heroes once", function()
	local buildings, index = { n1 = { 18, 24, 7, 3, 0, 0 }, n2 = { 23, 20, 1, 5, 0, 0 } }, 10
	for x = 2, 41 do
		for _, z in { 2, 5, 8 } do
			index += 1
			buildings["n" .. index] = { x, z, 17, 1, 0, 0 }
		end
	end
	local me, world =
		World.solo({ Crystals = 10000000, Aethers = 1000000, PlayerBuildings = buildings, BuildingCount = 200 })
	world:step(2)
	local mt = getmetatable(me:controller("HomeHeroController"))
	local calls, original = 0, mt.__index._refresh
	mt.__index._refresh = function(...)
		calls += 1
		original(...)
	end
	me:clickBuilding("n11")
	world:step(0.2)
	for _, button in me:buttons(me.gui:FindFirstChild("BuildingPanel")) do
		if me:read(button):find("Upgrade 1", 1, true) then
			me:_click(button)
			world:step(0.3)
			break
		end
	end
	ok(calls >= 1 and calls <= 3, `{calls} refreshes`)
end)

test("on a phone, Roblox's own buttons do not cover the money in a window", function()
	local view = World.VIEW
	World.VIEW = roblox.Vector2.new(800, 360) -- its buttons end at 164, see GetInsetArea in world.luau
	local me = World.solo()
	me:press("Army", "Menu")
	local money = me:window():FindFirstChild("Window", true):FindFirstChild("Line")
	ok(me:read(money):find("Crystals", 1, true), "the left one of the two")
	local left = 400 + (money.Position.X.Offset - 952 / 2) * 0.75
	ok(left >= 164 and left < 200, left)
	World.VIEW = view
	me.world:check()
end)

process.exit(testkit.run())
