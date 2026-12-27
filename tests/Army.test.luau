--!nonstrict
-- ฝึกทหารผ่านหน้าจอจริง และการเสียทหารตอน raid

local process = require("@lune/process")
local testkit = require("./testkit")
local World = require("./world")
local test, eq, ok = testkit.test, testkit.eq, testkit.ok

local ROOM = World.ROOM
local function space(building: string, level: number): number
	return World.BuildingConfig:GetBuildingData(building, level).ArmySpace
end
local function price(unit: string): number
	return World.UnitConfig:GetUnitLevelData(unit, 1).TrainCost
end
local GOBLIN_PRICE, BARBARIAN_PRICE = price("Goblin"), price("Barbarian")

local MINES = { a = { 10, 20, 10, 1, 0, 0 }, b = { 20, 20, 10, 1, 0, 0 } }

-- SummonAltar level 1
local ALTAR = { PlayerBuildings = { altar = { 2, 2, 6, 1, 0, 1 } } }

local function player(save, options)
	local world = World.new(options)
	world:rival(8, { PlayerBuildings = MINES })
	world:save(7, save or {})
	local server = world:server()
	return server:join({ UserId = 7, Name = "Me" }, options), world, server
end

local function train(me, unit: string, count: number?)
	me:press("Train", "Your Army")
	for _ = 1, count or 1 do
		me:press(unit, "Your Army")
	end
	me.world:step(0.5)
end

-- หน้าต่างของ Rune Lab เปิดจากตึก แล้วเลือกทหารชนิดนี้
local function research(me, unit: string)
	if me:window() then
		me:press("Close")
	end
	me:clickBuilding("lab")
	me:press("Research", "BuildingPanel")
	me:press(`Lab {unit}`)
end

local function near(actual: number, expected: number)
	ok(math.abs(actual - expected) <= 1, `{actual}, expected {expected}`)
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
	me:press("RaidButton")
	world:step(1)
	eq(#asked, 0)
	ok(me:sees("You need troops to raid"))
	train(me, "Goblin")
	world:step(4)
	ok(me:search().Target)
	eq(me:sees("Army space"), nil, "training is hidden during a raid")
	eq(me:sees(`Army 1/{ROOM}`), nil, "and so is the menu")
	inSync(me)
end)

