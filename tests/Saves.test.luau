--!nonstrict
--[[
	เซฟเก่าเปิดได้ และเซฟไม่มีทางเสียหาย
		lune run tests/Saves.test.luau
]]
local process = require("@lune/process")
local testkit = require("./testkit")
local World = require("./world")
local test, eq, ok = testkit.test, testkit.eq, testkit.ok

-- เซฟหน้าตาแบบ PR #24: ก่อนมีทหาร ถ้วย คลัน และอื่นๆ
local function oldSave()
	return {
		_version = 1,
		PlayerBuildings = {
			n1 = { 18, 24, 7, 1, 0, 0 },
			n2 = { 23, 20, 1, 1, 0, 0 },
			n3 = { 29, 23, 5, 1, 0, 0 },
			n4 = { 26, 26, 10, 1, 0, 0 },
			n5 = { 10, 10, 9, 1, 0, 0 },
		},
		BuildingCount = 5,
		Crystals = 120,
		Aethers = 30,
		Gems = 7,
		Level = 1,
		Experience = 0,
		MapSkin = 1,
		BuilderHutSlot = 2,
	}
end

-- สิ่งที่อยู่ใน DataStore เป็นข้อความเดียว ไว้เทียบว่าเปลี่ยนไหม
local function text(value): string
	if type(value) ~= "table" then
		return tostring(value)
	end
	local parts = {}
	for key, inner in value do
		table.insert(parts, `{key}={text(inner)}`)
	end
	table.sort(parts)
	return `\{{table.concat(parts, ",")}\}`
end

local function join(data)
	local world = World.new()
	world:save(7, data)
	world:saved(7).Raids = data.Raids -- world:save เติมให้ แต่เซฟเก่าจริงๆ ไม่มี
	local before = text(world:saved(7))
	local server = world:server()
	return server:join({ UserId = 7, Name = "Me" }), world, server, before
end

test(
	"เซฟจากยุคแรกเปิดได้ ของเดิมอยู่ครบ และเล่นต่อได้",
	function()
		local me, world, server = join(oldSave())
		local save = me:data()
		eq(save._version, 3)
		eq(save.BuilderHutSlot, nil)
		eq(save.Crystals, 120)
		eq(save.Gems, 7)
		eq(save.PlayerBuildings.n5[1], 10)
		eq(save.Raids, 0)
		ok(me:buildingModel("n5"))
		me:give("Aethers", 500)
		me:press("Army")
		me:pressRow("Goblin 5 Aethers")
		world:step(1)
		eq(#me:data().Troops, 1)

		server:leave(me)
		world:step(20)
		eq(world:saved(7)._version, 3)
		world:check()
	end
)

test("Orbs became Moonstones: nobody loses what they saved up", function()
	local save = oldSave()
	save._version = 2
	save.Orbs = 14
	local data = join(save):data()
	eq(data.Moonstones, 14)
	eq(data.Orbs, nil)
	eq(join(oldSave()):data().Moonstones, 0)
end)

test(
	"คนที่มีถ้วยแล้วไม่ต้องเรียนวิธีตีซ้ำ แต่จำนวนที่นับไว้แล้วไม่หาย",
	function()
		local save = oldSave()
		save.Trophies = 30
		eq(join(save):data().Raids, 1)
		save.Raids = 5
		eq(join(save):data().Raids, 5)
	end
)

test(
	"เซฟจากเกมรุ่นใหม่กว่า: เปลี่ยนเซิร์ฟเวอร์ให้ ไม่แตะเซฟ และไม่มีใครมาตีได้",
	function()
		local save = oldSave()
		save._version = 99
		save.PlayerBuildings = "a shape this server does not know"
		local me, world, server, before = join(save)
		ok(me.kicked and me.kicked:find("out of date"))
		ok(world:warned("newer version"))
		world:step(20)
		eq(text(world:saved(7)), before)

		local seen: any = "not asked"
		server:run(function()
			seen = server:service("PlayerDataService"):ViewData(7)
		end)
		world:step(2)
		eq(seen, nil)
		world:check()
	end
)

test(
	"อัปเกรดเซฟพังกลางทาง: เซฟเดิมไม่เปลี่ยนแม้แต่ช่องเดียว",
	function()
		local save = oldSave()
		save.Trophies = "broken" -- ลบ BuilderHutSlot ไปแล้วค่อยพัง
		local me, world, _, before = join(save)
		ok(me.kicked and me.kicked:find("Failed to load"))
		ok(world:warned("Could not open the save"))
		world:step(20)
		eq(text(world:saved(7)), before)
		world:check()
	end
)

test(
	"เซิร์ฟเวอร์เดิมล่มโดยไม่ได้ปล่อยเซฟ: รอนานหน่อยแต่ได้เล่นแน่นอน",
	function()
		local me, world, server = join(oldSave())
		world:step(40) -- เซฟอัตโนมัติไปแล้วหนึ่งครั้ง
		server:crash()
		me = world:server():join({ UserId = 7, Name = "Me" })
		world:step(4)
		ok(me:sees("Still loading your save"))
		eq(me:controller("PlayerDataController"):GetAll(), nil)
		world:step(180)
		eq(me:controller("PlayerDataController"):Get("Gems"), 7)
		ok(me:buildingModel("n5"))
		world:check()
	end
)

test(
	"ออกไปก่อนเซฟโหลดเสร็จ แล้วกลับเข้าเซิร์ฟเวอร์เดิม",
	function()
		local world = World.new({ storeDelay = 3 })
		world:save(7, oldSave())
		local server = world:server()
		for _ = 1, 3 do
			server:leave(server:join({ UserId = 7, Name = "Me" }, { settle = 1 }))
		end
		local me = server:join({ UserId = 7, Name = "Me" }, { settle = 60 })
		ok(me:buildingModel("n5"))
		eq(me.kicked, nil)
		world:check()
	end
)

process.exit(testkit.run())
