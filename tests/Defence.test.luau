--!nonstrict
-- ฝั่งคนโดนตี: เสียของและถ้วย ได้โล่ เห็นในบันทึก ไม่ว่าจะออฟไลน์หรืออยู่เซิร์ฟเวอร์ไหน

local process = require("@lune/process")
local testkit = require("./testkit")
local World = require("./world")
local test, eq, ok = testkit.test, testkit.eq, testkit.ok

local NOW = 1700000000 -- เวลาเริ่มของ World
local HOUR = 3600
local COMPUTER = 0 -- RaidConfig.COMPUTER
local BASE = {
	n1 = { 10, 20, 1, 1, 0, 0 }, -- Nexus
	n2 = { 20, 20, 10, 1, 0, NOW - 1e6 }, -- เหมืองเต็ม
	trap = { 45, 45, 20, 1, 0, 0 }, -- ไกลจากทางเดินของทหาร
}

local function rich(extra)
	local save = { PlayerBuildings = BASE, Crystals = 1000, Aethers = 1000, Trophies = 100, Name = "Bob" }
	for key, value in extra or {} do
		save[key] = value
	end
	return save
end

-- ตีจนพังหมด คืนของที่ฐานนั้นมีให้ปล้น
local function raid(me)
	local ended = me:record("LOCAL_RAID_ENDED")
	local target = me:search().Target
	ok(target.UserId ~= COMPUTER, "found a real opponent")
	for index = 0, 9 do
		me:deploy(1, if index < 5 then 7 else 17, 20 + index % 3)
	end
	for _ = 1, 4000 do
		if #ended > 0 then
			break
		end
		me.world:step(0.05)
	end
	me.world:step(1)
	eq(ended[1].Stars, 3)
	-- คลังมีแค่ Nexus (n1) ที่เหลือคือเหมือง: n2 กับ n4 ที่ทุกบัญชีมีมาตั้งแต่ต้น
	local mines = 0
	for id, bag in target.Loot do
		mines += if id == "n1" then 0 else bag.Crystals
	end
	return target.Loot.n1.Crystals, mines, target.Loot.n1.Aethers, target
end

local function thief(world, server)
	world:save(7, { Troops = World.army(10), Trophies = 100, Crystals = 0, Aethers = 0 })
	return (server or world:server()):join({ UserId = 7, Name = "Me" })
end

