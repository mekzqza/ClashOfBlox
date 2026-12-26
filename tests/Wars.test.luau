--!nonstrict
-- สงครามคลันผ่านเกมจริง: จับคู่ข้ามเซิร์ฟเวอร์ ตี นับดาว จบ และจ่ายรางวัลครั้งเดียว

local process = require("@lune/process")
local testkit = require("./testkit")
local World = require("./world")
local test, eq, ok = testkit.test, testkit.eq, testkit.ok

local GOBLIN = 1
local ONE_MINE = { n1 = { 20, 20, 10, 1, 0, 0 } }

-- คลันละกี่คน; ทุกคนอยู่คนละเซิร์ฟเวอร์ คนแรกของแต่ละคลันเป็นหัวหน้า
-- คืน world แล้วตามด้วยรายชื่อผู้เล่นของแต่ละคลัน
local function clans(sizes: { [string]: number }, options)
	local world = World.new(options)
	world.stores.COB_Clans_v1 = {}
	local result, userId = {}, 0
	local names = {}
	for name in sizes do
		table.insert(names, name)
	end
	table.sort(names)
	for _, name in names do
		local members = {}
		result[name] = {}
		for index = 1, sizes[name] do
			userId += 1
			world:save(userId, {
				ClanId = name,
				Trophies = userId,
				Raids = 0, -- มือใหม่ก็ตีและโดนตีในสงครามได้
				PlayerBuildings = ONE_MINE,
				Troops = World.army(20),
			})
			members[tostring(userId)] = {
				Name = `P{userId}`,
				Role = if index == 1 then "Leader" else "Member",
				Trophies = userId,
				JoinedAt = index,
				Donated = 0,
			}
			result[name][index] = userId
		end
		world.stores.COB_Clans_v1[name] = { Id = name, Version = 1, Members = members, Log = {} }
	end
	for _, list in result do
		for index, id in list do
			list[index] = world:server():join({ UserId = id, Name = `P{id}` })
		end
	end
	return world, result
end

local function act(me, action: string, userId: number?)
	me:forge("C2S_WAR_ACTION", { Action = action, UserId = userId })
	me.world:step(3)
end

local function list(world)
	return world.stores.COB_Wars_v1 and world.stores.COB_Wars_v1.List.Clans or {}
end

local function warOf(world, clanId: string)
	local entry = list(world)[clanId]
	return entry and entry.WarId and world.stores.COB_Wars_v1[entry.WarId]
end

-- ทุกคลันที่มีคู่ ต้องมีคู่คนเดียว และคู่ชี้กลับมาหากัน
local function paired(world): number
	local count = 0
	for clanId, entry in list(world) do
		if entry.WarId then
			count += 1
			local other = list(world)[entry.Opponent]
			eq(other.Opponent, clanId, "the opponent points back")
			eq(other.WarId, entry.WarId, "same war")
		end
	end
	return count
end

local function openWar(me)
	if not me.gui:FindFirstChild("Clan").Enabled then
		me:press("Clan", "Menu")
	end
	me:press("War", "Clan")
	me.world:step(1)
end

-- หนึ่งวันผ่านไป (เดินเวลาจริงในเทสช้าไป)
local function endWar(world, clanId: string)
	local war = warOf(world, clanId)
	war.EndsAt = world:time() - 200
	war.Version += 1
	for _, entry in list(world) do
		if entry.WarId == war.Id then
			entry.EndsAt = war.EndsAt
		end
	end
	world:step(45)
end

local function attack(me, enemyName: string, troops: number)
	openWar(me)
	me:pressRow(enemyName, "Attack")
	me.world:step(4)
	ok(me:sees(enemyName, "War attack: win stars for"), "the base is on screen")
	for index = 1, troops do
		me:deploy(GOBLIN, 17, 18 + index % 5)
		me.world:step(0.1)
	end
	for _ = 1, 1300 do
		if not me:controller("BattleController"):IsAway() then
			break
		end
		me.world:step(0.1)
	end
	me.world:step(3)
end

