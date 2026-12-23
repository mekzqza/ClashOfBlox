--!strict
--[[
	กติกาฝั่ง server ตอนวาง/ย้ายตึก: เงิน, ช่องว่าง, ช่างก่อสร้าง, เสร็จเมื่อครบเวลา
		lune run tests/BuildingService.test.luau
]]

local process = require("@lune/process")
local testkit = require("./testkit")
local Harness = require("./harness")

local TURRET, MINE, TREE = 2, 10, 4 -- Turret กับ Mine ขนาด 3x3; Turret จ่าย Crystals 150, Mine จ่าย Aethers 150
local PLAYER: any = { Name = "tester" }
local ZONE_CELLS = 44

local function setup(crystals: number, aethers: number): (any, any, { string })
	local notices: { string } = {}
	local h = Harness.new()
	h:mock("ReplicatedStorage.SystemsShared.EventBus", {
		Emit = function(_, _, payload)
			table.insert(notices, payload.Text)
		end,
	})
	local service = h:require("ServerScriptService.Services.GamePlay.Defrens.BuildingService").new()

	local data: any =
		{ Crystals = crystals, Aethers = aethers, BuildingCount = 0, BuilderHutSlot = 2, PlayerBuildings = {} }
	service._PlayerDataService = testkit.dataService(data)
	service._GridService = {
		IsInZone = function(_, _, x: number, z: number, sizeX: number, sizeZ: number)
			return x + sizeX <= ZONE_CELLS and z + sizeZ <= ZONE_CELLS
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

process.exit(testkit.run())
