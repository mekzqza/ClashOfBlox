--!strict
--[[
	กติกาฝั่ง server ของตึก: เงิน, ช่องว่าง, ช่าง, Nexus, อัปเกรด, เสร็จเมื่อครบเวลา
		lune run tests/BuildingService.test.luau
]]

local process = require("@lune/process")
local testkit = require("./testkit")
local Harness = require("./harness")

local TURRET, MINE, TREE, MOON_ROCK = 2, 10, 4, 48 -- Turret กับ Mine ขนาด 3x3; Turret จ่าย Crystals 150, Mine จ่าย Aethers 150
local PLAYER: any = { Name = "tester" }
local ZONE_CELLS = 44

-- ฐานมี Nexus กับกระท่อมช่างหนึ่งหลัง (ช่าง 2 คน) อยู่มุมไกล
local function setup(crystals: number, aethers: number, nexusLevel: number?): (any, any, { string })
	local notices: { string } = {}
	local h = Harness.new()
	h:mock("ReplicatedStorage.SystemsShared.EventBus", {
		Emit = function(_, _, payload)
			table.insert(notices, payload.Text)
		end,
	})
	local service = h:require("ServerScriptService.Services.GamePlay.Defrens.BuildingService").new()

	local data: any = {
		Crystals = crystals,
		Aethers = aethers,
		Gems = 0,
		Moonstones = 0,
		BuildingCount = 0,
		PlayerBuildings = { nexus = { 40, 40, 1, nexusLevel or 5, 0, 1 }, hut = { 38, 38, 5, 1, 0, 1 } },
	}
	service._PlayerDataService = testkit.dataService(data)
	service._GridService = {
		IsInZone = function(_, _, x: number, z: number, sizeX: number, sizeZ: number)
			return x + sizeX <= ZONE_CELLS and z + sizeZ <= ZONE_CELLS
		end,
	}
	service._ExperienceService = {
		Add = function(_, _, amount: number)
			data.xp = (data.xp or 0) + amount
		end,
	}
	service._ResourceService = {
		Collect = function(_, _, collectorType: string)
			data.collected = collectorType
		end,
	}
	return service, data, notices
end

testkit.test(
	"หักเงินถูกชนิด และไม่พอ = ไม่ได้สร้าง ไม่โดนหัก",
	function()
		local service, data = setup(200, 150)
		service:Place(PLAYER, 0, 0, TURRET)
		service:Place(PLAYER, 10, 0, TURRET)
		testkit.eq(data.Crystals, 50)
		testkit.eq(data.BuildingCount, 1)
		service:Place(PLAYER, 10, 0, MINE)
		testkit.eq(data.Aethers, 0)
		testkit.eq(data.BuildingCount, 2)
		service:Place(PLAYER, 20, 0, TREE)
		testkit.eq(data.BuildingCount, 2, "ของในฉากซื้อไม่ได้")
	end
)