local function checkRobbed(world, bob, storage, mine, aethers)
	local save = bob:data()
	eq(save.Crystals, 1000 - storage)
	eq(save.Aethers, 1000 - aethers)
	eq(save.Trophies, 70)
	local now = world.now + NOW
	ok(save.ShieldUntil > now + 11.9 * HOUR and save.ShieldUntil <= now + 12 * HOUR, "3 stars = 12 hours")
	eq(#save.RaidLog, 1)
	eq(save.RaidLog[1].Stolen.Crystals, storage + mine)
	ok(bob:sees("Me Won against you", `-{storage + mine} Crystals`), "the log opens by itself")
	ok(bob:sees("Shield: 1", "Nobody can raid you now"), "12h, or almost")
end

test("offline: pays once, when they come back, also after another visit", function()
	local world = World.new()
	world:rival(8, rich())
	local server = world:server()
	local me = thief(world, server)
	local storage, mine, aethers = raid(me)
	eq(storage, 200)
	ok(mine > 0)
	eq(me:data().Crystals, storage + mine + 300)
	eq(world.stores["ordered:COB_Trophies_v1"]["8"], 70)

	local bob = world:server():join({ UserId = 8, Name = "Bob" })
	world:step(20)
	checkRobbed(world, bob, storage, mine, aethers)
	local BaseStats = bob.side.h:require("ReplicatedStorage.Shared.BaseStats")
	local left = BaseStats.Mine(bob:data().PlayerBuildings.n2, bob:data().RaidLog[1].Time)
	eq(left.Amount, left.Capacity / 2, "half of it is still in the mine")

	local crystals = bob:data().Crystals
	bob.server:leave(bob)
	world:step(20)
	local again = world:server():join({ UserId = 8, Name = "Bob" })
	world:step(40)
	eq(again:data().Crystals, crystals)
	eq(#again:data().RaidLog, 1)
	eq(again:window(), nil, "old news does not pop up again")
	world:check()
end)

test("online on the same server: immediately", function()
	local world = World.new()
	local server = world:server()
	world:save(8, rich())
	local bob = server:join({ UserId = 8, Name = "Bob" })
	local me = thief(world, server)
	local storage, mine, aethers = raid(me)
	checkRobbed(world, bob, storage, mine, aethers)
	eq(bob:controller("PlayerDataController"):Get("Crystals"), bob:data().Crystals)
	world:check()
end)

test("online on another server: within a minute, and nothing they do meanwhile is lost", function()
	local world = World.new()
	world:rival(8, rich())
	local bob = world:server():join({ UserId = 8, Name = "Bob" })
	local me = thief(world)
	local storage, mine, aethers = raid(me)
	eq(bob:data().Crystals, 1000)
	bob:give("Gems", 55)
	world:step(60)
	checkRobbed(world, bob, storage, mine, aethers)
	eq(bob:data().Gems, 55)
	bob.server:leave(bob)
	world:step(20)
	eq(world:saved(8).Gems, 55)
	eq(world:saved(8).Crystals, 1000 - storage)
	world:check()
end)

test("a shield keeps raiders away, raiding someone ends it", function()
	local world = World.new()
	world:rival(8, rich({ ShieldUntil = NOW + 100 }))
	world:save(7, { Troops = World.army(10), ShieldUntil = NOW + HOUR })
	local server = world:server()
	local me = server:join({ UserId = 7, Name = "Me" })
	eq(me:search().Target.UserId, COMPUTER, "the computer's base instead")
	me:giveUp()
	eq(me:data().ShieldUntil, NOW + HOUR)

	world:step(120)
	eq(me:search().Target.UserId, 8, "their shield is over")
	eq(me:data().ShieldUntil, NOW + HOUR, "looking keeps the shield")
	me:deploy(1, 40, 40)
	world:step(1)
	eq(me:data().ShieldUntil, 0)
	world:check()
end)

test("raids waiting in the mailbox count for the next raider: less loot, shield", function()
	local world = World.new()
	world:rival(8, rich())
	local data = nil
	local server = world:server()
	local storage, mine = raid(thief(world, server))
	server:run(function()
		data = server:service("PlayerDataService"):ViewData(8)
	end)
	world:step(1)
	eq(data.Crystals, 1000 - storage)
	eq(data.Trophies, 70)
	ok(data.ShieldUntil > NOW)
	ok(data.PlayerBuildings.n2[6] > NOW - 1e6, "mine")
	ok(mine > 0)
	eq(world:saved(8).Crystals, 1000, "the save itself is only changed by its owner's server")
	world:check()
end)

-- เจ้าของฐานโดน me ตีตอนออฟไลน์ แล้วเข้าเกมมาดู
local function robbedOwner(world)
	world:rival(8, rich({ Troops = World.army(5) }))
	local server = world:server()
	local me = thief(world, server)
	local ended = me:record("LOCAL_RAID_ENDED")
	raid(me)
	local bob = world:server():join({ UserId = 8, Name = "Bob" })
	world:step(20)
	ok(bob:sees("Me Won against you"))
	return bob, me, ended[1]
end

test("replay: the owner sees the same fight, nothing is sent, and they come home", function()
	local world = World.new()
	local bob = robbedOwner(world)
	eq(bob:controller("PlayerDataController"):Get("_Replays"), nil, "the big part stays on the server")
	local save = World.copy(bob:data())
	local battle = bob:controller("BattleController")
	bob:pressRow("Me Won against you", "Replay")
	world:step(1)
	ok(bob:sees("Replay This is how the raid on your base went"))
	ok(battle._buildingModels.trap, "the owner sees their own traps")
	eq(bob:window(), nil, "windows are closed")
	bob:tap(40, 40) -- ไม่มีการ์ดทหาร แตะสนามแล้วต้องไม่มีอะไรเกิดขึ้น
	local result, units = nil, 0
	for _ = 1, 2400 do
		if not battle:IsAway() then
			break
		end
		result = battle:GetResult()
		units = #battle._state.Units
		world:step(0.05)
	end
	eq(battle:IsAway(), false)
	eq(result.Stars, 3, "the last picture stays for a moment")
	eq(units, 10)
	world:step(1)
	eq(bob:sees("Victory"), nil)
	eq(bob:match(), nil)
	eq(#bob:data().Troops, #save.Troops)
	eq(bob:data().Trophies, save.Trophies)
	eq(next(battle._unitModels), nil)

	bob:press("Raid log", "Menu")
	bob:pressRow("Me Won against you", "Replay")
	world:step(1)
	bob:press("Go home")
	world:step(1)
	eq(battle:IsAway(), false)
	world:check()
end)

test("replay: the hero who guarded the base fights again", function()
	local world = World.new()
	world:rival(8, rich({ PlayerBuildings = { n1 = { 5, 5, 1, 1, 0, 0 }, n2 = { 30, 20, 7, 2, 0, 0 } } }))
	world:save(7, { Troops = World.army(0, 6), Trophies = 100 })
	local me = world:server():join({ UserId = 7, Name = "Me" })
	local ended = me:record("LOCAL_RAID_ENDED")
	me:search()
	local seen = me:controller("BattleController")._state.Guards[1]
	for z = 18, 23 do
		me:deploy(2, 24, z)
	end
	for _ = 1, 4000 do
		if #ended > 0 then
			break
		end
		world:step(0.05)
	end
	world:step(1)
	ok(seen.Hp < seen.MaxHp, "it did fight")

	local bob = world:server():join({ UserId = 8, Name = "Bob" })
	world:step(20)
	local battle = bob:controller("BattleController")
	bob:pressRow("Me You held them off", "Replay")
	world:step(1)
	local guard = battle._state.Guards[1]
	ok(battle._unitModels[guard.UnitId], "the owner sees their hero")
	local result = nil
	for _ = 1, 2400 do
		if not battle:IsAway() then
			break
		end
		result = battle:GetResult()
		world:step(0.05)
	end
	eq(result.DestroyedPercent, ended[1].DestroyedPercent)
	eq(guard.Hp, seen.Hp)
	world:check()
end)

test("a replay from an older version of the rules cannot be started", function()
	local world = World.new()
	local bob = robbedOwner(world)
	local log = World.copy(bob:data().RaidLog)
	log[1].Version = 0
	bob:give("RaidLog", log)
	world:step(1)
	bob:pressRow("Me Won against you", "Replay")
	world:step(1)
	eq(bob:controller("BattleController"):IsAway(), false)
	world:check()
end)

test("revenge: against the raider, once, not while they have a shield", function()
	local world = World.new()
	local bob, me = robbedOwner(world)
	me:give("ShieldUntil", world.now + NOW + 100)
	me.server:leave(me)
	world:step(10)
	bob:pressRow("Me Won against you", "Revenge")
	world:step(1)
	ok(bob:sees("Me has a shield right now"))
	eq(bob:controller("BattleController"):IsAway(), false, "still at home")
	ok(bob:sees("Me Won against you"))

	world:step(120)
	bob:pressRow("Me Won against you", "Revenge")
	world:step(4)
	eq(bob:match().Target.UserId, 7)
	ok(bob:sees("To steal:"))
	eq(bob:data().RaidLog[1].IsAvenged, nil, "looking is free")
	bob:deploy(1, 40, 40)
	world:step(1)
	eq(bob:data().RaidLog[1].IsAvenged, true)
	eq(bob:data().ShieldUntil, 0)
	bob:giveUp()
	world:step(3)

	bob:press("Raid log", "Menu")
	bob:pressRow("Me Won against you", "Revenge")
	world:step(4)
	eq(bob:controller("BattleController"):IsAway(), false, "only once")
	world:check()
end)

test("revenge pressed twice on a slow connection: the fight that started is the one that counts", function()
	local world = World.new({ latency = 0.4 })
	local bob = robbedOwner(world)
	local server = bob.server
	world:step(120)
	local army = #bob:data().Troops
	local sent = 0
	server.bus:On(server.events.S2C_FOUND_RAID_TARGET, function()
		sent += 1
	end)
	bob:pressRow("Me Won against you", "Revenge")
	repeat
		world:step(0.05)
	until sent == 1
	eq(bob:controller("BattleController"):IsAway(), false, "the answer is still on its way")
	bob:pressRow("Me Won against you", "Revenge")
	world:step(3)
	bob:deploy(1, 40, 40)
	world:step(5)
	eq(sent, 1, "the second press is ignored")
	bob:giveUp()
	world:step(3)
	eq(#bob:data().Troops, army - 1)
	eq(#bob:controller("PlayerDataController"):Get("Troops"), army - 1, "the screen shows the same")
	world:check()
end)

test("no troops: revenge tells the player to train first; forged ids do nothing", function()
	local world = World.new()
	local bob = robbedOwner(world)
	bob:give("Troops", {})
	world:step(1)
	bob:pressRow("Me Won against you", "Revenge")
	world:step(1)
	ok(bob:sees("Train some troops first"))
	bob:forge("C2S_RAID_LOG_ACTION", { Id = "nope", Action = "Replay" })
	bob:forge("C2S_RAID_LOG_ACTION", { Id = "nope", Action = "Revenge" })
	world:step(3)
	eq(bob:match(), nil)
	world:check()
end)

test("ten raids at most in the log, newest first", function()
	local me, world, server = World.solo({ Crystals = 500 })
	for index = 1, 12 do
		server:run(function()
			server:service("PlayerDataService"):SendMail(7, {
				Kind = "Raid",
				Time = NOW + index,
				UserId = 100 + index,
				Name = `Thief{index}`,
				Stars = 0,
				Percent = 10,
				Loot = { gone = { Crystals = 100, Aethers = 0 } },
				Trophies = 5,
			})
		end)
		world:step(0.1)
	end
	eq(#me:data().RaidLog, 10)
	eq(me:data().RaidLog[1].Name, "Thief12")
	eq(me:data().Crystals, 0, "never below zero")
	eq(me:data().Trophies, 60)
	eq(me:data().ShieldUntil, 0, "a defence that held gives no shield")
	ok(me:sees("Thief12 You held them off"))
	world:check()
end)

process.exit(testkit.run())
