--!strict
--[[
	server บันทึกการรบ: รับเฉพาะการวางทหารที่เป็นไปได้จริง
		lune run tests/BattleService.test.luau
]]

local process = require("@lune/process")
local testkit = require("./testkit")
local Harness = require("./harness")

local GOBLIN, BARBARIAN, MINE = 1, 2, 10
local PLAYER: any = { Name = "tester" }

local function setup(): any
	local h = Harness.new()
	h:mock("ReplicatedStorage.SystemsShared.EventBus", {})
	return h:require("ServerScriptService.Services.GamePlay.Match.BattleService").new()
end

local function startRaid(service: any): any
	local mine = { BuildingId = "m", Gridx = 10, Gridz = 10, BuildingEnum = MINE, BuildingLevel = 1 }
	service:RegisterMatch(PLAYER, { mine }, {
		{ UnitEnum = GOBLIN, TroopCount = 2, TroopLevel = 1 },
		{ UnitEnum = BARBARIAN, TroopCount = 1, TroopLevel = 1 },
	})
	return service._PlayerInmatch[PLAYER]
end

testkit.test("วางได้ไม่เกินจำนวนทหารที่มี", function()
	local service = setup()
	service:DeployTroop(PLAYER, GOBLIN, 5, 5, 0) -- ยังไม่มี raid
	testkit.isNil(service._PlayerInmatch[PLAYER])

	local match = startRaid(service)
	testkit.eq(match.State.TroopsLeft, 3)
	for _ = 1, 5 do
		service:DeployTroop(PLAYER, GOBLIN, 5, 5, 0)
	end
	service:DeployTroop(PLAYER, 99, 5, 5, 0)
	testkit.eq(#match.Deployments, 2)
end)

testkit.test(
	"tick ต้องไม่ย้อน และไม่ล้ำหน้าเวลาจริง",
	function()
		local service = setup()
		local match = startRaid(service)
		service:DeployTroop(PLAYER, GOBLIN, 5, 5, 0)
		service:DeployTroop(PLAYER, GOBLIN, 5, 5, 150)
		testkit.eq(
			#match.Deployments,
			1,
			"tick 150 = วินาทีที่ 15 แต่เพิ่งเริ่ม"
		)

		match.StartTime -= 15
		service:DeployTroop(PLAYER, GOBLIN, 5, 5, 150)
		service:DeployTroop(PLAYER, BARBARIAN, 5, 5, 149)
		testkit.eq(#match.Deployments, 2)
	end
)

testkit.test(
	"จบแล้ววางเพิ่มไม่ได้ และอ้างว่าเล่นครบเวลาไม่ได้",
	function()
		local service = setup()
		local match = startRaid(service)
		service:DeployTroop(PLAYER, GOBLIN, 5, 5, 0)
		service:EndRaid(PLAYER, 200)
		testkit.ok(match.EndTick < 200, `อ้างได้ถึง tick {match.EndTick}`)
		service:DeployTroop(PLAYER, GOBLIN, 5, 5, 1)
		testkit.eq(#match.Deployments, 1)
	end
)

testkit.test(
	"จบแล้ว server คิดผลเองจากทหารที่วางจริง",
	function()
		local service = setup()
		local match = startRaid(service)
		service:DeployTroop(PLAYER, GOBLIN, 9, 11, 0) -- ติดกับ mine ตีได้เลย
		match.StartTime -= 20
		service:EndRaid(PLAYER, 200)
		testkit.eq(match.Result.Reason, "AllDestroyed")
		testkit.eq(match.Result.Stars, 3)

		match = startRaid(service)
		service:DeployTroop(PLAYER, GOBLIN, 11, 11, 0) -- บนตัวตึก: ข้าม
		match.StartTime -= 20
		service:EndRaid(PLAYER, 200)
		testkit.eq(match.Result.Stars, 0)
		testkit.eq(match.Result.DestroyedPercent, 0)
	end
)

testkit.test("แค่ดูฐานแล้วออก = ไม่มีการรบค้าง", function()
	local service = setup()
	startRaid(service)
	service:EndRaid(PLAYER, 0)
	testkit.isNil(service._PlayerInmatch[PLAYER])
end)

process.exit(testkit.run())
