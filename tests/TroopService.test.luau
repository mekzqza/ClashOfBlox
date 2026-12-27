--!strict
--[[
	ฝึกทหาร: จ่ายก่อนได้ทีหลัง ต่อคิวกัน และใช้ได้เฉพาะตัวที่ฝึกเสร็จแล้ว
		lune run tests/TroopService.test.luau
]]

local process = require("@lune/process")
local testkit = require("./testkit")
local Harness = require("./harness")

local GOBLIN, BARBARIAN = 1, 2 -- 5 Aethers 2 วิ, 10 Aethers 4 วิ
local PLAYER: any = { Name = "tester" }

local function setup(aethers: number): (any, any)
	local h = Harness.new()
	h:mock("ReplicatedStorage.SystemsShared.EventBus", { Emit = function() end })
	local service = h:require("ServerScriptService.Services.GamePlay.Match.TroopService").new()
	local data: any =
		{ Aethers = aethers, Troops = {}, TroopLevels = {}, PlayerBuildings = { camp = { 0, 0, 7, 1, 0, 0 } } }
	service._PlayerDataService = testkit.dataService(data)
	return service, data
end

testkit.test("จ่ายตามราคา และฝึกต่อคิวทีละตัว", function()
	local service, data = setup(20)
	local start = os.time()
	service:Train(PLAYER, { GOBLIN })
	service:Train(PLAYER, { BARBARIAN })
	service:Train(PLAYER, { BARBARIAN }) -- เหลือ 5 ไม่พอ
	service:Train(PLAYER, { 99 })
	testkit.eq(data.Aethers, 5)
	testkit.eq(#data.Troops, 2)
	testkit.ok(data.Troops[1].DoneAt - start <= 3)
	testkit.eq(data.Troops[2].DoneAt - data.Troops[1].DoneAt, 4)
end)

testkit.test("กองทัพเต็มแล้วไม่โดนหักเงิน", function()
	local service, data = setup(1000)
	for _ = 1, 50 do
		service:Train(PLAYER, { GOBLIN })
	end
	testkit.eq(#data.Troops, 35)
	testkit.eq(data.Aethers, 1000 - 35 * 5)
end)

testkit.test(
	"ใช้ได้เฉพาะตัวที่ฝึกเสร็จ ตัวละครั้ง",
	function()
		local service, data = setup(100)
		service:Train(PLAYER, { GOBLIN })
		service:Train(PLAYER, { GOBLIN })
		testkit.eq(#service:GetArmy(PLAYER), 0)
		testkit.eq(service:Use(PLAYER, GOBLIN), false)

		data.Troops[1].DoneAt = os.time()
		testkit.eq(service:GetArmy(PLAYER)[1].TroopCount, 1)
		testkit.eq(service:Use(PLAYER, BARBARIAN), false)
		testkit.eq(service:Use(PLAYER, GOBLIN), true)
		testkit.eq(service:Use(PLAYER, GOBLIN), false)
		testkit.eq(#data.Troops, 1, "ตัวที่ยังฝึกอยู่ไม่หาย")
	end
)

process.exit(testkit.run())
