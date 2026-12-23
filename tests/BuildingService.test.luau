--!strict
--[[
	กติกาฝั่ง server ตอนวาง/ย้ายตึก: เงิน, ช่องว่าง, ช่างก่อสร้าง
		lune run tests/BuildingService.test.luau
]]

local process = require("@lune/process")
local testkit = require("./testkit")
local Harness = require("./harness")

local TURRET, MINE = 2, 10 -- 3x3 ทั้งคู่; Turret จ่าย Crystals 150, Mine จ่าย Aethers 150
local PLAYER = { Name = "tester" }
local ZONE_CELLS = 44

local function setup(crystals: number, aethers: number): (any, any)
	local h = Harness.new()
	h:mock("ReplicatedStorage.SystemsShared.EventBus", {})
	local service = h:require("ServerScriptService.Services.GamePlay.Defrens.BuildingService").new()

	local data: any =
		{ Crystals = crystals, Aethers = aethers, BuildingCount = 0, BuilderHutSlot = 2, PlayerBuildings = {} }
	service._PlayerDataService = {
		GetAll = function()
			return data
		end,
		Get = function(_, _, key: string)
			local id = key:match("^PlayerBuildings%.(.+)")
			return if id then data.PlayerBuildings[id] else data[key]
		end,
		Set = function(_, _, key: string, value: any)
			data.PlayerBuildings[key:match("^PlayerBuildings%.(.+)") :: string] = value
			return true
		end,
		Increment = function(_, _, key: string, amount: number)
			data[key] += amount
			return true
		end,
	}
	service._GridService = {
		IsInZone = function(_, _, x: number, z: number, sizeX: number, sizeZ: number)
			return x + sizeX <= ZONE_CELLS and z + sizeZ <= ZONE_CELLS
		end,
	}
	return service, data
end

testkit.test(
	"หักเงินถูกชนิด และไม่พอ = ไม่ได้สร้าง ไม่โดนหัก",
	function()
		local service, data = setup(200, 150)
		service:_PlaceBuilding(PLAYER, 0, 0, TURRET)
		service:_PlaceBuilding(PLAYER, 10, 0, TURRET)
		testkit.eq(data.Crystals, 50)
		testkit.eq(data.BuildingCount, 1)
		service:_PlaceBuilding(PLAYER, 10, 0, MINE)
		testkit.eq(data.Aethers, 0)
		testkit.eq(data.BuildingCount, 2)
	end
)

testkit.test(
	"ทับกันหรือออกนอกเขตไม่ได้ แต่ชิดกันได้",
	function()
		local service, data = setup(1000, 0)
		service:_PlaceBuilding(PLAYER, 10, 10, TURRET)
		service:_PlaceBuilding(PLAYER, 12, 12, TURRET)
		service:_PlaceBuilding(PLAYER, 42, 0, TURRET)
		testkit.eq(data.BuildingCount, 1)
		testkit.eq(data.Crystals, 850)
		service:_PlaceBuilding(PLAYER, 13, 10, TURRET)
		testkit.eq(data.BuildingCount, 2)
	end
)

testkit.test("ช่างมี 2 คน และว่างเมื่อครบเวลา", function()
	local service, data = setup(1000, 0)
	for i = 0, 2 do
		service:_PlaceBuilding(PLAYER, i * 5, 0, TURRET)
	end
	testkit.eq(data.BuildingCount, 2)
	service._BuildingCache[PLAYER].n1.EndTime = os.time()
	testkit.eq(service:_busyBuilders(PLAYER), 1)
	service:_PlaceBuilding(PLAYER, 10, 0, TURRET)
	testkit.eq(data.BuildingCount, 3)
end)

testkit.test(
	"ย้ายตึกแก้เฉพาะตำแหน่ง และช่องเดิมว่าง",
	function()
		local service, data = setup(1000, 0)
		service:_PlaceBuilding(PLAYER, 0, 0, TURRET)
		data.PlayerBuildings.n1[6] = 777 -- ResourceService เพิ่งเซฟเวลาเก็บ
		service:_buildingChanges(PLAYER, "n1", 1, 0)
		testkit.eq(data.PlayerBuildings.n1[1], 1)
		testkit.eq(data.PlayerBuildings.n1[6], 777)
		service:_buildingChanges(PLAYER, "n1", 10, 0)
		service:_PlaceBuilding(PLAYER, 0, 0, TURRET)
		service:_buildingChanges(PLAYER, "n1", 2, 2)
		testkit.eq(data.PlayerBuildings.n1[1], 10, "ย้ายทับตึกอื่น")
		testkit.eq(data.BuildingCount, 2)
	end
)

process.exit(testkit.run())