testkit.test(
	"ทับกันหรือออกนอกเขตไม่ได้ แต่ชิดกันได้",
	function()
		local service, data, notices = setup(1000, 0)
		service:Place(PLAYER, 10, 10, TURRET)
		service:Place(PLAYER, 12, 12, TURRET)
		service:Place(PLAYER, 42, 0, TURRET)
		testkit.eq(data.BuildingCount, 1)
		testkit.eq(#notices, 2, "ผู้เล่นต้องรู้ว่าทำไมไม่ได้")
		testkit.eq(data.Crystals, 850)
		service:Place(PLAYER, 13, 10, TURRET)
		testkit.eq(data.BuildingCount, 2)
	end
)

testkit.test("ช่างมี 2 คน และว่างเมื่อครบเวลา", function()
	local service, data = setup(1000, 0)
	for i = 0, 2 do
		service:Place(PLAYER, i * 5, 0, TURRET)
	end
	testkit.eq(data.BuildingCount, 2)
	local endTime = os.time() - 5
	data.PlayerBuildings.n1[5] = endTime
	service:Place(PLAYER, 10, 0, TURRET)
	testkit.eq(data.BuildingCount, 3)
	testkit.eq(data.PlayerBuildings.n1[4], 1, "หลังที่ครบเวลาเสร็จแล้ว")
	testkit.eq(data.PlayerBuildings.n1[5], 0)
	testkit.eq(
		data.PlayerBuildings.n1[6],
		endTime,
		"ผลิตตั้งแต่วินาทีที่เสร็จ"
	)
	testkit.eq(data.PlayerBuildings.n2[4], 0, "อีกหลังยังไม่เสร็จ")
end)

testkit.test(
	"ย้ายตึกแก้เฉพาะตำแหน่ง และช่องเดิมว่าง",
	function()
		local service, data, notices = setup(1000, 0)
		service:Place(PLAYER, 0, 0, TURRET)
		data.PlayerBuildings.n1[6] = 777
		service:Move(PLAYER, "n1", 1, 0)
		testkit.eq(data.PlayerBuildings.n1[1], 1)
		testkit.eq(data.PlayerBuildings.n1[6], 777)
		service:Move(PLAYER, "n1", 10, 0)
		service:Place(PLAYER, 0, 0, TURRET)
		testkit.eq(#notices, 0)
		service:Move(PLAYER, "n1", 2, 2)
		testkit.eq(data.PlayerBuildings.n1[1], 10, "ย้ายทับตึกอื่น")
		testkit.eq(#notices, 1)
		testkit.eq(data.BuildingCount, 2)
	end
)

testkit.test("Nexus จำกัดจำนวนและ level ของตึก", function()
	local service, data, notices = setup(10000, 0, 1)
	service:Place(PLAYER, 0, 0, TURRET)
	service:Place(PLAYER, 5, 0, TURRET)
	testkit.eq(data.BuildingCount, 1, "Nexus 1 มีป้อมได้หลังเดียว")
	testkit.eq(notices[1], "You need a level 2 Nexus first")
	service:Place(PLAYER, 10, 0, 1)
	testkit.eq(notices[2], "That's the limit", "Nexus มีได้หลังเดียว")

	data.PlayerBuildings.n1 = { 0, 0, TURRET, 2, 0, 1 }
	service:Upgrade(PLAYER, "n1")
	testkit.eq(data.PlayerBuildings.n1[5], 0, "ป้อม level 3 ต้องมี Nexus 2")
	data.PlayerBuildings.nexus[4] = 2
	service:Upgrade(PLAYER, "n1")
	testkit.ok(data.PlayerBuildings.n1[5] > os.time())
	data.PlayerBuildings.n1 = { 0, 0, TURRET, 5, 0, 1 }
	service:Upgrade(PLAYER, "n1")
	testkit.eq(data.PlayerBuildings.n1[5], 0, "ไม่มี level 6")
end)

testkit.test(
	"อัปเกรด: จ่ายราคา level ถัดไปครั้งเดียว ได้ level เมื่อครบเวลา",
	function()
		local service, data = setup(0, 1000)
		data.PlayerBuildings.mine = { 0, 0, MINE, 1, 0, 1 }
		service:Upgrade(PLAYER, "mine")
		service:Upgrade(PLAYER, "mine")
		service:Upgrade(PLAYER, "ไม่มีจริง")
		testkit.eq(data.Aethers, 1000 - 380)
		testkit.eq(
			data.collected,
			"CrystalCollector",
			"ของในเหมืองต้องไม่หาย"
		)
		testkit.eq(data.PlayerBuildings.mine[4], 1)

		local endTime = data.PlayerBuildings.mine[5]
		testkit.ok(math.abs(endTime - os.time() - 40) <= 1)
		data.PlayerBuildings.mine[5] = os.time() - 1
		service:FinishDue(PLAYER)
		testkit.eq(data.PlayerBuildings.mine[4], 2)
		testkit.eq(data.xp, 6, "รากที่สองของ 40 วินาที")
	end
)

testkit.test("a Moon Rock grows every 4 hours, never a second one, and digging is free", function()
	local service, data, notices = setup(0, 0)
	local function rocks(): { string }
		local ids = {}
		for id, record in data.PlayerBuildings do
			if record[3] == MOON_ROCK then
				table.insert(ids, id)
			end
		end
		return ids
	end
	local window = os.time() // 14400 * 14400
	local function grow(lastTime: number)
		data.ObstacleAt = lastTime
		service:GrowObstacles(PLAYER)
	end
	grow(window - 1)
	testkit.eq(#rocks(), if os.time() - window >= 1799 then 1 else 0, "30 minutes have to pass as well")
	grow(window - 14400)
	grow(window - 14400)
	testkit.eq(#rocks(), 1)

	service:Clear(PLAYER, rocks()[1])
	testkit.eq(#rocks(), 0)
	testkit.eq(data.Moonstones, 3)
	testkit.eq(data.Gems, 0)
	testkit.eq(notices[#notices], "You found 3 Moonstones!")
	grow(window)
	testkit.eq(#rocks(), 0, "the next one comes with the next 4 hours")
	grow(window - 14400)
	testkit.eq(#rocks(), 1)
end)

testkit.test(
	"ต้นไม้งอกตามเวลาที่ผ่านไป แต่ไม่เกินเพดาน",
	function()
		local service, data = setup(9000, 9000)
		local function obstacles(): number
			local total = 0
			for id, record in data.PlayerBuildings do
				if id:sub(1, 1) == "n" and id ~= "nexus" and record[3] ~= MOON_ROCK then
					total += 1
					testkit.ok(record[4] == 1 and record[5] == 0)
				end
			end
			return total
		end
		data.ObstacleAt = os.time() - 100
		service:GrowObstacles(PLAYER)
		testkit.eq(obstacles(), 0, "ยังไม่ถึงเวลา")
		data.ObstacleAt = 0
		for _ = 1, 40 do
			service:GrowObstacles(PLAYER)
			data.ObstacleAt = 0
		end
		testkit.eq(obstacles(), 9, "with the Moon Rock 10")

		for id, record in table.clone(data.PlayerBuildings) do
			if id:sub(1, 1) == "n" and id ~= "nexus" and record[3] ~= MOON_ROCK then
				service:Move(PLAYER, id, 0, 0)
				testkit.eq(data.PlayerBuildings[id][1], record[1], "ย้ายไม่ได้")
				service:Upgrade(PLAYER, id)
				service:Clear(PLAYER, id)
				testkit.eq(data.PlayerBuildings[id], nil)
			end
		end
		testkit.ok(data.Gems > 0 and data.Gems <= 27)
		testkit.eq(data.xp, 45)
		testkit.ok(data.Crystals + data.Aethers < 18000, "เก็บกวาดต้องจ่าย")
		service:Clear(PLAYER, "nexus")
		testkit.ok(data.PlayerBuildings.nexus, "ตึกจริงเก็บกวาดไม่ได้")
	end
)

testkit.test(
	"เซฟเก่าที่ตึกมีแค่สี่ช่องใช้ต่อได้",
	function()
		local service, data = setup(150, 0)
		data.PlayerBuildings.old = { 0, 0, MINE, 1 }
		service:FinishDue(PLAYER)
		testkit.eq(#data.PlayerBuildings.old, 6)
		service:Place(PLAYER, 10, 10, TURRET)
		testkit.eq(data.BuildingCount, 1, "ช่างต้องยังว่าง")
	end
)

testkit.test(
	"จ่าย Gems ให้เสร็จทันที: นาทีละ 1 ไม่พอก็ไม่ได้",
	function()
		local service, data = setup(0, 0)
		data.PlayerBuildings.nexus = { 40, 40, 1, 1, os.time() + 119, 1 }
		data.Gems = 1
		service:FinishNow(PLAYER, "nexus")
		testkit.eq(data.PlayerBuildings.nexus[4], 1)
		data.Gems = 5
		service:FinishNow(PLAYER, "nexus")
		testkit.eq(data.PlayerBuildings.nexus[4], 2)
		testkit.eq(data.Gems, 3)
		service:FinishNow(PLAYER, "nexus")
		testkit.eq(data.Gems, 3, "ไม่มีงานให้เร่งแล้ว")
	end
)

process.exit(testkit.run())