test("train with the buttons, wait, raid, and the used troops are gone", function()
	local me, world = player()
	local money = me:data().Aethers
	me:press("Army", "Menu")
	train(me, "Goblin", 3)
	train(me, "Barbarian")
	eq(me:data().Aethers, money - 3 * GOBLIN_PRICE - BARBARIAN_PRICE)
	ok(me:sees("Goblin", "+3   "))
	ok(me:sees(`Army space: 4/{ROOM}`))
	world:step(20)
	ok(me:sees("x3 Level 1 Goblin"))
	ok(me:sees("x1 Level 1 Barbarian"))
	me:press("Close", "Your Army")
	me:search()
	me:deploy(1, 2, 2)
	world:step(0.5)
	eq(#me:data().Troops, 3)
	me:giveUp()
	world:step(3)
	ok(me:sees(`Army 3/{ROOM}`))
	inSync(me)
end)

test("a full army, no money and unknown units cost nothing", function()
	local me, world = player({ Aethers = 500, Troops = World.army(ROOM - 2) })
	for _ = 1, 10 do
		me:forge("C2S_TROOP_ACTION", { UnitEnum = 1, Action = "Train" })
	end
	eq(#me:data().Troops, ROOM)
	eq(me:data().Aethers, 500 - 2 * GOBLIN_PRICE)
	inSync(me)

	me, world = player({ Aethers = GOBLIN_PRICE })
	for unitEnum = 0, 255 do
		for _, action in { "Train", "Upgrade", "FinishNow" } do
			me.zap.C2S_TROOP_ACTION.Fire({ UnitEnum = unitEnum, Action = action })
		end
	end
	world:step(1)
	eq(#me:data().Troops, 1)
	inSync(me)
end)

test("an old save with more troops than there is room for keeps them all, and can raid", function()
	local many = ROOM + 15
	local me, world = player({ Aethers = 500, Troops = World.army(many) })
	ok(me:sees(`Army {many}/{ROOM}`))
	me:forge("C2S_TROOP_ACTION", { UnitEnum = 1, Action = "Train" })
	world:step(0.5)
	eq(#me:data().Troops, many, "no new ones until there is room again")
	eq(me:data().Aethers, 500)
	inSync(me)
	me:search()
	ok(me:sees("Goblin", `x{many}`), table.concat(me:texts(), " | "))
	world:check()
end)

test("a Bomber takes two places in the army", function()
	local me, world =
		player({ Troops = World.army(ROOM - 1), Aethers = 500, PlayerBuildings = { altar = { 2, 2, 6, 2, 0, 1 } } })
	me:press("Army", "Menu")
	me:press("Train", "Your Army")
	ok(me:sees("Bomber", "2 Space"))
	me:press("Bomber")
	world:step(0.5)
	eq(#me:data().Troops, ROOM - 1)
	me:forge("C2S_TROOP_ACTION", { UnitEnum = 4, Action = "Train" })
	world:step(0.5)
	eq(#me:data().Troops, ROOM - 1)
	ok(me:sees("Your army is full"))
	train(me, "Goblin")
	eq(#me:data().Troops, ROOM)
	ok(me:sees(`Army space: {ROOM}/{ROOM}`))
	inSync(me)
end)

test("spells are trained, stored and upgraded like troops", function()
	local me, world = player({
		Aethers = 2000,
		PlayerBuildings = {
			altar = { 2, 2, 6, 3, 0, 1 },
			forge = { 8, 2, 42, 2, 0, 1 },
			lab = { 14, 2, 43, 1, 0, 1 },
		},
	})
	me:press("Army", "Menu")
	me:pressRow("Lightning", "Info")
	ok(me:sees("damages every building in a small circle."))
	ok(me:sees("Lightning", "5 Spells"))
	train(me, "Lightning")
	train(me, "Healing")
	ok(me:sees(`Army space: 0/{ROOM}`))
	ok(me:sees("Spells 10/10"))
	me:press("Rage")
	world:step(61)
	eq(#me:data().Troops, 2, "Rage needs a higher altar")
	ok(me:sees("x1 Level 1 Healing"))
	research(me, "Healing")
	ok(me:sees("16 > 19 healing per second"))
	me:press("Lab Lightning")
	me:pressRow("Lightning, level 1", "Upgrade")
	world:step(151)
	ok(me:sees("Lightning, level 2"))
	inSync(me)
end)

test("hero: joins a raid without being trained, rests, and is back; gems shorten the rest", function()
	local camp = { n1 = { 18, 24, 7, 2, 0, 0 } }
	local me, world = player({ Troops = World.army(8), PlayerBuildings = camp, Gems = 10, Crystals = 0 })
	for userId = 9, 12 do
		world:rival(userId, { PlayerBuildings = MINES })
	end
	world:step(61)
	local function cards(): number
		return #me:search().Troops
	end
	local function raid()
		me:deploy(11, 2, 2)
		me:deploy(1, 2, 3)
		world:step(0.5)
		eq(me:match().Deployments[1].UnitEnum, 11)
		me:giveUp()
		world:step(3)
	end
	me:press("Army", "Menu")
	ok(me:sees("Knight", "Ready"))
	me:press("Close", "Your Army")
	eq(cards(), 2, "goblins and the knight")
	raid()
	eq(#me:data().Troops, 7, "the knight is not a troop that is used up")
	me:press("Army", "Menu")
	ok(me:sees("Knight", "2m", "Time"), table.concat(me:texts(), " | "))
	me:press("Close", "Your Army")
	eq(cards(), 1, "resting")
	me:forge("C2S_DEPLOY_TROOP", { UnitEnum = 11, Gridx = 2, Gridz = 2, Tick = 0 })
	eq(#me:match().Deployments, 0)
	me:giveUp()
	world:step(3)

	me:press("Army", "Menu")
	me:press("Big Knight")
	ok(me:sees("Rests 3 min"), table.concat(me:texts(), " | "))
	ok(me:sees("Rests after the raid", "2m"))
	me:press("Ready now")
	world:step(1)
	ok(me:sees("Ready for your next raid"))
	me:press("Back")
	ok(me:sees("Knight", "Ready"))
	ok(me:data().Gems < 10)
	eq(cards(), 2)
	raid()
	world:step(300)
	eq(cards(), 2, "rested by itself")
	world:check()
end)

test("hero: needs the camp, cannot be trained, upgrades like a troop", function()
	local me, world = player({ Aethers = 2000 })
	me:press("Army", "Menu")
	me:press("My army", "Your Army")
	ok(me:sees("Knight", "Camp 2", "Lock"))
	for _, action in { "Train", "Upgrade", "Recover", "FinishNow" } do
		me:forge("C2S_TROOP_ACTION", { UnitEnum = 11, Action = action })
	end
	world:step(1)
	eq(#me:data().Troops, 0)
	eq(me:data().TroopLevels.Knight, nil)
	eq(me:data().Aethers, 2000)
	me:give("Troops", World.army(1))
	eq(#me:search().Troops, 1)

	me, world = player({ Aethers = 2000, Troops = World.army(1), PlayerBuildings = { n1 = { 18, 24, 7, 2, 0, 0 } } })
	me:press("Army", "Menu")
	me:press("Big Knight")
	me:press("Info", "Your Army")
	me:pressRow("Knight, level 1", "Upgrade 1,500 Aethers")
	world:step(301)
	ok(me:sees("Knight, level 2"))
	eq(me:search().Troops[2].TroopLevel, 2)
	world:check()
end)

test("two heroes: the second one needs a higher camp, both go on the same raid and rest on their own", function()
	local me, world = player({ Troops = World.army(1), PlayerBuildings = { n1 = { 18, 24, 7, 3, 0, 0 } } })
	for userId = 9, 12 do
		world:rival(userId, { PlayerBuildings = MINES })
	end
	world:step(61)
	eq(#me:search().Troops, 3, "goblins, the knight and the commander")
	me:giveUp()
	world:step(3)
	me:press("Army", "Menu")
	ok(me:sees("Crystal Warden", "Camp 4", "Lock"))
	me:press("Big CrystalWarden")
	me:press("Info", "Your Army")
	ok(me:sees("Not here yet Hero Camp level 4"), table.concat(me:texts(), " | "))
	me:press("Back")

	me:give("PlayerBuildings.n1", { 18, 24, 7, 4, 0, 0 })
	ok(me:sees("Crystal Warden", "Ready"))
	me:press("Close", "Your Army")
	eq(#me:search().Troops, 4)
	me:deploy(16, 2, 2)
	world:step(0.5)
	me:giveUp()
	world:step(3)
	me:press("Army", "Menu")
	ok(me:sees("Crystal Warden", "3m", "Time"), table.concat(me:texts(), " | "))
	ok(me:sees("Knight", "Ready"), "did not fight")
	world:check()
end)

test("the page before a raid: what is ready and what still has room, then attack", function()
	local troops = World.army(5, 0, 0, 0, 0, 0, 0, 1)
	table.insert(troops, 1, { UnitEnum = 2, DoneAt = 0, IsGift = true })
	local me, world = player({
		Troops = troops,
		PlayerBuildings = { camp = { 18, 24, 7, 2, 0, 0 }, forge = { 8, 2, 42, 1, 0, 1 } },
		HeroReadyAt = { Knight = 1 },
	})
	me:press("RaidButton")
	eq(me:controller("BattleController"):IsAway(), false, "the raid button only opens the page")
	ok(me:sees("Heroes 1/3 Heroes NotFull"), table.concat(me:texts(), " | "))
	ok(me:sees(`Troops 5/{ROOM + space("HeroCamp", 2)} Space NotFull`))
	ok(me:sees("Spells 5/5 Spells"))
	eq(me:sees("Spells 5/5 Spells NotFull"), nil, "the forge is full")
	ok(me:sees("Clan 1/10 Clan NotFull"))
	me:press("Ask my clan")
	eq(me:window().Name, "Clan")
	me:press("RaidButton")
	me:press("Attack!")
	world:step(3)
	eq(me:window(), nil, "nothing covers the base")
	eq(me:controller("BattleController"):IsAway(), true)
	world:check()
end)

test("the buttons on the Hero Camp and the Summon Altar open the army window", function()
	local me, world = player({
		Troops = World.army(5),
		TroopLevels = { Commander = { Level = 2, DoneAt = 0 } },
		PlayerBuildings = { camp = { 18, 24, 7, 2, 0, 0 }, altar = { 2, 2, 6, 3, 0, 1 } },
	})
	me:clickBuilding("camp")
	me:press("Heroes")
	eq(me:window().Name, "Your Army")
	ok(me:sees("Commander", "Camp 3", "Lock"))
	me:press("Big Commander")
	ok(me:sees("Not here yet Hero Camp level 3"), "a locked hero opens where that is explained")
	ok(me:sees("1 > 2 skills in a raid"), table.concat(me:texts(), " | "))
	me:press("Close", "Your Army")

	me:clickBuilding("altar")
	me:press("Train", "BuildingPanel")
	eq(me:window().Name, "Your Army")
	ok(me:sees(`Army space: 5/{ROOM + space("HeroCamp", 2)}`))
	world:check()
end)

test(
	"the signs above the Altar and the Forge: who is being trained, room for more, and nothing when it's full",
	function()
		local me, world = player({
			Aethers = 5000,
			Troops = World.army(5),
			PlayerBuildings = {
				nexus = { 23, 20, 1, 3, 0, 0 },
				altar = { 2, 2, 6, 2, 0, 1 },
				forge = { 8, 2, 42, 0, World.new():time() + 60, 1 },
			},
		})
		local function sign(name: string)
			local gui = me.gui:FindFirstChild(name)
			return if gui.Enabled then gui:FindFirstChild(name, true) else nil
		end
		local function sees(name: string): string
			return me:read(sign(name))
		end
		world:step(1)
		eq(sees("SummonAltarSign"), "Train", "there is room for more troops")
		eq(sign("SpellForgeSign"), nil, "still being built")
		me:_click(sign("SummonAltarSign"))
		eq(me:window().Name, "Your Army")
		train(me, "Bomber", 2)
		ok(sees("SummonAltarSign"):find("x2", 1, true), sees("SummonAltarSign"))
		eq(sign("SummonAltarSign").Parent.Parent.Adornee, me:buildingModel("altar"):FindFirstChild("Attachment", true))
		me:press("Close", "Your Army")

		me:clickBuilding("altar")
		eq(sign("SummonAltarSign"), nil, "the name of the building is there now")
		me:press("Upgrade", "BuildingPanel")
		me:clickBuilding("nexus")
		world:step(1)
		eq(
			sign("SummonAltarSign").Parent.Parent.Adornee,
			me:buildingModel("altar"):FindFirstChild("Attachment", true),
			"on the new model of the building"
		)

		world:step(60)
		eq(sees("SpellForgeSign"), "Spells")
		me:press("SpellForgeSign")
		train(me, "Lightning")
		ok(sees("SpellForgeSign"):find("x1", 1, true))
		eq(sees("SummonAltarSign"), "Train", "the Altar does not brew")
		world:step(120)
		eq(sign("SpellForgeSign"), nil, "full")
		me:give("Troops", World.army(ROOM))
		eq(sign("SummonAltarSign"), nil, "full")

		me:give("Troops", World.army(3))
		ok(sign("SummonAltarSign"))
		me:press("Close", "Your Army")
		me:search()
		eq(sign("SummonAltarSign"), nil, "not in somebody else's base")
		me:giveUp()
		world:step(1)
		ok(sign("SummonAltarSign"))
		world:check()
	end
)

test("training continues while offline", function()
	local me, world, server = player(ALTAR)
	me:press("Army", "Menu")
	train(me, "Zombie", 10)
	server:leave(me)
	world:step(300)
	me = server:join({ UserId = 7, Name = "Me" })
	me:press("Army", "Menu")
	me:press("Train", "Your Army")
	world:step(1)
	ok(me:sees("x10 Level 1 Zombie"), me:sees("Zombie"))
	inSync(me)
end)

test("the altar unlocks troops", function()
	local me, world = player({ Aethers = 2000 })
	me:place("SummonAltar", 2, 2)
	me:press("Army", "Menu")
	ok(me:sees("Zombie Altar 1 Lock"))
	me:press("Zombie")
	me:forge("C2S_TROOP_ACTION", { UnitEnum = 3, Action = "Train" })
	world:step(1)
	eq(#me:data().Troops, 0)
	ok(me:sees("You need a level 1 Summon Altar first"))
	world:step(12)
	train(me, "Zombie")
	eq(#me:data().Troops, 1)
	inSync(me)
end)

test("troops get stronger in the Rune Lab only, one level above its own", function()
	local GOBLIN, WIZARD = 1, 6
	local me, world = player({
		Aethers = 5000,
		TroopLevels = { Barbarian = { Level = 3, DoneAt = 0 } },
		Troops = World.army(1),
		PlayerBuildings = { altar = { 2, 2, 6, 1, 0, 1 } },
	})
	local function refused(unitEnum: number, reason: string)
		local before = me:data().Aethers
		me:forge("C2S_TROOP_ACTION", { UnitEnum = unitEnum, Action = "Upgrade" })
		world:step(0.5)
		ok(me:sees(reason), reason)
		eq(me:data().Aethers, before)
	end
	refused(GOBLIN, "You need a level 1 Rune Lab first")
	me:press("Army", "Menu")
	me:press("My Goblin")
	eq(me:sees("Upgrade", "150 Aethers"), nil, "not on the page of the troop")
	me:press("Rune Lab")
	ok(me:sees("Build a Rune Lab first. It's in the shop, under Army"))
	me:press("Back")
	train(me, "Barbarian")
	eq(#me:data().Troops, 2, "what was upgraded before the lab came can still be trained")

	me:give("PlayerBuildings.lab", { 14, 2, 43, 1, 0, 1 })
	refused(WIZARD, "You need a level 3 Summon Altar first")
	refused(2, "You need a level 3 Rune Lab first")
	research(me, "Wizard")
	ok(me:sees("Upgrade Summon Altar level 3 Lock"))
	me:press("Lab Barbarian")
	ok(me:sees("Upgrade Rune Lab level 3 Lock"))
	ok(me:sees("A level 1 Rune Lab takes them to level 2"))
	me:press("Lab Goblin")
	me:pressRow("Goblin, level 1", "Upgrade")
	world:step(30)
	eq(me:data().TroopLevels.Goblin.Level, 2)
	refused(GOBLIN, "You need a level 2 Rune Lab first")
	inSync(me)
end)

test("spells live in the Spell Forge and never take space from the troops", function()
	local me, world = player({
		Aethers = 2000,
		Troops = World.army(ROOM),
		PlayerBuildings = { altar = { 2, 2, 6, 2, 0, 1 } },
	})
	local function ask(...)
		me.server:service("TroopService"):Train(me.player, { ... })
		world:step(0.5)
	end
	me:press("Army", "Menu")
	me:press("Train", "Your Army")
	ok(me:sees(`Army space: {ROOM}/{ROOM}`))
	me:press("Lightning")
	ok(me:sees("Build a Spell Forge first"))
	ask(8)
	eq(#me:data().Troops, ROOM, "no forge, no spells")

	me:give("PlayerBuildings.forge", { 8, 2, 42, 1, 0, 1 })
	world:step(0.5)
	train(me, "Lightning")
	ok(me:sees(`Army space: {ROOM}/{ROOM}`))
	ok(me:sees("Spells 5/5"))
	eq(#me:data().Troops, ROOM + 1, "a full camp does not matter")
	me:press("Lightning")
	ok(me:sees("Your Spell Forge is full"))

	me:give("Troops", World.army(ROOM - 1, 0, 0, 0, 0, 0, 0, 3)) -- an old save: spells that used to live in the camp
	ask(8, 1)
	eq(#me:data().Troops, ROOM + 3, "the spell has no room, the Goblin does")
	ok(me:sees("Your Spell Forge is full"))
	ask(1)
	ok(me:sees("Your army is full"))
	world:step(80)
	ok(me:sees(`Army {ROOM}/{ROOM}`), "menu button")
	inSync(me)
end)

test("an Army Camp: room for more troops from the moment it is built, and more with every level", function()
	local me, world = player({ Aethers = 6000, Crystals = 6000, Troops = World.army(ROOM) })
	local more = ROOM + space("ArmyCamp", 1)
	me:press("Army", "Menu")
	me:press("Train", "Your Army")
	ok(me:sees(`Army space: {ROOM}/{ROOM}`))
	me:press("Close", "Your Army")

	me:place("ArmyCamp", 40, 40)
	world:step(1)
	ok(me:sees(`Army {ROOM}/{ROOM}`), "not while it is still being built")
	world:step(20)
	ok(me:sees(`Army {ROOM}/{more}`))
	local id
	for buildingId, record in me:data().PlayerBuildings do
		if record[3] == 46 then
			id = buildingId
		end
	end
	me:clickBuilding(id)
	ok(me:sees("Army Camp"))
	me:press("Troops")
	eq(me:window().Name, "Your Army")
	ok(me:sees(`Troops {ROOM}/{more} Space NotFull`), table.concat(me:texts(), " | "))
	train(me, "Goblin", more - ROOM + 1)
	eq(#me:data().Troops, more, "the last one has no room")
	ok(me:sees("Your army is full"))

	me:place("ArmyCamp", 2, 40)
	world:step(20)
	ok(me:sees(`Army {more}/{more}`), "a second camp needs a higher Nexus")
	me:give(`PlayerBuildings.{id}`, { 40, 40, 46, 3, 0, 1 })
	ok(me:sees(`Army {more}/{ROOM + space("ArmyCamp", 3)}`))
	inSync(me)
end)

test("a better Rune Lab takes less time", function()
	local me, world = player({
		Aethers = 2000,
		PlayerBuildings = { altar = { 2, 2, 6, 2, 0, 1 }, lab = { 8, 2, 43, 2, 0, 1 } },
	})
	research(me, "Goblin")
	me:pressRow("Goblin, level 1", "Upgrade 150 Aethers 20s")
	world:step(1)
	near(me:data().TroopLevels.Goblin.DoneAt, world:time() + 19)
	world:step(20)
	ok(me:sees("Goblin, level 2"))
	inSync(me)
end)

test("upgrade a troop, one at a time, and raid with the new level", function()
	local me, world = player({
		Aethers = 2000,
		Gems = 1,
		Troops = World.army(2),
		PlayerBuildings = {
			altar = { 2, 2, 6, 2, 0, 1 },
			lab = { 14, 2, 43, 1, 0, 1 },
			n1 = { 18, 24, 7, 2, 0, 0 },
		},
	})
	local function sign(): string?
		local gui = me.gui:FindFirstChild("RuneLabSign")
		return if gui.Enabled then me:read(gui) else nil
	end
	world:step(1)
	eq(sign(), "Research", "free, and enough Aethers for an upgrade")
	me:press("RuneLabSign")
	ok(me:sees("Ready Research"))
	ok(me:sees("Goblin, level 1", "100 > 120 HP", "10 > 12 damage", "5 > 7 to train"))
	me:pressRow("Goblin, level 1", "Upgrade 150 Aethers 23s")
	world:step(1)
	ok(sign():find("22s", 1, true), sign())
	me:press("Lab Barbarian")
	me:pressRow("Barbarian, level 1", "Upgrade")
	ok(me:sees("Your Rune Lab is busy"))
	me:forge("C2S_TROOP_ACTION", { UnitEnum = 2, Action = "Upgrade" })
	world:step(1)
	eq(me:data().TroopLevels.Barbarian, nil)
	eq(me:data().Aethers, 1850)
	eq(me.server:service("TroopService"):GetArmy(me.player)[1].TroopLevel, 1, "still level 1 while upgrading")
	me:forge("C2S_TROOP_ACTION", { UnitEnum = 11, Action = "Upgrade" })
	world:step(1)
	eq(me:data().TroopLevels.Knight.Level, 2, "the heroes don't need the lab")
	me:press("Lab Goblin")
	me:pressRow("Level 2 ready in", "Finish now 1 Gems")
	world:step(1)
	eq(me:data().Gems, 0)
	ok(me:sees("Goblin, level 2"))
	me:give("Aethers", 100)
	eq(sign(), nil, "nothing it could start")
	me:give("Aethers", 2000)
	me:press("Lab Barbarian")
	me:pressRow("Barbarian, level 1", "Upgrade")
	world:step(60)
	ok(me:sees("Barbarian, level 2"), "finishes by itself")

	eq(me:search().Troops[1].TroopLevel, 2)
	me:deploy(1, 2, 2)
	world:step(1)
	eq(me:match().Deployments[1].UnitLevel, 2)
	eq(me:controller("BattleController")._state.Units[1].MaxHp, 120)
	world:check()
end)

test("the cards in Train: hold to train more, the minus takes back, and who is being trained shows it", function()
	local me, world = player({ Aethers = 500, Troops = { { UnitEnum = 1, DoneAt = 0, IsGift = true } } })
	me:press("Army", "Menu")
	me:press("Train", "Your Army")
	ok(me:sees("Goblin", "1 Space"), table.concat(me:texts(), " | "))
	local function card(name: string)
		return me:window():FindFirstChild(name, true)
	end
	local function minus(name: string)
		local button = card(name):FindFirstChild("–", true)
		return if button and button.Visible then button else nil
	end
	eq(minus("Goblin"), nil, "gifts can't be taken back")

	me:holdButton(card("Barbarian"), 2, true)
	world:step(0.3)
	eq(#me:data().Troops, 1, "scrolling through the cards is not holding one")
	me:holdButton(card("Barbarian"), 0.85) -- at 0.4, 0.5, 0.6, 0.7 and 0.8
	world:step(0.3)
	eq(#me:data().Troops, 6, "five times, and letting go is not one more")
	local money = 500 - 5 * BARBARIAN_PRICE
	eq(me:data().Aethers, money)
	local shown = me:read(card("Barbarian"))
	ok(shown:find("+5   3s", 1, true) or shown:find("+5   4s", 1, true), shown)
	me:press("Goblin", "Your Army")
	world:step(4.5)
	shown = me:read(card("Barbarian"))
	ok(shown:find("x1", 1, true) and shown:find("+4", 1, true), shown)

	me:holdButton(minus("Barbarian"), 2)
	world:step(0.3)
	eq(#me:data().Troops, 3, "the finished Barbarian needs a tap of its own")
	eq(me:data().Aethers, money - GOBLIN_PRICE + 4 * BARBARIAN_PRICE)
	me:_click(minus("Barbarian"))
	world:step(0.3)
	eq(#me:data().Troops, 2)
	eq(minus("Barbarian"), nil)
	eq(me:data().Aethers, money - GOBLIN_PRICE + 4 * BARBARIAN_PRICE, "nothing back for a finished troop")

	me:give("Aethers", 3 * BARBARIAN_PRICE - 1)
	me:holdButton(card("Barbarian"), 3)
	world:step(0.3)
	eq(me:data().Aethers, BARBARIAN_PRICE - 1, "stops when the money is gone")
	world:check()
end)

test("the queue: cancel gives the price back and the rest moves up; dismiss gives nothing back", function()
	local me, world = player({ Aethers = 500 })
	me:press("Army", "Menu")
	train(me, "Goblin", 5) -- 2 seconds each
	eq(#me:data().Troops, 5)
	eq(me:data().Aethers, 500 - 5 * GOBLIN_PRICE)
	train(me, "Barbarian", 2) -- 4 seconds each, after the goblins
	eq(me:data().Aethers, 500 - 5 * GOBLIN_PRICE - 2 * BARBARIAN_PRICE)
	world:step(2)
	me:press("My army", "Your Army")
	ok(me:sees("Troops", `7/{ROOM} Space`), table.concat(me:texts(), " | "))
	ok(me:sees("x1 Level 1 +4"), "one Goblin is ready, four are not")

	local last = me:data().Troops[7].DoneAt
	me:press("My Goblin")
	ok(me:sees("In your army 1 ready", "4 training"), table.concat(me:texts(), " | "))
	me:press("Cancel 1")
	me:press("Cancel 1")
	me:press("Back")
	me:press("My Barbarian")
	me:press("Cancel 1")
	world:step(0.5)
	local money = 500 - 3 * GOBLIN_PRICE - BARBARIAN_PRICE
	eq(me:data().Aethers, money)
	eq(#me:data().Troops, 4)
	eq(me:data().Troops[4].DoneAt, last - 2 * 2 - 4)
	me:press("Back")
	ok(me:sees("Troops", `4/{ROOM} Space`))
	world:step(20)
	me:press("My Barbarian")
	ok(me:sees("In your army 1 ready"))
	me:press("Back")
	me:press("My Goblin")
	ok(me:sees("In your army 3 ready"))
	eq(me:sees("Cancel 1"), nil)

	me:forge("C2S_TROOP_ACTION", { UnitEnum = 1, Action = "Cancel" })
	me:press("Dismiss 1")
	world:step(0.5)
	eq(me:data().Aethers, money)
	ok(me:sees("In your army 2 ready"))
	for _ = 1, 5 do
		me:forge("C2S_TROOP_ACTION", { UnitEnum = 1, Action = "Dismiss" })
	end
	world:step(0.5)
	eq(#me:data().Troops, 1)
	inSync(me)
end)

test("a troop's page: its numbers as they are in battle, and its upgrade", function()
	local me, world = player({
		Aethers = 2000,
		Troops = World.army(3, 0, 0, 0, 0, 0, 0, 1),
		Items = { IronSword = { Level = 1, On = "Goblin" } },
		PlayerBuildings = {
			altar = { 2, 2, 6, 3, 0, 1 },
			forge = { 8, 2, 42, 1, 0, 1 },
			lab = { 14, 2, 43, 1, 0, 1 },
		},
	})
	me:press("Army", "Menu")
	ok(me:sees(`Troops 3/{ROOM}`))
	ok(me:sees("Spells 5/5"))
	me:press("My Goblin")
	ok(me:sees("HP 100"))
	ok(me:sees("Damage 11"), "10, and 10% from the Iron Sword")
	ok(me:sees("Attacks 1/s"))
	ok(me:sees("Speed 5"))
	ok(me:sees("Space 1"))
	ok(me:sees("Goblin, level 1", "100 > 120 HP"))
	me:press("Rune Lab")
	eq(me:window().Name, "Rune Lab")
	me:pressRow("Goblin, level 1", "Upgrade")
	world:step(30)
	ok(me:sees("Goblin, level 2"))
	me:press("Close", "Rune Lab")
	me:press("Army", "Menu")
	me:press("My Goblin")
	ok(me:sees("HP 120"))
	me:press("Back")
	me:press("My Lightning")
	ok(me:sees("Reach 2 cells"), table.concat(me:texts(), " | "))
	ok(me:sees("Space 5"))
	world:check()
end)

test("cancel: the one in front frees the time that was left, and the price is what was paid", function()
	local me, world = player({ Aethers = 1990, TroopLevels = { Goblin = { Level = 2, DoneAt = 0 } } })
	me:give("Troops", {
		{ UnitEnum = 1, DoneAt = 0, IsGift = true },
		{ UnitEnum = 1, DoneAt = world:time() + 101, Paid = 5 },
		{ UnitEnum = 2, DoneAt = world:time() + 105, Paid = 10 },
		{ UnitEnum = 2, DoneAt = world:time() + 109, Paid = 10 },
	})
	me:press("Army", "Menu")
	ok(me:sees("Clan 1/10 Clan"))
	me:press("My Goblin")
	ok(me:sees("In your army 1 from your clan", "1 training"))
	me:press("Cancel 1")
	world:step(0.5)
	eq(me:data().Aethers, 1995, "bought at level 1, not at the price of level 2")
	near(me:data().Troops[2].DoneAt, world:time() + 4)
	near(me:data().Troops[3].DoneAt, world:time() + 8)
	me:press("Back")
	me:press("My Barbarian")
	me:press("Cancel 1")
	world:step(0.5)
	eq(me:data().Aethers, 2000)
	ok(me:sees("Your storage is full, you got 5 Aethers back"))
	me:forge("C2S_TROOP_ACTION", { UnitEnum = 1, Action = "Dismiss" })
	world:step(0.5)
	eq(#me:data().Troops, 2, "a gift stays")
	inSync(me)
end)

test("saved armies: train what is missing with one tap, as far as money and space go", function()
	local me, world = player({ Aethers = 500, Troops = World.army(10, 2) })
	local gift = { UnitEnum = 1, DoneAt = 0, IsGift = true }
	me:press("Army", "Menu")
	me:press("Saved", "Your Army")
	eq(me:sees("Train army"), nil, "nothing is saved yet")
	me:pressRow("Army 1", "Save my army")
	world:step(0.5)
	eq(me:data().Armies.a1.Goblin, 10)
	eq(me:data().Armies.a1.Barbarian, 2)
	ok(me:sees("x10 Level 1"), table.concat(me:texts(), " | "))
	me:pressRow("Army 1", "Train army")
	ok(me:sees("You have this army already"))

	-- after a raid: 4 Goblins and a gift are left
	local troops = World.army(4)
	table.insert(troops, 1, gift)
	me:give("Troops", troops)
	me:pressRow("Army 1", "Train army")
	world:step(0.5)
	eq(me:data().Aethers, 500 - 6 * GOBLIN_PRICE - 2 * BARBARIAN_PRICE)
	eq(#me:data().Troops, 13)
	near(me:data().Troops[13].DoneAt, world:time() + 6 * 2 + 2 * 4)

	-- too little money: as many as it pays for
	me:give("Troops", { gift })
	me:give("Aethers", 4 * GOBLIN_PRICE + 3)
	me:pressRow("Army 1", "Train army")
	world:step(0.5)
	eq(me:data().Aethers, 3)
	eq(#me:data().Troops, 5)
	ok(me:sees("Not enough Aethers"))

	-- too little space
	me:give("Troops", World.army(0, ROOM - 2))
	me:give("Aethers", 500)
	me:pressRow("Army 1", "Train army")
	world:step(0.5)
	eq(me:data().Aethers, 500 - 2 * GOBLIN_PRICE)
	eq(#me:data().Troops, ROOM)
	ok(me:sees("Your army is full"))

	-- replacing asks first, and only the three places exist
	me:pressRow("Army 1", "Save my army")
	world:step(0.5)
	eq(me:data().Armies.a1.Goblin, 10)
	ok(me:sees("Replace Army 1?"))
	me:pressRow("Army 1", "Save my army")
	world:step(0.5)
	eq(me:data().Armies.a1.Goblin, 2)
	eq(me:data().Armies.a1.Barbarian, ROOM - 2)
	for _, slot in { 0, 4, 255 } do
		me:forge("C2S_ARMY_ACTION", { Slot = slot, Action = "Save" })
	end
	me:forge("C2S_ARMY_ACTION", { Slot = 2, Action = "Train" })
	me:give("Troops", { gift })
	me:forge("C2S_ARMY_ACTION", { Slot = 3, Action = "Save" })
	world:step(0.5)
	local places = 0
	for _ in me:data().Armies do
		places += 1
	end
	eq(places, 1)
	inSync(me)
end)

test("a wrong clock on the player's device does not matter", function()
	for _, skew in { -300, 300 } do
		local me, world = player(nil, { skew = skew })
		me:press("Army", "Menu")
		train(me, "Goblin")
		ok(me:sees("Goblin", "+1   2s"), `skew {skew}`)
		world:step(3)
		ok(me:sees("x1 Level 1 Goblin"), `skew {skew}`)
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
	me:press("Army", "Menu")
	train(me, "Goblin", 10)
	world:step(25)
	me:search()
	for index = 0, 9 do
		me:deploy(1, if index < 5 then 7 else 17, 20 + index % 3)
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
	ok(me:data().Crystals >= crystals + 300)
	eq(me:data().Experience, 30)
	inSync(me)
end)

process.exit(testkit.run())
