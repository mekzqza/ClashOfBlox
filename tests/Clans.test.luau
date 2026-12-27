--!nonstrict
-- คลันผ่านเกมจริง: สมาชิกอยู่คนละเซิร์ฟเวอร์ แก้คลันเดียวกันพร้อมกัน และ DataStore ล่มกลางทาง

local process = require("@lune/process")
local testkit = require("./testkit")
local World = require("./world")
local test, eq, ok = testkit.test, testkit.eq, testkit.ok

-- ผู้เล่นหลายคน คนละเซิร์ฟเวอร์; save = field ในเซฟที่ทุกคนมีเหมือนกัน
local function players(count: number, save)
	local world = World.new()
	local list = {}
	for index = 1, count do
		local data = table.clone(save or {})
		data.Crystals, data.Trophies = 1000, index * 100
		world:save(index, data)
		table.insert(list, world:server():join({ UserId = index, Name = `P{index}` }))
	end
	return world, table.unpack(list)
end

local function clanStore(world)
	return world.stores.COB_Clans_v1 or {}
end

local function create(me, name: string)
	me:press("Clan", "Menu")
	me:type("Start your own clan", name)
	me.world:step(3)
end

local function join(me, name: string)
	if not me.gui:FindFirstChild("Clan").Enabled then
		me:press("Clan", "Menu")
	end
	me:type("Search a clan", name)
	me.world:step(3)
	me:pressRow(name, "Join")
	me.world:step(3)
end

local function act(me, action: string, fields)
	local payload = table.clone(fields or {})
	payload.Action = action
	me:forge("C2S_CLAN_ACTION", payload)
	me.world:step(3)
end

test(
	"สร้างคลัน: จ่ายเงิน ชื่อถูกจัดรูป คนอื่นใช้ชื่อเดิมไม่ได้และได้เงินคืน",
	function()
		local world, me, other = players(2)
		create(me, "  red   DRAGONS ")
		eq(me:data().ClanId, "Red Dragons")
		eq(me:data().Crystals, 500)
		ok(me:sees("Red Dragons"), "window title")
		ok(me:sees("P1 started the clan"))

		create(other, "red dragons")
		eq(other:data().ClanId, "")
		eq(other:data().Crystals, 1000, "paid back")
		world:check()
	end
)

test(
	"ชื่อที่ใช้ไม่ได้: สั้นไป ยาวไป คำต้องห้าม; เงินไม่พอก็สร้างไม่ได้",
	function()
		local world, me = players(1)
		for _, name in { "ab", ("x"):rep(21), "badword gang", "a\1bc" } do
			act(me, "Create", { Text = name })
			eq(me:data().ClanId, "", name)
		end
		eq(me:data().Crystals, 1000)
		me:give("Crystals", 499)
		act(me, "Create", { Text = "Poor Clan" })
		eq(me:data().ClanId, "")
		eq(me:data().Crystals, 499)
		eq(next(clanStore(world)), nil, "nothing was written")
		world:check()
	end
)

test(
	"เข้าคลันจากอีกเซิร์ฟเวอร์: เห็นกันและแชทถึงกัน",
	function()
		local world, me, friend = players(2)
		create(me, "Dragons")
		join(friend, "Dragons")
		eq(friend:data().ClanId, "Dragons")
		ok(friend:sees("P1 started the clan"), "friend sees the clan")
		world:step(20)
		ok(me:sees("P2 joined"), "leader hears about it")

		friend:press("Good job!")
		world:step(22)
		ok(me:sees("P2: Good job!"), "chat arrives")
		me:press("Members", "Clan")
		ok(me:sees("Dragons 300 trophies 2/30 Members"))
		ok(me:sees("1. P2 Member, gave 0 spaces of troops 200 trophies"))
		ok(me:sees("2. P1 Leader, gave 0 spaces of troops 100 trophies"))
		world:check()
	end
)

