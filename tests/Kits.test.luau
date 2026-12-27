--!nonstrict
-- แม่ทัพ (ตัวผู้เล่นเอง) ไอเทม และสกิล: กติกา, หน้าจอ, และผลใน raid ที่สองฝั่งต้องคิดได้เท่ากัน

local process = require("@lune/process")
local testkit = require("./testkit")
local Harness = require("./harness")
local World = require("./world")
local test, eq, ok = testkit.test, testkit.eq, testkit.ok

local GOBLIN, BARBARIAN, KNIGHT, WARDEN, COMMANDER = 1, 2, 11, 16, 17
local TURRET, MINE, SHRINE = 2, 10, 47

local shared = Harness.new()
local function get(name: string): any
	return shared:require(`ReplicatedStorage.Shared.{name}`)
end
local BuildingConfig, GameEnum, ItemConfig, Kit = get("BuildingConfig"), get("GameEnum"), get("ItemConfig"), get("Kit")
local Simulation, SkillConfig, UnitConfig = get("Simulation"), get("SkillConfig"), get("UnitConfig")
local Icons = shared:require("ReplicatedStorage.Utils.Icons")

-- Hero Camp level นี้ กับคู่ต่อสู้ออฟไลน์หลายคน
local function player(camp: number, save, options)
	local world = World.new(options)
	for userId = 11, 14 do
		world:rival(userId, {
			PlayerBuildings = { a = { 10, 20, MINE, 1, 0, 0 }, b = { 20, 20, MINE, 1, 0, 0 } },
		})
	end
	local data = { PlayerBuildings = { n1 = { 18, 24, 7, camp, 0, 0 } }, BuildingCount = 1 }
	for key, value in save or {} do
		data[key] = value
	end
	world:save(7, data)
	local me = world:server():join({ UserId = 7, Name = "Me" })
	me.ended = me:record("LOCAL_RAID_ENDED")
	me.world:step(1)
	return me, world
end

local function waitForEnd(me)
	for _ = 1, 4000 do
		if #me.ended > 0 then
			me.world:step(3)
			return table.remove(me.ended)
		end
		me.world:step(0.05)
	end
	error("the raid never ended", 2)
end

-- server คิดได้ผลเดียวกับที่ผู้เล่นเห็น
local function agree(me, shown)
	me.world:check()
	local result = me:match().Result
	eq(
		`{result.Reason} {result.Stars} {result.DestroyedPercent}%`,
		`{shown.Reason} {shown.Stars} {shown.DestroyedPercent}%`
	)
end

local function cards(me): string
	local names = {}
	for _, card in me:controller("InraidController")._cards do
		table.insert(names, card.Skill or GameEnum:GetUnitTypeById(card.UnitEnum))
	end
	return table.concat(names, " ")
end

