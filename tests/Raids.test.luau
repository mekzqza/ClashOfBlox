--!nonstrict
-- raid ผ่านเกมจริงทั้งสองฝั่ง: หาคู่ต่อสู้ วางทหาร server เล่นซ้ำ ให้รางวัล และกันโกง

local process = require("@lune/process")
local testkit = require("./testkit")
local World = require("./world")
local test, eq, ok = testkit.test, testkit.eq, testkit.ok

-- ฐานเป้าหมายที่มีตึกครบแบบ รวมป้อมที่ยังสร้างไม่เสร็จ (n6)
local TARGET = {
	n1 = { 24, 30, 1, 1, 0, 0 },
	n2 = { 10, 20, 10, 1, 0, 0 },
	n3 = { 15, 12, 2, 1, 0, 0 },
	n4 = { 15, 25, 4, 1, 0, 0 },
	n5 = { 30, 8, 7, 1, 0, 0 },
	n6 = { 6, 6, 2, 0, 2e9, 0 },
	n10 = { 20, 20, 10, 1, 0, 0 },
}
local COMPUTER = 0 -- RaidConfig.COMPUTER
local TWO_MINES = { a = { 10, 20, 10, 1, 0, 0 }, b = { 20, 20, 10, 1, 0, 0 } }

-- ผู้เล่นที่มีทหารเต็ม กับคู่ต่อสู้ออฟไลน์ (คนที่โดนตีแล้วมีโล่ ตีหลายรอบต้องมีหลายคน)
local function raider(target, options, rivals)
	local world = World.new(options)
	if target then
		for userId = 8, 7 + (rivals or 1) do
			world:rival(userId, { PlayerBuildings = target, MapSkin = 3, Crystals = 777 })
		end
	end
	world:save(7, { Troops = World.army(10, 5, 20) })
	local server = world:server()
	local me = server:join({ UserId = 7, Name = "Me" })
	me.ended = me:record("LOCAL_RAID_ENDED")
	me.trophies = 0
	return me, world, server
end

local function giveUp(me)
	me:giveUp()
	me.world:step(3)
end