test(
	"สองคลันหาคู่: เจอกัน ฝั่งละเท่ากัน ทุกคนเห็นสงคราม",
	function()
		local world, c = clans({ Bears = 1, Dragons = 3 })
		openWar(c.Bears[1])
		c.Bears[1]:press("Start a war")
		world:step(3)
		ok(c.Bears[1]:sees("Looking for another clan"))
		openWar(c.Dragons[2])
		c.Dragons[2]:press("Start a war")
		world:step(3)
		eq(list(world).Dragons, nil, "members cannot start a war")
		openWar(c.Dragons[1])
		c.Dragons[1]:press("Start a war")
		world:step(4)
		eq(paired(world), 2)
		ok(c.Dragons[1]:sees("Dragons 0 : 0 Bears"))

		world:step(45)
		ok(c.Bears[1]:sees("Bears 0 : 0 Dragons"))
		ok(c.Bears[1]:sees("You have 2 attacks left"))
		openWar(c.Dragons[2])
		ok(c.Dragons[2]:sees("You joined after this war began"), "one against one: only the best Dragon fights")
		c.Bears[1]:press("Chat", "Clan")
		ok(c.Bears[1]:sees("War against Dragons! Everyone has 2 attacks"))
		eq(#world.stores.COB_Clans_v1.Dragons.Log, 1, "three servers, one announcement")
		world:check()
	end
)

test(
	"ห้าคลันเริ่มหาพร้อมกันคนละเซิร์ฟเวอร์: ได้สองคู่ เหลือหนึ่ง ไม่มีใครได้สองคู่",
	function()
		for seed = 1, 4 do
			local world, c = clans(
				{ A1x = 1, B1x = 1, C1x = 1, D1x = 1, E1x = 1 },
				{ seed = seed, storeDelay = 0.1 * seed }
			)
			for _, members in c do
				members[1].zap.C2S_WAR_ACTION.Fire({ Action = "Start" })
				world:step(0.03 * seed)
			end
			world:step(70)
			eq(paired(world), 4)
			world:check()
		end
	end
)

test(
	"ตีในสงคราม: ได้ดาวให้คลัน ไม่ได้ของ ไม่เสียถ้วย ฝั่งตรงข้ามไม่โดนปล้น",
	function()
		local world, c = clans({ Bears = 1, Dragons = 1 })
		local bear, dragon = c.Bears[1], c.Dragons[1]
		act(bear, "Start")
		act(dragon, "Start")
		world:step(25)
		dragon:give("ShieldUntil", world:time() + 9999)
		local trophies, crystals = bear:data().Trophies, bear:data().Crystals
		local lost = dragon:data().Crystals
		local loot = bear:watch("loot")
		attack(bear, "P2", 15)
		eq(#loot, 0, "it does not look like stealing either")
		ok(bear:sees("100% destroyed", "War attack for Bears. Star Star Star"))
		eq(bear:data().Trophies, trophies)
		eq(bear:data().Crystals, crystals)
		ok(#bear:data().Troops <= 5, "troops are used up")
		eq(bear:data().Experience, 30)
		eq(dragon:data().Crystals, lost)
		eq(#dragon:data().RaidLog, 0)
		ok(dragon:data().ShieldUntil > world:time(), "still has the shield")

		local base = warOf(world, "Bears").Sides.Dragons["2"]
		eq(base.Stars, 3)
		eq(base.By, "P1")
		world:step(25)
		openWar(dragon)
		ok(dragon:sees("Dragons 0 : 3 Bears"))
		ok(dragon:sees("P2 Best attack: P1 3/3, 100% Star"))
		world:check()
	end
)

test(
	"ตีได้คนละ 2 ครั้ง: แค่ดูไม่นับ ออกจากเกมกลางคันนับ และผลแย่กว่าไม่ทับของเดิม",
	function()
		local world, c = clans({ Bears = 1, Dragons = 1 })
		local bear, dragon = c.Bears[1], c.Dragons[1]
		act(bear, "Start")
		act(dragon, "Start")
		world:step(25)
		local function left()
			return warOf(world, "Bears").Sides.Bears["1"].Attacks
		end

		openWar(bear)
		bear:pressRow("P2", "Attack")
		world:step(4)
		bear:press("Go home")
		world:step(3)
		eq(left(), 2, "looking is free")
		attack(bear, "P2", 12)
		eq(left(), 1)
		eq(warOf(world, "Bears").Sides.Dragons["2"].Stars, 3)

		openWar(bear)
		bear:pressRow("P2", "Attack")
		world:step(4)
		bear:deploy(GOBLIN, 17, 20)
		world:step(1)
		bear.server:leave(bear)
		world:step(10)
		eq(left(), 0)
		eq(warOf(world, "Bears").Sides.Dragons["2"].Stars, 3, "the better result stays")

		bear = dragon.server:join({ UserId = 1, Name = "P1" })
		world:step(25)
		act(bear, "Attack", 2)
		world:step(4)
		eq(bear:controller("BattleController"):IsAway(), false)
		eq(left(), 0)
		world:check()
	end
)

test(
	"ทิ้งการตีกลางคันด้วยการขอ raid ใหม่ (client โกง) ก็เสียสิทธิ์",
	function()
		local world, c = clans({ Bears = 1, Dragons = 1 })
		local bear = c.Bears[1]
		act(bear, "Start")
		act(c.Dragons[1], "Start")
		world:step(25)
		act(bear, "Attack", 2)
		world:step(3)
		bear:deploy(GOBLIN, 17, 20)
		world:step(1)
		act(bear, "Attack", 2)
		world:step(4)
		eq(warOf(world, "Bears").Sides.Bears["1"].Attacks, 1)
		world:check()
	end
)

test(
	"หมดเวลา: ประกาศผลครั้งเดียว นับชนะ และรับรางวัลได้ครั้งเดียว",
	function()
		local world, c = clans({ Bears = 2, Dragons = 2 })
		local bear, dragon = c.Bears[1], c.Dragons[1]
		act(bear, "Start")
		act(dragon, "Start")
		world:step(25)
		attack(bear, "P3", 15)
		act(bear, "Collect")
		eq(bear:data().Crystals, 500, "not before the end")

		endWar(world, "Bears")
		eq(world.stores.COB_Clans_v1.Bears.Wins, 1)
		eq(world.stores.COB_Clans_v1.Dragons.Wins, 0)
		eq(world.stores.COB_Clans_v1.Bears.Log[1].Text, "War against Dragons is over: won")
		eq(world.stores.COB_Clans_v1.Dragons.Log[1].Text, "War against Bears is over: lost")
		eq(#world.stores.COB_Clans_v1.Bears.Log, 2)

		openWar(bear)
		ok(bear:sees("Your clan won!", "900 Crystals and Aethers for you"))
		bear:press("Collect")
		world:step(3)
		eq(bear:data().Crystals, 1400)
		ok(bear:sees("Collected"))
		act(bear, "Collect")
		bear.server:leave(bear)
		world:step(10)
		bear = dragon.server:join({ UserId = 1, Name = "P1" })
		world:step(25)
		act(bear, "Collect")
		eq(bear:data().Crystals, 1400, "once is once")
		act(bear, "Attack", 3)
		eq(bear:controller("BattleController"):IsAway(), false, "too late to attack")

		act(bear, "Start")
		ok(list(world).Bears and not list(world).Bears.WarId, "ready for the next war")
		ok(world.stores.COB_Wars_v1.War1, "the other clan can still look at the old one")
		act(dragon, "Start")
		ok(warOf(world, "Bears"))
		eq(world.stores.COB_Wars_v1.War1, nil, "nobody needs it any more")
		world:check()
	end
)

-- ทุกที่ใน DataStore ที่ยังมี UserId หรือชื่อของคนนี้
local function traces(value, userId: string, name: string, path: string): { string }
	local found = {}
	if type(value) == "table" then
		for key, inner in value do
			if key == userId or key == `Player_{userId}` then
				table.insert(found, `{path}.{key}`)
			end
			table.move(traces(inner, userId, name, `{path}.{key}`), 1, 99, #found + 1, found)
		end
	elseif type(value) == "string" and value:find(name, 1, true) then
		table.insert(found, `{path} = {value}`)
	end
	return found
end

test(
	"ลบข้อมูลตามคำขอ: ไม่เหลือร่องรอยใน DataStore ไหนเลย คนอื่นเล่นต่อได้",
	function()
		local world, c = clans({ Bears = 2, Dragons = 2 })
		local bear, dragon = c.Bears[1], c.Dragons[1]
		act(bear, "Start")
		act(dragon, "Start")
		world:step(25)
		attack(bear, "P3", 15)
		attack(dragon, "P1", 15)
		bear:forge("C2S_CLAN_ACTION", { Action = "Say", Number = 1 })
		world:step(3)
		world.stores["ordered:COB_RaidTargets_v1"] = { ["1"] = 5 } -- จาก PR #31
		ok(#traces(world.stores, "1", "P1", "") >= 7, "there is something to delete")

		local function erase(userId: number): string
			local answer = "no answer"
			dragon.server:run(function()
				answer = dragon.server.side.h:require("ServerScriptService.CmdrCommands.eraseDataServer")(nil, userId)
			end)
			world:step(3)
			return answer
		end
		ok(erase(1):find("P1 is in the game right now"))
		ok(world:saved(1))

		bear.server:leave(bear)
		world:step(10)
		world.ds = "down"
		ok(erase(1):find("run it again"))
		world.ds = nil
		ok(erase(1):find("Deleted everything about P1"))
		eq(table.concat(traces(world.stores, "1", "P1", ""), "; "), "")
		ok(erase(1):find("no save"), "asking twice is fine")

		eq(world.stores.COB_Clans_v1.Bears.Members["2"].Role, "Leader")
		world:step(25)
		attack(c.Bears[2], "P4", 15)
		eq(warOf(world, "Bears").Sides.Dragons["4"].By, "P2", "the war goes on")

		bear = dragon.server:join({ UserId = 1, Name = "P1" })
		eq(bear:data().ClanId, "")
		eq(bear:data().Trophies, 0)
		world:check()
	end
)

test(
	"คลันที่รออยู่เลิกไปแล้ว: ข้ามไปหาคลันถัดไป",
	function()
		local world, c = clans({ Bears = 1, Dragons = 1, Wolves = 1 })
		act(c.Bears[1], "Start")
		c.Bears[1]:forge("C2S_CLAN_ACTION", { Action = "Leave" })
		world:step(3)
		eq(next(world.stores.COB_Clans_v1.Bears.Members), nil)
		act(c.Dragons[1], "Start")
		eq(list(world).Bears, nil, "crossed off the list")
		ok(not list(world).Dragons.WarId)
		act(c.Wolves[1], "Start")
		eq(list(world).Wolves.Opponent, "Dragons")
		eq(paired(world), 2)
		world:check()
	end
)

test(
	"DataStore ล่มระหว่างหาคู่: ไม่ค้าง เริ่มใหม่ได้",
	function()
		local world, c = clans({ Bears = 1, Dragons = 1 })
		act(c.Bears[1], "Start")
		world.ds = "down"
		act(c.Dragons[1], "Start")
		world:step(30)
		world.ds = nil
		eq(paired(world), 0)
		act(c.Dragons[1], "Start")
		world:step(25)
		eq(paired(world), 2)
		ok(warOf(world, "Bears"), "the war exists")
		world:check()
	end
)

test(
	"ส่งค่ามั่ว: ตีคนที่ไม่ได้อยู่ในสงคราม หรือไม่มีคลัน",
	function()
		local world, c = clans({ Bears = 1, Dragons = 2 })
		local bear, dragon, late = c.Bears[1], c.Dragons[1], c.Dragons[2]
		for _, me in { bear, dragon, late } do
			act(me, "Attack", 1)
			act(me, "Collect")
		end
		act(bear, "Start")
		act(dragon, "Start")
		world:step(25)
		for _, userId in { 1, 99, 0, -5, 0 / 0, 1e300, 1.5 } do
			act(bear, "Attack", userId)
		end
		act(bear, "Attack")
		eq(bear:controller("BattleController"):IsAway(), false)
		act(late, "Attack", 1)
		bear:forge("C2S_CLAN_ACTION", { Action = "Leave" })
		world:step(3)
		act(bear, "Attack", 2)
		act(bear, "Start")
		eq(bear:controller("BattleController"):IsAway(), false)
		world:check()
	end
)

process.exit(testkit.run())