test(
	"สองเซิร์ฟเวอร์เข้าคลันพร้อมกัน ไม่มีใครหาย; คลันเต็มแล้วเข้าไม่ได้",
	function()
		local world, me, second, third, fourth = players(4)
		create(me, "Dragons")
		local members = clanStore(world).Dragons.Members
		for index = 101, 127 do
			members[tostring(index)] = { Name = `X{index}`, Role = "Member", Trophies = 0, JoinedAt = 1 }
		end -- 28 คน
		second.zap.C2S_CLAN_ACTION.Fire({ Action = "Join", Text = "Dragons" })
		third.zap.C2S_CLAN_ACTION.Fire({ Action = "Join", Text = "Dragons" })
		world:step(3)
		ok(clanStore(world).Dragons.Members["2"] and clanStore(world).Dragons.Members["3"], "both are in")
		act(fourth, "Join", { Text = "Dragons" })
		eq(fourth:data().ClanId, "")
		eq(clanStore(world).Dragons.Members["4"], nil)
		world:check()
	end
)

test(
	"ตำแหน่ง: เลื่อนขั้น ไล่ออก มอบหัวหน้า; คนตำแหน่งต่ำกว่าทำไม่ได้",
	function()
		local world, leader, elder, member = players(3)
		create(leader, "Dragons")
		join(elder, "Dragons")
		join(member, "Dragons")
		world:step(20)
		local function role(userId: number)
			local found = clanStore(world).Dragons.Members[tostring(userId)]
			return found and found.Role
		end

		act(member, "Kick", { UserId = 2 })
		act(member, "Promote", { UserId = 3 })
		eq(role(2), "Member")
		eq(role(3), "Member")

		leader:press("Members", "Clan")
		leader:pressRow("P2", "Promote")
		world:step(3)
		eq(role(2), "Elder")
		act(elder, "Promote", { UserId = 3 })
		eq(role(3), "Member", "only the leader promotes")
		act(elder, "Kick", { UserId = 1 })
		eq(role(1), "Leader")
		act(elder, "Kick", { UserId = 3 })
		eq(role(3), nil)
		world:step(20)
		eq(member:data().ClanId, "")
		member:type("Search a clan", "Dragons") -- กลับไปหน้าหาคลัน

		act(leader, "MakeLeader", { UserId = 2 })
		eq(role(2), "Leader")
		eq(role(1), "Elder")
		world:check()
	end
)

