--!nonstrict
-- คลันผ่านเกมจริง: สมาชิกอยู่คนละเซิร์ฟเวอร์ แก้คลันเดียวกันพร้อมกัน และ DataStore ล่มกลางทาง

local process = require("@lune/process")
local testkit = require("./testkit")
local World = require("./world")
local test, eq, ok = testkit.test, testkit.eq, testkit.ok

-- ผู้เล่นหลายคน คนละเซิร์ฟเวอร์ (เซิร์ฟเวอร์เดียวกันถ้า together)
local function players(count: number, options)
	options = options or {}
	local world = World.new()
	local list, server = {}, nil
	for index = 1, count do
		world:save(index, { Crystals = 1000, Trophies = index * 100 })
		if not server or not options.together then
			server = world:server()
		end
		table.insert(list, server:join({ UserId = index, Name = `P{index}` }))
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
		ok(me:sees("Red Dragons\n100 trophies"), "clan title")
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
		ok(friend:sees("Dragons\n300 trophies"), "friend sees the clan")
		world:step(20)
		ok(me:sees("P2 joined"), "leader hears about it")

		friend:press("Good job!")
		world:step(22)
		ok(me:sees("P2: Good job!"), "chat arrives")
		me:press("Members", "Clan")
		ok(me:sees("1. P2\nMember, 200 trophies"))
		ok(me:sees("2. P1\nLeader, 100 trophies"))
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
	ok(third:sees("Wolves: 1/30 members, 200 trophies"))
	ok(third:sees("Dragons: 1/30 members, 100 trophies"))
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
		ok(back:sees("Dragons\n300 trophies"))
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

process.exit(testkit.run())