local function waitForEnd(me)
	local before = #me.ended
	for _ = 1, 4000 do
		if #me.ended > before then
			me.world:step(1)
			return me.ended[#me.ended]
		end
		me.world:step(0.05)
	end
	error("the raid never ended", 2)
end

-- server ได้ผลเดียวกับที่ผู้เล่นเห็น และจ่ายตามนั้น
local function agree(me, moneyBefore)
	me.world:check()
	local result, shown = me:match().Result, me.ended[#me.ended]
	ok(result, "server has a result")
	eq(result.Reason, shown.Reason)
	eq(result.Stars, shown.Stars)
	eq(result.DestroyedPercent, shown.DestroyedPercent)
	local target = me:match().Target
	local loot = target.StarBonus * result.Stars
	for _, id in result.Destroyed do
		loot += if target.Loot[id] then target.Loot[id].Crystals else 0
	end
	eq(me:data().Crystals - moneyBefore, loot, "loot")
	me.trophies += if result.Stars > 0 then target.Win * result.Stars // 3 else -target.Lose
	eq(me:data().Trophies, me.trophies, "trophies")
	eq(me:controller("PlayerDataController"):Get("Crystals"), me:data().Crystals)
	return result
end

local function fight(me)
	local world = me.world
	me:deploy(1, 16, 21)
	me:deploy(1, 16, 22)
	world:step(0.75)
	me:deploy(2, 5, 22)
	me:deploy(3, 30, 34)
	world:step(1)
	me:deploy(3, 32, 14)
	world:step(1.3)
	me:deploy(1, 16, 5)
	me:deploy(2, 34, 30)
	world:step(1)
	for index = 1, 6 do
		me:deploy(1, 22 + index, 27)
		world:step(0.13)
	end
end

local function deployAll(me, unitEnum: number, total: number, x: number, z: number)
	for index = 0, total - 1 do
		me:deploy(unitEnum, x, z + index % 3)
	end
end

-- ── ผลการต่อสู้ ──────────────────────────────────────────────────
test("server replay equals what the player saw, on a fast and a slow connection", function()
	for _, latency in { 0.02, 0.4 } do
		local me = raider(TARGET, { latency = latency })
		local money = me:data().Crystals
		me:search()
		fight(me)
		waitForEnd(me)
		eq(agree(me, money).Reason, "AllDestroyed")
		eq(#me:match().Deployments, 13)
	end
end)

test("the same raid is identical at every frame rate", function()
	local frame = 0
	local rates = {
		1 / 60,
		1 / 144,
		1 / 7,
		function()
			frame += 1
			return 1 / 60 + (frame * 7919 % 13) / 400
		end,
	}
	local reference = nil
	for index, rate in rates do
		local me, world = raider(TARGET, { frame = rate })
		me:search()
		-- วางทุกตัวก่อนเวลาเริ่มเดิน ผลจึงขึ้นกับ simulation อย่างเดียว
		me:deploy(1, 16, 21)
		me:deploy(2, 5, 22)
		me:deploy(3, 30, 34)
		deployAll(me, 1, 6, 16, 5)
		local result = waitForEnd(me)
		world:check()
		local summary = `{result.Reason} {result.Stars} {result.DestroyedPercent} {#me:match().Deployments}`
		reference = reference or summary
		eq(summary, reference, `frame rate {index}`)
	end
end)

test("every kind of troop against every kind of defence", function()
	local fortress = {
		n1 = { 24, 30, 1, 5, 0, 0 },
		t1 = { 24, 24, 2, 3, 0, 0 },
		t2 = { 20, 30, 3, 5, 0, 0 },
		t3 = { 30, 30, 18, 2, 0, 0 },
		t4 = { 24, 36, 19, 4, 0, 0 },
		t5 = { 30, 24, 21, 1, 0, 0 },
	}
	for x = 17, 35 do
		fortress[`w{x}`] = { x, 21, 17, 2, 0, 0 }
	end
	local me, world = raider(fortress)
	me:give("Troops", World.army(5, 3, 2, 2, 5, 2, 3, 0, 0, 0, 0, 1, 1, 1))
	me:give("TroopLevels", { Archer = { Level = 3, DoneAt = 0 } })
	local money = me:data().Crystals
	me:search()
	for _, unitEnum in { 4, 4, 2, 2, 2, 1, 1, 1, 1, 1, 3, 3, 5, 5, 5, 5, 5, 6, 6, 7, 7, 7, 12, 13, 14 } do
		me:deploy(unitEnum, 20 + unitEnum * 2, 17)
		world:step(0.12)
	end
	local result = waitForEnd(me)
	agree(me, money)
	ok(result.DestroyedPercent > 0, "some of it fell")
	eq(#me:match().Deployments, 25)
end)

test("a hero guards the base: seen while scouting, comes out to fight, and the server agrees", function()
	local me = raider(TARGET)
	me:search()
	eq(#me:controller("BattleController")._state.Guards, 0, "the camp is too low")

	local world = World.new()
	world:rival(8, {
		PlayerBuildings = { camp = { 20, 20, 7, 2, 0, 0 }, mine = { 30, 20, 10, 1, 0, 0 } },
		TroopLevels = { Knight = { Level = 3, DoneAt = 1 } },
		HeroReadyAt = 2e9, -- พักฟื้นอยู่ก็ยังเฝ้าบ้าน
	})
	world:save(7, { Troops = World.army(0, 6) })
	me = world:server():join({ UserId = 7, Name = "Me" })
	me.ended, me.trophies = me:record("LOCAL_RAID_ENDED"), 0
	local money = me:data().Crystals
	me:search()
	local battle = me:controller("BattleController")
	local guard = battle._state.Guards[1]
	eq(guard.UnitLevel, 3)
	local model = battle._unitModels[guard.UnitId]
	local post = model:GetPivot().Position
	eq(post, battle:GridCoordsToWorld(19, 19, 1, 1))
	ok(model:FindFirstChildOfClass("Highlight"), "marked as theirs")
	deployAll(me, 2, 3, 12, 18)
	local farthest = 0
	for _ = 1, 60 do
		world:step(0.1)
		farthest = math.max(farthest, (model:GetPivot().Position - post).Magnitude)
	end
	ok(farthest > 8, "went to meet them")
	ok(guard.Hp < guard.MaxHp, "they hit back")
	local hits = 0
	for _, sound in me.sounds do
		hits += if sound.Name == "Hit" then 1 else 0
	end
	ok(hits > 0, "heard, although no building was touched")
	eq(battle._buildings.camp.Hp, battle._buildings.camp.MaxHp)
	ok(model:GetPivot().LookVector.X < -0.5, "looks at them, not at a building")
	deployAll(me, 2, 3, 34, 19)
	waitForEnd(me)
	agree(me, money)
	eq(me:match().State.Guards[1].Hp, guard.Hp)
	eq(next(battle._unitModels), nil)
	eq(model:FindFirstChildOfClass("Highlight"), nil, "the next one to use it may be ours")
end)

test("spells land on buildings, and a trap stays hidden until it goes off", function()
	local me, world = raider({
		a = { 10, 20, 10, 1, 0, 0 },
		b = { 20, 20, 10, 1, 0, 0 },
		trap = { 8, 21, 20, 1, 0, 0 },
	})
	me:give("Troops", World.army(10, 0, 0, 0, 0, 0, 0, 1, 1, 1))
	local money = me:data().Crystals
	me:search()
	local battle = me:controller("BattleController")
	ok(battle._buildings.trap, "part of the fight")
	eq(battle._buildingModels.trap, nil, "but not on the screen")
	ok(battle._buildingModels.a)
	me:deploy(8, 11, 21)
	eq(me:sees("further away"), nil)
	world:step(0.3)
	eq(battle._buildings.a.Hp, battle._buildings.a.MaxHp - World.UnitConfig:GetUnitLevelData("Lightning", 1).Damage)
	me:deploy(10, 6, 21)
	me:deploy(9, 6, 21)
	deployAll(me, 1, 10, 5, 20)
	world:step(1)
	eq(battle._buildings.trap.Hp, 0, "somebody stepped on it")
	waitForEnd(me)
	agree(me, money)
	eq(#me:match().Deployments, 13)
	eq(#me:data().Troops, 0, "spells are used up too")
end)

test("nobody can drop troops onto the ruins of a destroyed building", function()
	local me, world = raider(TARGET)
	local money = me:data().Crystals
	me:search()
	deployAll(me, 1, 5, 7, 20)
	for _ = 1, 400 do
		if me:controller("BattleController")._buildings.n2.Hp <= 0 then
			break
		end
		world:step(0.1)
	end
	eq(me:controller("BattleController")._buildings.n2.Hp, 0)
	me:deploy(2, 11, 21)
	world:step(0.2)
	eq(#me:match().Deployments, 5, "the tap costs nothing")
	ok(me:sees("Drop troops further away from buildings and walls"))
	waitForEnd(me)
	agree(me, money)
end)

test("time up and give up are both reproduced by the server", function()
	local me = raider(TARGET)
	local money = me:data().Crystals
	me:search()
	me:deploy(1, 1, 48)
	eq(waitForEnd(me).Reason, "TimeUp")
	agree(me, money)

	me = raider(TARGET)
	money = me:data().Crystals
	me:search()
	fight(me)
	giveUp(me)
	eq(agree(me, money).Reason, "GiveUp")
	ok(me:sees("You ended the battle"))
end)

test("losing every troop ends the raid early", function()
	local forts = { n1 = { 24, 30, 1, 1, 0, 0 } }
	for index = 0, 7 do
		forts[`t{index}`] = { 8 + (index % 4) * 3, 8 + (index // 4) * 3, 2, 1, 0, 0 }
	end
	local me, world = raider(forts)
	me:give("Troops", World.army(3))
	me:search()
	deployAll(me, 1, 3, 5, 8)
	local started = world.now
	eq(waitForEnd(me).Reason, "NoTroops")
	ok(world.now - started < 15, "ended early")
	ok(me:sees("Defeat"))
	world:check()
end)

test("scouting and leaving is not a raid; raids in a row start fresh", function()
	local me, world = raider(TWO_MINES, nil, 3)
	me:search()
	ok(me:match())
	giveUp(me)
	eq(me:match(), nil)
	eq(me.ended[1], "nil", "no result")
	eq(me:sees("Defeat"), nil)
	for _ = 1, 2 do
		me:give("Troops", World.army(10))
		local money = me:data().Crystals
		eq(#me:search().Buildings.a, 6)
		eq(me:match().State.Tick, 0)
		deployAll(me, 1, 5, 7, 20)
		deployAll(me, 1, 5, 17, 20)
		eq(waitForEnd(me).Stars, 3)
		agree(me, money)
		ok(me:sees("Victory"))
	end
	world:check()
end)

test("tapping a building, outside the zone or with the right button costs nothing", function()
	local me, world = raider(TARGET)
	me:search()
	me:deploy(1, 23, 31)
	ok(me:sees("further away from buildings"))
	me:tap(25, 31)
	world:step(2)
	me:tap(-1, 5)
	me:tap(51, 5)
	me:tap(10, 40, "Keyboard")
	me:tap(10, 40, "MouseButton2")
	world:step(0.3)
	eq(#me:match().Deployments, 0)
	me:tap(10, 40, "Touch")
	world:step(0.3)
	eq(#me:match().Deployments, 1)
	world:check()
end)

test("a missing model does not change the fight", function()
	local results = {}
	for index, options in { {}, { unitModels = { "Zombie" }, buildingModels = { "Nexus" } } } do
		local world = World.new()
		world:rival(8, { PlayerBuildings = TARGET })
		world:save(7, { Troops = World.army(10, 5, 20) })
		local me = world:server():join({ UserId = 7, Name = "Me" }, options)
		me.ended = me:record("LOCAL_RAID_ENDED")
		me.trophies = 0
		me:search()
		fight(me)
		local result = waitForEnd(me)
		world:check()
		results[index] = `{result.Reason} {result.Stars} {result.DestroyedPercent}`
	end
	eq(results[2], results[1])
end)

-- ── เครือข่ายไม่ดี ───────────────────────────────────────────────
test("a lag spike on the first deploy does not reject the next ones", function()
	local me, world = raider(TARGET)
	local money = me:data().Crystals
	me:search()
	me.lag = 2.5
	me:deploy(1, 16, 21)
	me.lag = nil
	world:step(1)
	me:deploy(1, 16, 22)
	world:step(1.2)
	me:deploy(2, 5, 22)
	waitForEnd(me)
	agree(me, money)
	eq(#me:match().Deployments, 3)
end)

test("honest raids back to back all count, even after a lag spike", function()
	local me, world = raider(TWO_MINES, { latency = 0.1 }, 4)
	for index = 1, 4 do
		me:give("Troops", World.army(10))
		me:give("Crystals", 500) -- คลังไม่เต็ม
		local money = me:data().Crystals
		me:search()
		me.lag = if index == 1 then 2.5 else nil
		me:deploy(1, 7, 20)
		me.lag = nil
		deployAll(me, 1, 4, 7, 20)
		deployAll(me, 1, 5, 17, 20)
		waitForEnd(me)
		world:step(2)
		eq(agree(me, money).Stars, 3, `raid {index}`)
	end
end)

test("a slow server spreads the replay over many frames and agrees anyway", function()
	local me, world = raider(TARGET)
	local money = me:data().Crystals
	me:search()
	fight(me)
	while #me.ended == 0 do
		world:step(0.05)
	end
	world.clockCost = 0.001 -- ทุกครั้งที่อ่านนาฬิกาเสียเวลา 1 ms
	world:step(0.2)
	eq(me:match().Result, nil, "still replaying")
	local tick = me:match().State.Tick
	world:step(0.1)
	ok(me:match().State.Tick > tick, "several ticks per frame")
	world:step(10)
	agree(me, money)
end)

test("leaving while the server still works out the raid: the reward is in the save", function()
	for _, isLast in { false, true } do -- คนสุดท้ายออก เซิร์ฟเวอร์ปิดตามทันที
		local me, world, server = raider(TARGET)
		local money = me:data().Crystals
		me:search()
		fight(me)
		while #me.ended == 0 do
			world:step(0.05)
		end
		world.clockCost = 0.001
		world:step(0.15)
		local match = me:match()
		eq(match.Result, nil, "still working")
		if isLast then
			server:close()
		else
			server:leave(me)
			world:step(10)
		end
		local target, result, save = match.Target, match.Result, world:saved(7)
		eq(result.Stars, 3)
		local loot = target.StarBonus * 3
		for _, id in result.Destroyed do
			loot += if target.Loot[id] then target.Loot[id].Crystals else 0
		end
		eq(save.Crystals - money, loot, "loot")
		eq(save.Trophies, target.Win, "trophies")
		eq(save.Moonstones, 3, "moonstones")
		ok(save.Items[target.Item], "item")
		eq(save.Experience, 30, "experience")
		world:check()
	end
end)

-- ── กันโกง ──────────────────────────────────────────────────────
test("forged messages are refused", function()
	local me, world = raider(TARGET)
	local function deploy(unitEnum, tick, x)
		me:forge("C2S_DEPLOY_TROOP", { UnitEnum = unitEnum, Gridx = x or 5, Gridz = 40, Tick = tick })
	end
	local function total()
		return #me:match().Deployments
	end
	deploy(1, 0)
	me:forge("C2S_RAID_ENDED", { Tick = 0 })
	eq(me:match(), nil, "no raid was searched")
	me:search()
	deploy(9, 0)
	deploy(1, 150)
	eq(total(), 0, "unknown unit, far future")
	for _ = 1, 15 do
		deploy(1, 0)
	end
	eq(total(), 10, "the army has 10 goblins")
	deploy(2, 3)
	deploy(2, 1)
	eq(total(), 11, "time may not go back")
	me:forge("C2S_RAID_ENDED", { Tick = 200 })
	ok(me:match().EndTick < 60, "cannot claim the full time at once")
	deploy(3, 5)
	eq(total(), 11, "the raid is closed")
	world:check()
end)

test("the base is frozen when the raid starts", function()
	local world = World.new()
	world:save(7, { Troops = World.army(10, 5, 20) })
	world:save(8, { PlayerBuildings = TARGET })
	local server = world:server()
	local them = server:join({ UserId = 8, Name = "Them" })
	local me = server:join({ UserId = 7, Name = "Me" })
	me.ended = me:record("LOCAL_RAID_ENDED")
	me.trophies = 0
	local money = me:data().Crystals
	ok(me:search().Target)
	me:deploy(1, 16, 21)
	them:move("n2", 1, 1)
	world:step(0.5)
	eq(them:data().PlayerBuildings.n2[1], 1, "really moved")
	fight(me)
	waitForEnd(me)
	agree(me, money)
end)

test("instant raids cannot earn more than their real time allows", function()
	local function earn(raids: number): number
		local me, world, server = raider(TWO_MINES)
		local battle = server:service("BattleService")
		local buildings, target = nil, nil
		server.bus:On(server.events.S2C_FOUND_RAID_TARGET, function(data)
			buildings, target = data.Buildings, data.Target
		end)
		me:search()
		local money = me:data().Crystals
		for _ = 1, raids do
			me:data().Troops = World.army(10)
			battle:RegisterMatch(me.player, buildings, { { UnitEnum = 1, TroopCount = 10, TroopLevel = 1 } }, target)
			for index = 0, 9 do
				me.zap.C2S_DEPLOY_TROOP.Fire({ UnitEnum = 1, Gridx = 7, Gridz = 20 + index % 3, Tick = 0 })
			end
			me.zap.C2S_RAID_ENDED.Fire({ Tick = 200 })
			world:step(0.05)
		end
		world:step(3)
		world:check()
		return me:data().Crystals - money
	end
	ok(earn(50) <= math.max(earn(1), 100), "spam earned more")
end)

-- ── หาคู่ต่อสู้ ──────────────────────────────────────────────────
test("raiding an offline player: their base, their skin, real loot, their save untouched", function()
	local me, world = raider({
		a = TWO_MINES.a,
		tree = { 30, 30, 4, 1, 0, 0 },
		turret = { 5, 5, 2, 0, 1, 0 }, -- ครบเวลาสร้างไปนานแล้ว
	})
	local found = me:search()
	eq(found.MapSkin, 3)
	eq(found.Target.UserId, 8)
	ok(found.Buildings.a and not found.Buildings.n4)
	eq(found.Buildings.tree, nil, "no trees in raids")
	eq(found.Buildings.turret[4], 1, "finished while its owner was away")
	giveUp(me)
	eq(world:saved(8).Crystals, 777)
	world:check()
end)

test("loot does not fit: the storage fills up and the player is told", function()
	local me = raider(TWO_MINES)
	me:give("Crystals", 1900)
	me:search()
	for index = 0, 9 do
		me:deploy(1, if index < 5 then 7 else 17, 20 + index % 3)
	end
	eq(waitForEnd(me).Stars, 3)
	eq(me:data().Crystals, 2000)
	ok(me:sees("Storage full"))
end)

test("nobody to fight: a base made by the computer, with loot but no trophies", function()
	local me, world = raider(nil)
	local money = me:data().Crystals
	me:give("ShieldUntil", 2e9)
	eq(me:search().Target.UserId, COMPUTER)
	ok(me:sees("Bandit Camp Level 1, made by the computer. To steal:"))
	eq(me:sees(" or -"), nil, "no trophies to win or lose")
	local red, server = me:controller("BattleController")._state.NoDrop, me:match().State.NoDrop
	local extra = 0
	for x = 0, 50 do
		for z = 0, 50 do
			local key = x * 100 + z + 1
			eq(red[key], server[key], `the screen and the server agree about {x},{z}`)
			extra += if red[key] then 1 else 0
		end
	end
	local plain = me.side.h:require("ReplicatedStorage.Shared.Simulation").Load(me:match().Buildings).NoDrop
	for _ in plain do
		extra -= 1
	end
	ok(extra > 0, "the ground behind the walls is red too")
	for unitEnum, total in { 10, 5, 20 } do
		deployAll(me, unitEnum, total, 1, 24)
	end
	waitForEnd(me)
	eq(agree(me, money).Stars, 3)
	ok(me:sees("Stolen"))
	eq(me:sees("Trophies"), nil)
	eq(#me:data().Troops, 0, "a real raid uses up the troops")
	eq(me:data().ShieldUntil, 2e9, "their own shield stays")
	eq((world.stores["ordered:COB_Trophies_v1"] or {})["0"], nil, "the computer is not in the ranking")
	eq(world:saved(COMPUTER), nil, "nobody gets a letter")
end)

test("a new player: three raids on the computer first, and nobody finds them until then", function()
	local world = World.new()
	world:rival(8, { PlayerBuildings = TWO_MINES })
	world:save(9, { Troops = World.army(5) })
	local server = world:server()
	local new = server:join({ UserId = 7, Name = "New" })
	local old = server:join({ UserId = 9, Name = "Old" })
	world:step(61)
	eq(world.stores["ordered:COB_Trophies_v1"]["9"], 0)
	eq(world.stores["ordered:COB_Trophies_v1"]["7"], nil, "not in the list of people to raid")
	for _ = 1, 2 do -- ไม่เจอคนเดิมสองครั้งติดกัน ถ้ายังมีคนอื่นให้ตี
		eq(old:search().Target.UserId, 8)
		giveUp(old)
	end

	for raid = 1, 3 do
		new:press("Raid log", "Menu")
		world:step(1)
		ok(new:sees("nobody can raid you yet", `That starts after 3 raids. You've finished {raid - 1}.`))
		new:press("Close", "Raid log")
		new:give("Troops", World.army(2))
		eq(new:search().Target.UserId, COMPUTER, `raid {raid}`)
		giveUp(new)
		eq(new:data().Raids, raid - 1, "only looked at the base")
		new:search()
		new:deploy(1, 1, 24)
		giveUp(new)
		eq(new:data().Raids, raid)
		eq(new:sees("From now on you raid real players") ~= nil, raid == 3)
	end
	new:give("Troops", World.army(1))
	ok(new:search().Target.UserId ~= COMPUTER)
	new:deploy(1, 1, 24)
	giveUp(new)
	eq(new:data().Raids, 4)
	eq(new:sees("From now on you raid real players"), nil, "only once")
	local met = {}
	for _ = 1, 2 do
		met[old:search().Target.UserId] = true
		giveUp(old)
	end
	ok(met[7], "the others find them at once")
	world:check()
end)

test("DataStore hangs: a computer's base instead, and the next search works", function()
	local me, world = raider(TWO_MINES)
	world.ds = "hang"
	eq(me:search().Target.UserId, COMPUTER)
	ok(world:warned("opponent search failed"))
	giveUp(me)
	world.ds = nil
	eq(me:search().Target.UserId, 8)
	world:check()
end)

test("DataStore is down when the server starts: raids against the computer", function()
	local world = World.new()
	world:rival(8, { PlayerBuildings = TWO_MINES })
	local server = world:server()
	local me = server:join({ UserId = 7, Name = "Me" })
	me:give("Troops", World.army(5))
	world.ds = "down"
	eq(me:search().Target.UserId, COMPUTER)
	giveUp(me)
	world:check()
end)

test("trophies: stake is taken at the first troop, returned with the prize, lost by quitting", function()
	local world = World.new()
	world:rival(8, { PlayerBuildings = TWO_MINES, Trophies = 300, Name = "Bob" })
	world:save(7, { Troops = World.army(10, 5, 20), Trophies = 260 })
	local server = world:server()
	local me = server:join({ UserId = 7, Name = "Me" })
	me.ended = me:record("LOCAL_RAID_ENDED")
	me.trophies = 0
	local target = me:search().Target
	eq(target.Name, "Bob")
	eq(target.Win, 32)
	eq(target.Lose, 14)
	ok(me:sees("Bob Level 1, 300 trophies. To steal:", "+32 or -14 trophies"))
	eq(target.StarBonus, 200, "260 trophies = Silver league")
	eq(me:data().Trophies, 260, "looking is free")
	deployAll(me, 1, 5, 7, 20)
	deployAll(me, 1, 5, 17, 20)
	world:step(1)
	eq(me:data().Trophies, 246)
	ok(me:sees("Bob Stolen so far: 0 Crystals 0 Aethers"))
	ok(me:sees("0%"))
	eq(waitForEnd(me).Stars, 3)
	eq(me:data().Trophies, 292)
	ok(me:sees("+32 trophies"))
	eq(world.stores["ordered:COB_Trophies_v1"]["7"], 292)

	world:rival(9, { PlayerBuildings = TWO_MINES, Trophies = 300 })
	world:step(61)
	eq(me:search().Target.UserId, 9)
	me:deploy(2, 40, 40)
	world:step(0.5)
	server:leave(me)
	world:step(10)
	eq(world:saved(7).Trophies, 292 - 15)
	world:check()
end)

test("Next: another opponent, the old base is gone, and only while scouting", function()
	local me, world = raider(TWO_MINES)
	world:rival(9, { PlayerBuildings = { c = { 30, 30, 10, 1, 0, 0 } }, Name = "Ann" })
	world:rival(8, { PlayerBuildings = TWO_MINES, Name = "Bob" })
	world:step(61)
	local first = me:search().Target.Name
	for _ = 1, 3 do
		local before = first
		me:press("Next")
		world:step(0.05)
		ok(me:sees("Looking for an opponent"))
		me:tap(5, 40)
		world:step(4)
		first = me:controller("BattleController"):GetRaid().Target.Name
		ok(first ~= before, "not the same one twice in a row")
	end
	local battle = me:controller("BattleController")
	local shown = 0
	for id in battle._buildingModels do
		ok(battle:GetRaid().Buildings[id], id)
		shown += 1
	end
	eq(shown, if first == "Ann" then 1 else 2)
	eq(#me:match().Deployments, 0)
	me:deploy(1, 5, 40)
	world:step(1)
	eq(me:sees("Next"), nil)
	battle:Next()
	world:step(3)
	eq(#me:match().Deployments, 1, "too late to change")
	giveUp(me)
	eq(me:sees("To steal:"), nil)
	world:check()
end)

test("giving up while the next opponent is being searched: home, and it stays home", function()
	local me, world = raider(TWO_MINES)
	me:search()
	eq(me:sees("Raid log"), nil, "the menu is hidden")
	me:press("Next")
	world:step(0.05)
	ok(me:sees("Looking for an opponent"))
	me:giveUp()
	world:step(5)
	ok(me:sees("Raid log"), "the menu is back")
	eq(me:sees("Go home"), nil)
	eq(me:sees("Looking for an opponent"), nil)
	eq(next(me:controller("BattleController")._buildingModels), nil)
	ok(me:search().Target, "and the next raid works")
	ok(me:sees("To steal:"))
	world:check()
end)

test("opponents have about as many trophies as we do", function()
	local world = World.new()
	for userId = 100, 199 do
		world:rival(userId, { PlayerBuildings = TWO_MINES, Trophies = (userId - 100) * 30 }) -- 0 ถึง 2970
	end
	world:save(7, { Troops = World.army(1), Trophies = 1500 })
	local me = world:server():join({ UserId = 7, Name = "Me" })
	for _ = 1, 6 do
		local target = me:search().Target
		ok(math.abs(target.Trophies - 1500) <= 810, `met someone with {target.Trophies}`)
		giveUp(me)
	end
	world:check()
end)

test("ranking window: the best players of the whole game, by name", function()
	local world = World.new()
	world:rival(8, { PlayerBuildings = TWO_MINES, Trophies = 900 })
	world:rival(9, { PlayerBuildings = TWO_MINES, Trophies = 1200 })
	world:save(7, { Trophies = 450 })
	local me = world:server():join({ UserId = 7, Name = "Me" })
	world:step(1)
	me:press("450", "Menu")
	world:step(1)
	ok(me:sees("Silver league", "450 of 500 trophies for Gold"))
	ok(me:sees("1. User9 1,200 trophies"))
	ok(me:sees("3. User7 450 trophies"))
	world:check()
end)

test("request spam gets one answer every two seconds", function()
	local me, world, server = raider(TWO_MINES)
	local answers = 0
	server.bus:On(server.events.S2C_FOUND_RAID_TARGET, function()
		answers += 1
	end)
	local before = world.requests
	for _ = 1, 500 do
		me.zap.C2S_REQUEST_FINDING_RAID.Fire()
		world:step(0.02)
	end
	ok(answers >= 3 and answers <= 6, `{answers} answers in 10s`)
	ok(world.requests - before < 30, `{world.requests - before} DataStore requests in 10s`)
	world:check()
end)

test("an answer that was never sent does not open a second search", function()
	local me, world, server = raider(TWO_MINES)
	local answers = 0
	server.bus:On(server.events.S2C_FOUND_RAID_TARGET, function()
		answers += 1
	end)
	local start = world.now
	for _ = 1, 100 do
		me.zap.C2S_REQUEST_FINDING_RAID.Fire()
		me:forge("C2S_RAID_TARGET_ARRIVED", {})
	end
	world:step(3)
	local most = (world.now - start) / 2 + 1
	ok(answers >= 1 and answers <= most, `{answers} answers in {world.now - start} s`)
	world:check()
end)

test("leaving in the middle of a search leaves nothing behind", function()
	local me, world, server = raider(TWO_MINES)
	me:press("RaidButton")
	me:press("Attack!")
	world:step(0.12)
	ok(next(server:service("RaidService")._searching), "searching")
	server:leave(me)
	world:step(10)
	eq(next(server:service("RaidService")._searching), nil)
	world:check()
end)

test("an old save with missing fields can be raided", function()
	local me, world = raider(nil)
	world:rival(9, { PlayerBuildings = { a = { 10, 20, 10, 1 } } })
	world:step(61)
	local found = me:search()
	eq(found.Target.UserId, 9)
	ok(found.Buildings.a)
	world:check()
end)

process.exit(testkit.run())