test(
	"หัวหน้าออก: ผู้ช่วยขึ้นแทน; ออกหมดแล้วชื่อว่างให้คนใหม่ใช้",
	function()
		local world, leader, second, third = players(3)
		create(leader, "Dragons")
		join(second, "Dragons")
		world:step(2)
		join(third, "Dragons")
		act(leader, "Promote", { UserId = 3 })
		act(leader, "Leave")
		eq(leader:data().ClanId, "")
		eq(clanStore(world).Dragons.Members["3"].Role, "Leader")
		eq(clanStore(world).Dragons.Members["2"].Role, "Member")
		act(second, "Leave")
		act(third, "Leave")
		eq(next(clanStore(world).Dragons.Members), nil)
		eq(world.stores["ordered:COB_TopClans_v1"].Dragons, nil, "not ranked any more")

		act(second, "Create", { Text = "Dragons" })
		eq(second:data().ClanId, "Dragons")
		eq(#clanStore(world).Dragons.Log, 1, "a fresh start")
		world:check()
	end
)

test("อันดับคลัน และหาจากชื่อ", function()
	local world, me, other, third = players(3)
	create(me, "Dragons")
	create(other, "Wolves")
	local lists = third:record("S2C_CLAN_LIST")
	third:press("Clan", "Menu")
	world:step(3)
	eq(lists[1].Entries[1].Name, "Wolves", "best clan first")
	ok(third:sees("Wolves 1/30 Members 200 trophies"))
	ok(third:sees("Dragons 1/30 Members 100 trophies"))
	third:type("Search a clan", "nobody")
	world:step(1)
	ok(third:sees("There is no clan called Nobody"))
	world:check()
end)

test(
	"DataStore ล่ม: ได้เงินคืน ไม่หลุดจากคลัน และใช้ต่อได้เมื่อกลับมา",
	function()
		local world, me = players(1)
		world.ds = "down"
		act(me, "Create", { Text = "Dragons" })
		eq(me:data().ClanId, "")
		eq(me:data().Crystals, 1000)
		world.ds = nil
		act(me, "Create", { Text = "Dragons" })
		eq(me:data().ClanId, "Dragons")
		world.ds = "down"
		act(me, "Leave")
		world:step(60)
		eq(me:data().ClanId, "Dragons")
		world.ds = nil
		act(me, "Leave")
		eq(me:data().ClanId, "")
		world:check()
	end
)

test(
	"ออกจากเกมระหว่างกำลังเข้าคลัน: ไม่เหลือชื่อค้างในคลัน",
	function()
		local world, me, other = players(2)
		create(me, "Dragons")
		world.storeDelay = 2
		other.zap.C2S_CLAN_ACTION.Fire({ Action = "Join", Text = "Dragons" })
		world:step(1)
		other.server:leave(other)
		world:step(20)
		eq(clanStore(world).Dragons.Members["2"], nil)
		world:check()
	end
)

test(
	"กลับเข้าเกม: คลันยังอยู่; โดนไล่ตอนออฟไลน์ = รู้ตอนเข้าเกม",
	function()
		local world, me, other = players(2)
		create(me, "Dragons")
		join(other, "Dragons")
		other.server:leave(other)
		world:step(10)
		local back = me.server:join({ UserId = 2, Name = "P2" })
		world:step(2)
		back:press("Clan", "Menu")
		ok(back:sees("P2 joined"))
		back.server:leave(back)
		world:step(10)
		act(me, "Kick", { UserId = 2 })
		back = me.server:join({ UserId = 2, Name = "P2" })
		world:step(2)
		eq(back:data().ClanId, "")
		world:check()
	end
)

test(
	"กดรัวหรือส่งค่ามั่ว: server ไม่พัง และทำทีละคำสั่ง",
	function()
		local world, me = players(1)
		create(me, "Dragons")
		local before = clanStore(world).Dragons.Version
		for _ = 1, 30 do
			me.zap.C2S_CLAN_ACTION.Fire({ Action = "Say", Number = 1 })
		end
		world:step(1)
		eq(clanStore(world).Dragons.Version, before + 1)
		for _, fields in
			{ {}, { Number = 0 }, { Number = 200 }, { UserId = 1 }, { UserId = 0 / 0 }, { UserId = 1e300 } }
		do
			for _, action in { "Say", "Kick", "Promote", "Demote", "MakeLeader", "Join", "Create", "Search" } do
				act(me, action, fields)
			end
		end
		eq(clanStore(world).Dragons.Members["1"].Role, "Leader")
		world:check()
	end
)

-- ── ให้ทหาร ──────────────────────────────────────────────────────
local GOBLIN, BARBARIAN, ZOMBIE, WIZARD, KNIGHT = 1, 2, 3, 6, 11
local ROOM = World.ROOM

-- { ชนิด = จำนวน } แยกของตัวเองกับที่คลันให้
local function troops(me)
	local own, gifts = {}, {}
	for _, troop in me:data().Troops do
		local list = if troop.IsGift then gifts else own
		list[troop.UnitEnum] = (list[troop.UnitEnum] or 0) + 1
	end
	return own, gifts
end

local function clanOf(count: number, army)
	local world, first, second, third = players(count, { Troops = army })
	create(first, "Dragons")
	join(second, "Dragons")
	if third then
		join(third, "Dragons")
	end
	return world, first, second, third
end

test(
	"ขอทหาร: เพื่อนอีกเซิร์ฟเวอร์เห็นและให้ได้ ได้มาเกินค่ายตัวเอง",
	function()
		local world, me, friend = clanOf(2, World.army(ROOM))
		me:press("Ask for troops")
		world:step(3)
		ok(me:sees("P1 needs troops"))
		world:step(20)
		friend:pressRow("P1 needs troops 10 spaces left", "Give")
		ok(friend:sees("Troops for P1: 10 spaces left"))
		friend:pressRow(`Goblin {ROOM} ready`, "Give 10")
		world:step(3)
		eq((troops(friend))[GOBLIN], ROOM - 10)
		eq(friend:data().Experience, 10, "1 XP per space")
		ok(friend:sees("P2 gave troops to P1"), "back on the chat page")

		world:step(40)
		local own, gifts = troops(me)
		eq(own[GOBLIN], ROOM)
		eq(gifts[GOBLIN], 10)
		ok(me:sees(`Army {ROOM}/{ROOM}`), "menu button: gifts take no place in the camp")
		ok(me:sees("Your clan filled your army"))
		friend:press("Members", "Clan")
		ok(friend:sees("P2 Member, gave 10 spaces of troops 200 trophies"))
		world:check()
	end
)

test("Alliance Hall: รับทหารจากคลันได้มากขึ้น", function()
	local world, me, friend = clanOf(2, World.army(ROOM))
	me:give("PlayerBuildings.hall", { 2, 2, 44, 1, 0, 1 })
	world:step(1)
	ok(me:sees("Your clan can give you 13 spaces of troops"))
	me:press("Ask for troops")
	world:step(23)
	friend:pressRow("P1 needs troops 13 spaces left", "Give")
	friend:pressRow(`Goblin {ROOM} ready`, "Give 13")
	world:step(40)
	eq(select(2, troops(me))[GOBLIN], 13)
	ok(me:sees("Your clan filled your army"))
	world:check()
end)

test(
	"ทหารที่ได้มาถูกใช้ก่อนใน raid และไม่ขวางการฝึก",
	function()
		local world, me, friend = clanOf(2, World.army(3))
		world:rival(9, { PlayerBuildings = { a = { 20, 20, 10, 1, 0, 0 } } })
		act(me, "AskTroops")
		act(friend, "Give", { UserId = 1, Number = GOBLIN, Count = 2 })
		world:step(40)
		me:give("Aethers", 1000)
		for _ = 1, ROOM do
			me:forge("C2S_TROOP_ACTION", { UnitEnum = GOBLIN, Action = "Train" })
		end
		local own, gifts = troops(me)
		eq(own[GOBLIN], ROOM, "the camp still fills up")
		eq(gifts[GOBLIN], 2)

		me:press("Clan", "Menu")
		local found = me:search()
		ok(found.Troops[1].TroopCount >= 5, "both kinds can raid")
		me:deploy(GOBLIN, 17, 20)
		world:step(1)
		own, gifts = troops(me)
		eq(own[GOBLIN], ROOM)
		eq(gifts[GOBLIN], 1, "gifts go first")
		world:check()
	end
)

test(
	"ให้ไม่ได้: เกินที่ขอ ไม่ได้ขอ ให้ตัวเอง ของที่ได้มา ฮีโร่ ยังฝึกไม่เสร็จ",
	function()
		local world, me, friend = clanOf(2, World.army(20, 0, 0, 0, 0, 4))
		table.insert(friend:data().Troops, { UnitEnum = BARBARIAN, DoneAt = world:time() + 9999 })
		table.insert(friend:data().Troops, 1, { UnitEnum = ZOMBIE, DoneAt = 0, IsGift = true })
		local function give(from, to: number, unitEnum: number, count: number)
			act(from, "Give", { UserId = to, Number = unitEnum, Count = count })
		end
		give(friend, 1, GOBLIN, 1) -- ยังไม่มีใครขอ
		act(me, "AskTroops")
		give(friend, 1, GOBLIN, 11)
		give(friend, 1, GOBLIN, 0)
		give(friend, 1, WIZARD, 3) -- ตัวละ 4 ที่
		give(friend, 1, BARBARIAN, 1)
		give(friend, 1, ZOMBIE, 1)
		give(friend, 1, KNIGHT, 1)
		give(friend, 1, 200, 1)
		give(friend, 99, GOBLIN, 1)
		give(me, 1, GOBLIN, 1)
		world:step(40)
		local own, gifts = troops(me)
		eq(own[GOBLIN], 20)
		eq(next(gifts), nil)
		own, gifts = troops(friend)
		eq(own[GOBLIN], 20)
		eq(own[WIZARD], 4)
		eq(gifts[ZOMBIE], 1)
		eq(friend:data().Experience, 0)

		give(friend, 1, WIZARD, 2)
		world:step(40)
		eq(select(2, troops(me))[WIZARD], 2, "a troop the receiver has not unlocked")
		world:check()
	end
)

test(
	"สองคนให้ที่สุดท้ายพร้อมกัน: ได้คนเดียว อีกคนได้ทหารคืน",
	function()
		local world, me, second, third = clanOf(3, World.army(20))
		act(me, "AskTroops")
		for _, friend in { second, third } do
			friend.zap.C2S_CLAN_ACTION.Fire({ Action = "Give", UserId = 1, Number = GOBLIN, Count = 6 })
		end
		world:step(60)
		eq(select(2, troops(me))[GOBLIN], 6)
		eq((troops(second))[GOBLIN] + (troops(third))[GOBLIN], 34)
		world:check()
	end
)

test(
	"ขอซ้ำต้องรอ; ให้ตอน DataStore ล่มไม่เสียทหาร; คนขอออฟไลน์ก็ได้รับ",
	function()
		local world, me, friend = clanOf(2, World.army(20))
		act(me, "AskTroops")
		local asked = clanStore(world).Dragons.Requests["1"].At
		act(me, "AskTroops")
		eq(clanStore(world).Dragons.Requests["1"].At, asked)
		world.ds = "down"
		act(friend, "Give", { UserId = 1, Number = GOBLIN, Count = 5 })
		eq((troops(friend))[GOBLIN], 20)
		world.ds = nil

		me.server:leave(me)
		world:step(10)
		act(friend, "Give", { UserId = 1, Number = GOBLIN, Count = 5 })
		world:step(10)
		eq((troops(friend))[GOBLIN], 15)
		me = friend.server:join({ UserId = 1, Name = "P1" })
		world:step(10)
		eq(select(2, troops(me))[GOBLIN], 5)
		world:step(600)
		act(me, "AskTroops")
		eq(clanStore(world).Dragons.Requests["1"].Space, 5, "only what is still missing")
		world:check()
	end
)

test(
	"คลันที่บันทึกไว้ก่อนมีการขอทหาร ยังเปิดได้",
	function()
		local world = World.new()
		world:save(1, { ClanId = "Old" })
		world.stores.COB_Clans_v1 = {
			Old = {
				Id = "Old",
				Version = 5,
				Members = { ["1"] = { Name = "P1", Role = "Leader", Trophies = 0, JoinedAt = 1, Donated = 0 } },
				Log = {},
			},
		}
		local me = world:server():join({ UserId = 1, Name = "P1" })
		me:press("Clan", "Menu")
		me:press("Ask for troops")
		world:step(3)
		ok(clanStore(world).Old.Requests["1"])
		world:check()
	end
)

test(
	"เซิร์ฟเวอร์ล่มหลังตั้งคลันแต่ก่อนเซฟ: กดเข้าคลันเดิมแล้วยังเป็นหัวหน้า",
	function()
		local me, world, server = World.solo({ Crystals = 500 })
		me:forge("C2S_CLAN_ACTION", { Action = "Create", Text = "Bears" })
		world:step(1)
		local function member()
			return world.stores.COB_Clans_v1.Bears.Members["7"]
		end
		eq(member().Role, "Leader")
		server:crash()

		me = world:server():join({ UserId = 7, Name = "Me" })
		world:step(180)
		eq(me:data().ClanId, "", "the save never heard about the clan")
		me:forge("C2S_CLAN_ACTION", { Action = "Join", Text = "bears" })
		world:step(3)
		eq(me:data().ClanId, "Bears")
		eq(member().Role, "Leader")
		world:check()
	end
)

process.exit(testkit.run())