-- ── กติกา ────────────────────────────────────────────────────────
test("every item and skill has a picture, five levels, and somebody who can use it", function()
	for _, name in ItemConfig.ALL do
		ok(Icons[name], `{name} has no icon`)
		ok(ItemConfig.SlotOf("Commander", name) and ItemConfig.SlotOf("Goblin", name), name)
		local last = 0
		for level = 1, ItemConfig.MAX_LEVEL do
			local total = 0
			for _, percent in ItemConfig.BonusOf(name, level) do
				total += percent
				eq(percent % 1, 0, "whole numbers: every computer rounds the same way")
			end
			ok(total > last, `{name} level {level} is not better`)
			last = total
		end
	end
	for _, name in SkillConfig.ALL do
		local skill = SkillConfig.Get(name)
		ok(skill.Summon or Icons[name], `{name} has no icon`)
		ok(skill.Summon or skill.Look, `{name} can't be seen`)
		ok(UnitConfig.IsHero(GameEnum:GetUnitTypeIdByName(SkillConfig.CasterOf(name))), name)
		ok(SkillConfig.LevelData(name, SkillConfig.MAX_LEVEL) and not SkillConfig.LevelData(name, 6), name)
		eq(skill.Hero == nil, skill.Rarity ~= nil, `{name}: a hero has it, or the Commander finds it`)
	end
	eq(#ItemConfig.Slots("Commander"), 4)
	eq(table.concat(ItemConfig.Slots("Knight"), " "), "Weapon Armor")
	eq(ItemConfig.SlotOf("Knight", "LeatherBoots"), nil)
	eq(#ItemConfig.Slots("Goblin"), 1)
	eq(#ItemConfig.Slots("Lightning"), 0)
end)

test("the odds are what the roll really does, and a skill at the top is never found again", function()
	local function check(owned, missing: number, rareChance: number?)
		local chosen = rareChance or 50
		local odds, total, found = SkillConfig.Odds(owned, chosen), 0, {}
		for _, chance in odds do
			total += chance
		end
		ok(math.abs(total - 1) < 1e-9, `adds up to {total}`)
		local ROLLS = 10000
		for index = 0, ROLLS - 1 do
			local name = SkillConfig.Roll(owned, chosen, index / ROLLS)
			found[name] = (found[name] or 0) + 1
		end
		local names = 0
		for name, count in found do
			names += 1
			ok(math.abs(count / ROLLS - odds[name]) < 0.001, `{name}: {count / ROLLS}, promised {odds[name]}`)
		end
		eq(names, 9 - missing)
		return found
	end
	for level = 1, 5 do
		local rareChance = BuildingConfig:GetBuildingData("SkillShrine", level).RareChance
		local found, common = check({}, 0, rareChance), 0
		for name, count in found do
			common += if SkillConfig.Get(name).Rarity == "Common" then count else 0
		end
		eq(math.round(common / 100), 100 - rareChance, `Skill Shrine level {level}`)
	end
	eq(SkillConfig.Odds({}, 50).Meteor, 0.025, "a legendary one of two")
	check({ ThunderFist = { Level = 5 }, FirstAid = { Level = 4 } }, 1)
	check({ Meteor = { Level = 5 }, DragonCall = { Level = 5 } }, 2, 70)
	local all = {}
	for _, name in SkillConfig.ALL do
		all[name] = { Level = 5 }
	end
	eq(SkillConfig.Roll(all, 50, 0.5), nil)
end)

test("a kit: what is worn adds up, and only carried skills go along", function()
	local save = {
		Items = {
			IronSword = { Level = 5, On = "Commander" },
			IceSkates = { Level = 1, On = "Commander" },
			IronShield = { Level = 1, On = "Knight" },
			RubyRing = { Level = 1 },
		},
		Skills = { Meteor = { Level = 2, IsOn = true }, FirstAid = { Level = 3 }, CallToArms = { Level = 4 } },
	}
	local kits = Kit.All(save)
	eq(kits.Commander.Bonus.Damage, 36)
	eq(kits.Commander.Bonus.Speed, 10)
	eq(kits.Commander.Bonus.Hp, nil)
	eq(#kits.Commander.Skills, 1)
	eq(kits.Commander.Skills[1].Name, "Meteor")
	eq(kits.Knight.Bonus.Hp, 12)
	eq(kits.Knight.Skills[1].Level, 4)
	eq(kits.CrystalWarden.Skills[1].Level, 1, "a hero knows his skill from the start")
	eq(kits.Goblin, nil)
	eq(#Kit.Of({}, "Commander").Skills, 0, "an old save")
end)

-- ── ในการรบ ──────────────────────────────────────────────────────
local function building(id: string, enum: number, x: number, z: number, level: number?)
	return Simulation.RegisterBuilding(id, x, z, enum, level or 1, 0, 0)
end

-- ฐานเล็กๆ ที่มีคนใช้สกิลยืนอยู่ที่ 20, 20 และเดินไม่ได้
local function battle(skill: string, level: number, buildings)
	local casterType = SkillConfig.CasterOf(skill)
	local state = Simulation.NewState(
		buildings,
		nil,
		{ [casterType] = { Bonus = {}, Skills = { { Name = skill, Level = level } } } }
	)
	local caster = Simulation.DeployUnit(state, GameEnum:GetUnitTypeIdByName(casterType), 1, { GridX = 20, GridZ = 20 })
	caster.WalkSpeed = 0
	return state, caster
end

local function steps(state, count: number): number
	local shots = 0
	for _ = 1, count do
		local _, events = Simulation.stepTick(state)
		for _, event in events do
			shots += if event.Type == Simulation.EVENT.Building_Attack then 1 else 0
		end
	end
	return shots
end

test("items: more health, damage and speed, always the same whole numbers", function()
	local spot = { GridX = 1, GridZ = 1 }
	local plain = Simulation.RegisterUnit("a", BARBARIAN, 1, spot)
	local worn = Simulation.RegisterUnit("b", BARBARIAN, 1, spot, { Hp = 12, Damage = 9, Speed = 18, Haste = 14 })
	eq(worn.MaxHp, plain.MaxHp * 112 // 100)
	eq(worn.Hp, worn.MaxHp)
	eq(worn.Damage, plain.Damage * 109 // 100)
	eq(Simulation.Pace(worn), Simulation.Pace(plain) * 118 // 100)
end)

test("attack speed: every percent counts, no matter how fast the troop is", function()
	for _, unitEnum in { GOBLIN, BARBARIAN } do
		for _, haste in { 0, 1, 6, 12, 36 } do
			local mine = building("mine", MINE, 20, 20)
			mine.Hp = 1e9
			local state = Simulation.NewState({ mine })
			local unit = Simulation.RegisterUnit("u", unitEnum, 1, { GridX = 19, GridZ = 20 }, { Haste = haste })
			state.Units = { unit }
			local hits = 0
			for _ = 1, 100 * unit.AttackCooldown do
				local _, events = Simulation.stepTick(state)
				hits += #events
			end
			eq(hits, 100 + haste)
		end
	end
end)

test("a skill works once, only while its hero stands, and only when it was brought", function()
	local state, caster = battle("ThunderFist", 1, { building("near", MINE, 21, 21), building("far", MINE, 40, 40) })
	eq(Simulation.UseSkill(state, "Meteor"), false, "not brought")
	eq(Simulation.UseSkill(state, "junk"), false)
	ok(Simulation.CanUseSkill(state, "ThunderFist"))
	local near, far = state.Buildings[2], state.Buildings[1]
	eq(near.BuildingId, "near")
	eq(Simulation.UseSkill(state, "ThunderFist"), true)
	Simulation.stepTick(state)
	ok(near.MaxHp - near.Hp >= 200, "hit")
	eq(far.Hp, far.MaxHp, "too far away")
	eq(Simulation.CanUseSkill(state, "ThunderFist"), false)
	eq(Simulation.UseSkill(state, "ThunderFist"), false, "twice")

	state, caster = battle("Meteor", 1, { building("near", MINE, 21, 21) })
	caster.Hp = 0
	eq(Simulation.UseSkill(state, "Meteor"), false, "the Commander has fallen")
end)

test("Crystal Shield stops all damage, Frost Ring stops the towers, both only for a while", function()
	local state, caster = battle("CrystalShield", 1, { building("t", TURRET, 21, 21) })
	Simulation.UseSkill(state, "CrystalShield")
	ok(steps(state, 40) > 0, "the turret does shoot")
	eq(caster.Hp, caster.MaxHp)
	steps(state, 20)
	ok(caster.Hp < caster.MaxHp, "the shield is over")

	state, caster = battle("FrostRing", 1, { building("t", TURRET, 21, 21), building("far", TURRET, 30, 20) })
	caster.Hp, caster.MaxHp, caster.Damage = 1e6, 1e6, 0
	Simulation.UseSkill(state, "FrostRing")
	eq(steps(state, 40), 0)
	eq(state.Buildings[2].IsFrozen, true)
	eq(state.Buildings[1].IsFrozen, false, "out of the circle")
	ok(steps(state, 20) > 0, "warm again")
end)

test("called troops stand on free cells around their hero, and are as strong as the skill", function()
	local state = battle("CallToArms", 3, { building("mine", MINE, 21, 19) })
	state.TroopsLeft = 5
	Simulation.UseSkill(state, "CallToArms")
	local count = SkillConfig.LevelData("CallToArms", 3).Count
	eq(#state.Units, 1 + count)
	eq(state.TroopsLeft, 5, "they were never in the army")
	for index = 2, #state.Units do
		local unit = state.Units[index]
		eq(unit.UnitEnum, BARBARIAN)
		eq(unit.UnitLevel, 3)
		local position = unit.Position
		ok(math.max(math.abs(position.GridX - 20), math.abs(position.GridZ - 20)) == 1, "next to him")
		ok(position.GridX < 21, "not inside the mine")
	end
	eq(state.Units[2].UnitId, "Unit_2")

	state = battle("GoblinGang", 1, {})
	state.Units[1].Position = { GridX = 0, GridZ = 0 }
	Simulation.UseSkill(state, "GoblinGang")
	for _, unit in state.Units do
		ok(unit.Position.GridX >= 0 and unit.Position.GridZ >= 0, "stays on the map")
	end
end)

-- ── ไอเทมกับสกิลของผู้เล่น ───────────────────────────────────────
test("wearing: one in each place, the old one goes back to the bag", function()
	local me, world = player(3, {
		Items = { IronSword = { Level = 2 }, Trident = { Level = 1 }, LeatherBoots = { Level = 1 } },
	})
	local function wear(item: string, unitEnum: number)
		me:forge("C2S_WEAR_ITEM", { Item = item, UnitEnum = unitEnum })
	end
	local function on(item: string): string?
		return me:data().Items[item].On
	end
	wear("IronSword", KNIGHT)
	eq(on("IronSword"), "Knight")
	wear("Trident", KNIGHT)
	eq(on("Trident"), "Knight")
	eq(on("IronSword"), nil)
	eq(me:data().Items.IronSword.Level, 2)
	wear("LeatherBoots", KNIGHT)
	eq(on("LeatherBoots"), nil, "a knight has no place for boots")
	wear("LeatherBoots", COMMANDER)
	wear("Trident", COMMANDER)
	eq(on("Trident"), "Commander", "moves")
	eq(on("LeatherBoots"), "Commander")
	wear("Trident", GOBLIN)
	wear("LeatherBoots", GOBLIN)
	eq(on("Trident"), nil, "a troop has one place for everything")
	wear("LeatherBoots", 0)
	eq(on("LeatherBoots"), nil)
	wear("IronSword", 8)
	eq(on("IronSword"), nil, "not for a spell")
	wear("RubyRing", KNIGHT)
	eq(me:data().Items.RubyRing, nil, "not mine")
	wear("junk", KNIGHT)
	wear("IronSword", 200)
	world:step(1)
	world:check()
end)

test("rolling: needs a Skill Shrine and Moonstones, a new skill comes along when there is room", function()
	local me, world = player(3, { Moonstones = 3 })
	local rolled = me:record("S2C_SKILL_ROLLED")
	local function act(action: string, skill: string?)
		me:forge("C2S_SKILL_ACTION", { Action = action, Skill = skill or "" })
		world:step(0.5)
	end
	for _, record in { false, { 40, 40, SHRINE, 0, world:time() + 40, 0 } } do
		if record then
			me:give("PlayerBuildings.shrine", record)
		end
		act("Roll")
		ok(me:sees("Build a Skill Shrine first"))
		eq(me:data().Moonstones, 3)
	end

	me:give("PlayerBuildings.shrine", { 40, 40, SHRINE, 1, 0, 0 })
	act("Roll")
	eq(me:data().Moonstones, 0)
	eq(#rolled, 1)
	eq(rolled[1].Level, 1)
	local first = rolled[1].Skill
	eq(me:data().Skills[first].IsOn, true)
	act("Roll")
	ok(me:sees("Not enough Moonstones"))
	eq(#rolled, 1)

	me:give("Moonstones", 300)
	for _ = 1, 60 do
		act("Roll")
	end
	local levels, count = 0, 0
	for name, skill in me:data().Skills do
		levels += skill.Level
		count += if skill.IsOn then 1 else 0
		ok(SkillConfig.Get(name).Rarity, name)
	end
	eq(levels, 9 * 5, "45 rolls to have everything")
	eq(#rolled, 45)
	eq(me:data().Moonstones, 300 - 44 * 3, "a roll that gives nothing costs nothing")
	eq(count, 1, "a level 1 Commander brings one")
	world:check()
end)

test("rolling on the screen: the way to the Skill Shrine, the chances, and the winner", function()
	local me, world = player(3, { Moonstones = 4, Skills = { Meteor = { Level = 1, IsOn = true } } })
	local function sign()
		return me.gui:FindFirstChild("SkillShrineSign").Enabled
	end
	me:press("Army", "Menu")
	me:press("My army", "Your Army")
	me:press("Big Commander")
	eq(me:sees("Roll a skill"), nil, "that is what the building is for")
	me:press("Skill Shrine", "Your Army")
	ok(me:sees("Build a Skill Shrine first. It's in the shop, under Army"))
	eq(sign(), false)

	me:give("PlayerBuildings.shrine", { 40, 40, SHRINE, 1, 0, 0 })
	world:step(0.5)
	eq(sign(), true, "enough Moonstones for a roll")
	me:press("Skill Shrine", "Your Army")
	eq(me:window().Name, "Skill Shrine")
	me:press("Close", "Skill Shrine")
	me:clickBuilding("shrine")
	world:step(0.5)
	eq(sign(), false, "its name is there now")
	me:press("Info", "BuildingPanel")
	ok(me:sees("Skill Shrine, level 1", "50 > 55 % chance of Rare or better"))
	me:press("Skills", "BuildingPanel")
	ok(me:sees("4 Moonstones"))
	ok(me:sees("Equipped: 1 of 1"))
	for name, chance in { WarDrums = "17%", FrostRing = "15%", SkyStrike = "7.5%", Meteor = "2.5%" } do
		ok(me:read(me:window():FindFirstChild(name, true)):find(chance, 1, true), name)
	end
	me:press("Meteor")
	local first, second = SkillConfig.LevelData("Meteor", 1).Damage, SkillConfig.LevelData("Meteor", 2).Damage
	ok(me:sees("Meteor, level 1", `{first} > {second} damage`))
	me:press("DragonCall")
	ok(me:sees("Dragon Call, not found yet", "1 called"))

	local answers = me:record("S2C_SKILL_ROLLED")
	me:press("Roll")
	world:step(3)
	local won = answers[1]
	eq(me:data().Moonstones, 1)
	ok(me:sees(if won.Level == 1 then `New skill: {SkillConfig.Display(won.Skill)}!` else "Meteor is now level 2!"))
	ok(me:sees(`{SkillConfig.Display(won.Skill)}, level {won.Level}`), "the winner stays open")
	me:press("Roll")
	world:step(1)
	eq(#answers, 1, "one Moonstone is not enough")
	ok(me:sees("Not enough Moonstones"))
	world:check()
end)

test("the Commander's items: compare the numbers, equip, swap and take off", function()
	local me, world = player(3, {
		Items = {
			IronSword = { Level = 1 },
			Trident = { Level = 5, On = "Goblin" },
			IronShield = { Level = 2 },
			LeatherBoots = { Level = 1 },
		},
	})
	local function slot(kind: string): string
		return me:read(me.gui:FindFirstChild(`Commander {kind}`, true))
	end
	me:press("Army", "Menu")
	me:press("My army", "Your Army")
	me:press("Big Commander")
	me:press("Items", "Your Army")
	eq(slot("Weapon") .. slot("Armor") .. slot("Boots") .. slot("Charm"), "++++")
	ok(me:sees("Iron Sword, level 1 Weapon. Nobody uses it. Find it again for the next level. +10% damage"))
	ok(me:sees("Damage 90 > 99"), "before it is on")
	ok(me:sees("HP 1,500 HP"), "the others stay the same")
	me:press("Equip")
	world:step(0.5)
	eq(me:data().Items.IronSword.On, "Commander")
	eq(slot("Weapon"), "IronSword")
	ok(me:sees("Damage 99 Damage"))
	ok(me:sees("Iron Sword, level 1 Weapon. Your Commander uses it."), "still the same item")
	ok(me:sees("Room for: Weapon, Armor, Boots, Charm."))

	me:press("Trident")
	ok(me:sees("Trident, level 5 (highest) Weapon. Your Goblins use it."))
	ok(me:sees("Damage 99 > 106"))
	ok(me:sees("Attacks 1 > 1.2/s"), table.concat(me:texts(), " | "))
	me:press("Equip")
	world:step(0.5)
	eq(me:data().Items.Trident.On, "Commander", "taken from the Goblins")
	eq(me:data().Items.IronSword.On, nil, "one weapon at a time")

	me:press("Commander Armor")
	ok(me:sees("Iron Shield, level 2"), "an empty slot suggests what fits")
	me:press("Commander Charm")
	ok(me:sees("No charm yet. Win a star in a raid to find one."))
	me:press("Commander Weapon")
	me:press("Unequip")
	world:step(0.5)
	eq(me:data().Items.Trident.On, nil)
	eq(slot("Weapon"), "+")
	world:check()
end)

test("a hero's items: the slots on the card open them, and only a weapon and an armor fit", function()
	local me, world = player(4, {
		Items = {
			IronSword = { Level = 1, On = "Knight" },
			FireStaff = { Level = 1 },
			IronShield = { Level = 2, On = "Commander" },
			LeatherBoots = { Level = 1 },
		},
	})
	me:press("Army", "Menu")
	me:press("My army", "Your Army")
	eq(me:read(me.gui:FindFirstChild("Knight Weapon", true)), "IronSword")
	eq(me:read(me.gui:FindFirstChild("CrystalWarden Weapon", true)), "+")
	eq(me.gui:FindFirstChild("Knight Boots", true), nil)

	me:press("Knight Weapon")
	ok(me:sees("Iron Sword, level 1 Weapon. Your Knight uses it."))
	ok(me:sees("Damage 66 Damage"), "60, and 10% from the sword")
	eq(me.gui:FindFirstChild("LeatherBoots", true), nil, "no boots for a hero")
	me:press("Back")
	me:press("CrystalWarden Weapon")
	ok(me:sees("Fire Staff, level 1"), "the first one that nobody uses")
	me:press("Equip")
	world:step(0.5)
	eq(me:data().Items.FireStaff.On, "CrystalWarden")
	me:press("CrystalWarden Armor")
	ok(me:sees("Iron Shield, level 2 Armor. Your Commander uses it."))
	me:press("Equip")
	world:step(0.5)
	eq(me:data().Items.IronShield.On, "CrystalWarden")
	me:press("Back")
	eq(me:read(me.gui:FindFirstChild("CrystalWarden Armor", true)), "IronShield")
	eq(me:read(me.gui:FindFirstChild("Commander Armor", true)), "+")

	me:give("PlayerBuildings", { n1 = { 18, 24, 7, 2, 0, 0 } })
	eq(me.gui:FindFirstChild("Commander Armor", true).Visible, false, "locked again: nothing to fill")
	me:press("Big Commander")
	me:press("Items", "Your Army")
	me:press("IronShield")
	me:press("Equip")
	ok(me:sees("You need Hero Camp level 3 first"))
	world:step(0.5)
	eq(me:data().Items.IronShield.On, "CrystalWarden")
	world:check()
end)

test("a troop's item: one for all of them, shown on the card in the army; spells have none", function()
	local me, world = player(1, {
		Troops = World.army(3, 2, 0, 0, 0, 0, 0, 1),
		Items = { LuckyClover = { Level = 1 }, LeatherBoots = { Level = 2, On = "Goblin" } },
		PlayerBuildings = { n1 = { 18, 24, 7, 1, 0, 0 }, altar = { 2, 2, 6, 3, 0, 1 }, forge = { 8, 2, 42, 1, 0, 1 } },
	})
	me:press("Army", "Menu")
	ok(me:sees("x3 Level 1 LeatherBoots"), table.concat(me:texts(), " | "))
	me:press("My Barbarian")
	me:press("Barbarian Any")
	ok(me:sees("Lucky Clover, level 1 Charm."), "a troop can use every kind")
	ok(me:sees("every Barbarian gets the bonus"))
	me:press("Equip")
	world:step(0.5)
	eq(me:data().Items.LuckyClover.On, "Barbarian")
	me:press("LeatherBoots")
	ok(me:sees("Leather Boots, level 2 Boots. Your Goblins use it."))
	ok(me:sees("Speed 2 > 2.5"), table.concat(me:texts(), " | "))
	me:press("Equip")
	world:step(0.5)
	eq(me:data().Items.LeatherBoots.On, "Barbarian")
	eq(me:data().Items.LuckyClover.On, nil, "one item for each kind of troop")
	me:press("Back")
	ok(me:sees("x2 Level 1 LeatherBoots"), "now on the Barbarians")
	eq(me:sees("x3 Level 1 LeatherBoots"), nil)

	me:press("My Lightning")
	eq(me.gui:FindFirstChild("Lightning Any", true), nil)
	ok(me:sees("Space 5"))
	world:check()
end)

test("the bag: what is found, who can use it, and what they give back for it", function()
	local me, world = player(3, {
		Items = { IronSword = { Level = 1, On = "Goblin" }, FireStaff = { Level = 2 }, LeatherBoots = { Level = 5 } },
	})
	eq(me:read(me.gui:FindFirstChild("Bag", true)), "Bag Items 2", "two that nobody uses")
	me:press("Bag", "Menu")
	ok(me:sees(`Found 3/{#ItemConfig.ALL} Items`))
	ok(me:sees("Fire Staff, level 2 Weapon. Nobody uses it."), "starts with one that nobody uses")
	eq(me:read(me.gui:FindFirstChild("Give Goblin", true)):find("IronSword") ~= nil, true, "what it uses now")
	eq(me.gui:FindFirstChild("Give CrystalWarden", true), nil, "not here yet")
	me:press("Give Goblin")
	world:step(0.5)
	eq(me:data().Items.FireStaff.On, "Goblin")
	eq(me:data().Items.IronSword.On, nil)
	ok(me:sees("Fire Staff, level 2 Weapon. Your Goblins use it."))
	me:press("Unequip")
	world:step(0.5)
	eq(me:data().Items.FireStaff.On, nil)
	me:press("Give Knight")
	world:step(0.5)
	eq(me:data().Items.FireStaff.On, "Knight")
	me:press("Give Knight")
	world:step(0.5)
	eq(me:data().Items.FireStaff.On, nil, "a second tap takes it off")

	me:press("LeatherBoots", "Your Bag")
	ok(me:sees("Leather Boots, level 5 (highest) Boots. Nobody uses it. +54% walking speed"))
	eq(me.gui:FindFirstChild("Give Knight", true), nil, "no boots for a hero")
	eq(me:sees("The small picture"), nil, "nobody uses anything now")
	me:press("Give Commander")
	world:step(0.5)
	eq(me:data().Items.LeatherBoots.On, "Commander")
	me:press("GoldenBell", "Your Bag")
	ok(me:sees("Golden Bell, not found yet Charm. Win a star in a raid to find one."))
	eq(me:sees("Who gets it?"), nil)
	world:check()
end)

test("the slots on the Commander's card: what goes on the raid, what is empty, what comes later", function()
	local me, world = player(3, {
		TroopLevels = { Commander = { Level = 3, DoneAt = 0 } },
		Skills = { Meteor = { Level = 1, IsOn = true }, WarDrums = { Level = 2 } },
	})
	local function slot(index: number): string
		return me:read(me.gui:FindFirstChild(`Skill{index}`, true))
	end
	me:press("Army", "Menu")
	me:press("My army", "Your Army")
	me:press("Big Commander")
	eq(slot(1), "Meteor")
	eq(slot(2), "+")
	eq(slot(3), "Lock")
	me:press("WarDrums")
	me:press("Skill1")
	ok(me:sees("Meteor, level 1"), "a slot opens its skill")
	me:press("Skill2")
	ok(me:sees("Pick a skill and equip it"))
	me:press("Skill3")
	ok(me:sees("Your Commander needs level 5 for this"))

	me:press("WarDrums")
	me:press("Equip")
	world:step(0.5)
	eq(slot(1) .. slot(2), "WarDrumsMeteor", "in the order of the cards")
	me:give("TroopLevels", { Commander = { Level = 5, DoneAt = 0 } })
	world:step(1)
	eq(slot(3), "+")
	me:press("Info", "Your Army")
	eq(me.gui:FindFirstChild("Skill1", true), nil, "only next to the skills")
	world:check()
end)

test("a hero's page tells what the skill does and how to use it", function()
	local me, world = player(4, { Skills = { CrystalShield = { Level = 3 } } })
	local function openPage(hero: string)
		me:press("Army", "Menu")
		me:press("My army", "Your Army")
		me:press(`Big {hero}`)
		world:step(0.5)
	end
	openPage("Knight")
	local first, second = SkillConfig.LevelData("CallToArms", 1).Count, SkillConfig.LevelData("CallToArms", 2).Count
	ok(me:sees("Call To Arms, level 1", "Barbarians", `{first} > {second} called`))
	ok(me:sees("In a raid, drop the Knight, then tap the card again"))
	eq(me:sees("Roll a skill"), nil, "only the Commander rolls")
	eq(me:sees("Equip"), nil, "a hero always has the skill")
	me:press("Close", "Your Army")
	openPage("CrystalWarden")
	ok(me:sees("Crystal Shield, level 3"))
	world:check()
end)

test("skills: the camp and the Commander's level are the limits", function()
	local me, world = player(3, {
		Aethers = 5000,
		Skills = { Meteor = { Level = 1, IsOn = true }, FirstAid = { Level = 1 }, WarDrums = { Level = 1 } },
	})
	local function act(action: string, skill: string)
		me:forge("C2S_SKILL_ACTION", { Action = action, Skill = skill })
		world:step(0.5)
	end
	act("Carry", "FirstAid")
	ok(me:sees("Unequip another skill first"))
	eq(me:data().Skills.FirstAid.IsOn, nil)
	me:give("TroopLevels", { Commander = { Level = 3, DoneAt = 0 } })
	act("Carry", "FirstAid")
	eq(me:data().Skills.FirstAid.IsOn, true)
	act("Carry", "Meteor")
	act("Carry", "WarDrums")
	eq(SkillConfig.CountOn(me:data().Skills), 2)
	act("Carry", "SkyStrike")
	act("Carry", "CallToArms")
	eq(me:data().Skills.SkyStrike, nil)
	eq(me:data().Skills.CallToArms, nil)

	act("Upgrade", "CallToArms")
	eq(me:data().Skills.CallToArms.Level, 2, "hero skills start at level 1")
	eq(me:data().Aethers, 5000 - SkillConfig.LevelData("CallToArms", 2).UpgradeCost)
	act("Upgrade", "FirstAid")
	act("Upgrade", "FirstAid")
	eq(me:data().Skills.FirstAid.Level, 3)
	eq(me:data().Skills.FirstAid.IsOn, true, "still in the hand")
	local money = me:data().Aethers
	act("Upgrade", "FirstAid")
	ok(me:sees("You need a level 4 Hero Camp first"))
	act("Upgrade", "CrystalShield")
	act("Upgrade", "SkyStrike")
	act("Upgrade", "junk")
	eq(me:data().Aethers, money)
	eq(me:data().Skills.CrystalShield, nil, "the Warden is not here yet")
	world:check()
end)

-- ── raid จริงทั้งสองฝั่ง ──────────────────────────────────────────
test("upgrading and equipping skills with the buttons", function()
	local me, world = player(3, {
		Aethers = 5000,
		TroopLevels = { Commander = { Level = 3, DoneAt = 0 } },
		Skills = { Meteor = { Level = 1, IsOn = true }, FirstAid = { Level = 5 }, WarDrums = { Level = 3 } },
	})
	local function press(row: string, button: string)
		me:pressRow(row, button)
		world:step(0.5)
	end
	me:press("Army", "Menu")
	me:press("My army", "Your Army")
	me:press("Big Commander")

	me:press("Meteor")
	ok(me:sees("Upgrade 750 Aethers"))
	press("Meteor, level 1", "Upgrade")
	eq(me:data().Skills.Meteor.Level, 2)
	eq(me:data().Skills.Meteor.IsOn, true, "still in the hand")
	eq(me:data().Aethers, 4250)
	press("Meteor, level 2", "Unequip")
	eq(me:data().Skills.Meteor.IsOn, nil)
	press("Meteor, level 2", "Equip")
	eq(me:data().Skills.Meteor.IsOn, true)

	me:press("FirstAid")
	ok(me:sees("First Aid, level 5 (highest)"))
	eq(me:sees("Upgrade", "Aethers"), nil, "nothing left to buy")
	press("First Aid", "Equip")
	eq(me:data().Skills.FirstAid.IsOn, true)
	me:press("WarDrums")
	press("War Drums", "Equip")
	ok(me:sees("Unequip another skill first"))
	press("War Drums", "Upgrade")
	ok(me:sees("You need Hero Camp level 4 first"))
	eq(me:data().Skills.WarDrums.Level, 3)

	me:press("Back")
	me:press("Big Knight")
	press("Call To Arms, level 1", "Upgrade")
	eq(me:data().Skills.CallToArms.Level, 2, "hero skills go up the same way")
	local now, later = SkillConfig.LevelData("CallToArms", 2).Count, SkillConfig.LevelData("CallToArms", 3).Count
	ok(me:sees("Call To Arms, level 2", `{now} > {later} called`))
	world:check()
end)

test("the Commander walks at home from camp level 3, and never guards a computer's base", function()
	local me, world = player(2)
	local heroes = me:controller("HomeHeroController")._heroes
	eq(heroes[COMMANDER], nil)
	me:give("PlayerBuildings.n1", { 18, 24, 7, 3, 0, 0 })
	world:step(1)
	ok(heroes[COMMANDER] and heroes[KNIGHT])
	eq(heroes[COMMANDER].Model:GetAttribute("UnitType"), "Commander")
	local Army = get("Army")
	local buildings = { camp = { 18, 24, 7, 5, 0, 0 } }
	eq(#Army.Guards(buildings, { TroopLevels = {} }, 0), 3)
	eq(#Army.Guards(buildings, { IsComputer = true }, 0), 2)
	world:check()
end)

test("a raid with everything: hero cards turn into skill cards, both sides agree, the owner sees it again", function()
	for _, latency in { 0.02, 0.4 } do
		local me, world = player(4, {
			Troops = World.army(6, 6),
			Trophies = 100,
			Raids = 9,
			TroopLevels = { Commander = { Level = 5, DoneAt = 0 } },
			Items = {
				IronSword = { Level = 3, On = "Commander" },
				LeatherBoots = { Level = 5, On = "Goblin" },
				RoyalCrown = { Level = 1, On = "Knight" },
			},
			Skills = {
				ThunderFist = { Level = 2, IsOn = true },
				GoblinGang = { Level = 1, IsOn = true },
				FrostRing = { Level = 1, IsOn = true },
				Meteor = { Level = 5 },
			},
		}, { latency = latency })
		for userId = 21, 24 do
			world:rival(userId, {
				Trophies = 100,
				Raids = 9,
				PlayerBuildings = {
					n1 = { 24, 30, 1, 1, 0, 0 },
					n2 = { 10, 20, MINE, 1, 0, 0 },
					n3 = { 15, 12, TURRET, 3, 0, 0 },
					n4 = { 30, 20, 7, 4, 0, 0 },
					n5 = { 20, 20, MINE, 1, 0, 0 },
				},
				Items = { DragonScale = { Level = 5, On = "Commander" } },
			})
		end
		for userId = 11, 14 do -- คู่ต่อสู้ธรรมดา: ไม่ต้องเจอในเทสนี้
			world:saved(userId).ShieldUntil = 2e9
		end
		me:search()
		eq(cards(me), "Goblin Barbarian Knight CrystalWarden Commander")
		eq(#me:controller("BattleController")._state.Guards, 3)
		me:deploy(COMMANDER, 26, 14)
		eq(cards(me), "Goblin Barbarian Knight CrystalWarden ThunderFist FrostRing GoblinGang")
		me:deploy(KNIGHT, 26, 13)
		me:deploy(GOBLIN, 27, 14)
		me:deploy(BARBARIAN, 27, 13)
		eq(cards(me), "Goblin Barbarian CallToArms CrystalWarden ThunderFist FrostRing GoblinGang")
		world:step(1)
		me:press("GoblinGang")
		me:press("GoblinGang")
		world:step(0.7)
		me:press("FrostRing")
		me:press("CallToArms")
		world:step(1.3)
		me:press("ThunderFist")
		me:deploy(GOBLIN, 27, 14)
		me:deploy(WARDEN, 27, 14)
		world:step(0.4)
		me:press("CrystalShield")
		local shown = waitForEnd(me)
		agree(me, shown)
		local used = 0
		for _, deployment in me:match().Deployments do
			used += if deployment.Skill then 1 else 0
		end
		local function heard(name: string): number
			local count = 0
			for _, sound in me.sounds do
				count += if sound.Name == name then 1 else 0
			end
			return count
		end
		ok(heard("HeroDeploy") > 0, "a hero has a horn")
		ok(heard("Summon") > 0 and heard("Frost") > 0 and heard("Shield") > 0, "a skill sounds like its look")
		eq(used, 5)
		ok(shown.Stars > 0, `{shown.Stars} stars`)
		eq(me:data().Moonstones, shown.Stars)

		-- เจ้าของฐานดูย้อนหลัง: คนบุกคือแม่ทัพของคนอื่น ฮีโร่ที่เฝ้าฐานคือของตัวเอง
		local owner = me:match().Target.UserId
		local bob = me.server.world:server():join({ UserId = owner, Name = "Bob" })
		world:step(20)
		local fight = bob:controller("BattleController")
		bob:pressRow("Me Won against you", "Replay")
		world:step(1)
		local result, slowest = nil, 0
		for _ = 1, 3000 do
			if not fight:IsAway() then
				break
			end
			result = fight:GetResult()
			slowest += 1
			world:step(0.05)
		end
		eq(result.DestroyedPercent, shown.DestroyedPercent)
		eq(result.Stars, shown.Stars)
		world:check()
	end
end)

test("a skill card goes grey when it was used, and when its hero falls", function()
	local me, world = player(3, { Troops = World.army(5), Skills = { FirstAid = { Level = 1, IsOn = true } } })
	me:search()
	me:deploy(COMMANDER, 2, 2)
	ok(me:sees("First Aid", "Ready"), table.concat(me:texts(), " | "))
	me:controller("BattleController")._state.Units[1].Hp = 0
	world:step(0.5)
	eq(me:sees("First Aid", "Ready"), nil)
	me:press("FirstAid")
	world:step(0.5)
	eq(#me:match().Deployments, 1, "nothing was sent")
	world:check()
end)

test("what a raid finds: Moonstones for every star and one item, told before the save has it", function()
	local me, world = player(3, { Troops = World.army(20, 10), Items = { IronSword = { Level = 1, On = "Knight" } } })
	local target = me:search().Target
	ok(ItemConfig.Get(target.Item))
	local before = me:data().Items[target.Item]
	for index = 0, 9 do
		me:deploy(GOBLIN, 16, 20 + index % 3)
	end
	local shown = waitForEnd(me)
	eq(shown.Stars, 3)
	eq(me:data().Moonstones, 3)
	local found = me:data().Items[target.Item]
	eq(found.Level, if before then before.Level + 1 else 1)
	eq(found.On, if before then before.On else nil)
	ok(me:sees("Star bonus", "+3 Moonstones"))
	world:step(2)
	eq(me.sounds[#me.sounds].Name, "ItemFound", "after the last star")
	ok(me:sees("You found", `{ItemConfig.Display(target.Item)}{if before then ", now level 2" else ""} {target.Item}`))
	world:check()

	-- ไม่มีดาว = ไม่ได้อะไร
	me:press("Return home")
	world:step(2)
	local items = World.copy(me:data().Items)
	me:search()
	me:deploy(GOBLIN, 1, 1)
	me:giveUp()
	world:step(3)
	eq(me:data().Moonstones, 3)
	for name, item in me:data().Items do
		eq(item.Level, items[name].Level)
	end
	world:check()
end)

test("everything at the top: nothing left to find, and nothing breaks", function()
	local items = {}
	for _, name in ItemConfig.ALL do
		items[name] = { Level = ItemConfig.MAX_LEVEL }
	end
	local me, world = player(3, { Troops = World.army(20), Items = items })
	eq(me:search().Target.Item, nil)
	for index = 0, 9 do
		me:deploy(GOBLIN, 16, 20 + index % 3)
	end
	eq(waitForEnd(me).Stars, 3)
	eq(me:sees("You found"), nil)
	world:check()
end)

test("cheating: skills that were not brought, too early, or twice", function()
	local me, world = player(3, {
		Troops = World.army(5),
		Skills = { FirstAid = { Level = 1, IsOn = true }, Meteor = { Level = 5 } },
	})
	local function use(skill: string, tick: number)
		me:forge("C2S_USE_SKILL", { Skill = skill, Tick = tick })
	end
	use("FirstAid", 0) -- ไม่ได้อยู่ใน raid
	me:search()
	use("FirstAid", 0)
	eq(#me:match().Deployments, 0, "the Commander is not on the field")
	me:deploy(COMMANDER, 2, 2)
	world:step(1)
	use("Meteor", 5)
	use("junk", 5)
	use("CallToArms", 5)
	use("FirstAid", 900)
	eq(#me:match().Deployments, 1)
	use("FirstAid", 5)
	use("FirstAid", 6)
	eq(#me:match().Deployments, 2)
	me:give("Items", { IronSword = { Level = 5 } })
	me:forge("C2S_WEAR_ITEM", { Item = "IronSword", UnitEnum = COMMANDER })
	eq(me:match().Kits.Commander.Bonus.Damage, nil, "too late for this raid")
	world:step(1)
	world:check()
end)

test("a raid with a Witch: the screen and the server count the same Skeletons, and nobody can own one", function()
	local WITCH, SKELETON = 18, 19
	local me, world = player(3, {
		Troops = { { UnitEnum = WITCH, DoneAt = 0 }, { UnitEnum = WITCH, DoneAt = 0 } },
		Items = { IronSword = { Level = 1 } },
	})
	me:forge("C2S_WEAR_ITEM", { Item = "IronSword", UnitEnum = SKELETON })
	eq(me:data().Items.IronSword.On, nil)
	for _, action in { "Train", "Upgrade", "FinishNow", "Dismiss" } do
		me:forge("C2S_TROOP_ACTION", { UnitEnum = SKELETON, Action = action })
	end
	eq(#me:data().Troops, 2)
	eq(me:data().TroopLevels.Skeleton, nil)
	me:press("Army", "Menu")
	me:press("Train", "Your Army")
	ok(me:sees("Witch"))
	eq(me:sees("Skeleton"), nil, "not in the list")
	me:press("Close", "Your Army")

	me:search()
	me:deploy(WITCH, 16, 20)
	world:step(1)
	me:forge("C2S_DEPLOY_TROOP", { UnitEnum = SKELETON, Gridx = 1, Gridz = 1, Tick = 5 })
	eq(#me:match().Deployments, 1)
	local bones = 0
	for _, unit in me:controller("BattleController")._state.Units do
		if unit.UnitEnum == SKELETON then
			bones += 1
			ok(me:controller("BattleController")._unitModels[unit.UnitId], "every Skeleton can be seen")
		end
	end
	eq(bones, 2)
	me:deploy(WITCH, 16, 22)
	local shown = waitForEnd(me)
	local result = me:match().Result
	eq(
		`{result.Stars} {result.DestroyedPercent} {result.Reason}`,
		`{shown.Stars} {shown.DestroyedPercent} {shown.Reason}`
	)
	world:check()
end)

process.exit(testkit.run())
