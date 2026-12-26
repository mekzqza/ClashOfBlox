--!strict
--[[
	server บันทึกการรบ: รับเฉพาะการวางทหารที่เป็นไปได้จริง
		lune run tests/BattleService.test.luau
]]

local process = require("@lune/process")
local testkit = require("./testkit")
local Harness = require("./harness")

local GOBLIN, BARBARIAN, MINE = 1, 2, 10
local FULL_TIME = 1200 -- tick ของแมตช์เต็มเวลา
local PLAYER: any = { Name = "tester", UserId = 1 }
local TARGET: any =
	{ UserId = 2, Trophies = 0, StarBonus = 100, Win = 30, Lose = 15, Loot = { m = { Crystals = 7, Aethers = 0 } } }

local function setup(): any
	local h = Harness.new()
	h:mock("ReplicatedStorage.SystemsShared.EventBus", {
		On = function()
			return { Disconnect = function() end }
		end,
	})
	local service = h:require("ServerScriptService.Services.GamePlay.Match.BattleService").new()
	service.paid = { Crystals = 0, Aethers = 0 }
	service.used, service.owned = 0, math.huge
	service._TroopService = {
		Use = function()
			service.used += 1
			return service.used <= service.owned
		end,
		Sync = function() end,
	}
	service._ExperienceService = { Add = function() end }
	service.save = { Trophies = 100, Raids = 0 }
	service._PlayerDataService = testkit.dataService(service.save)
	service.letters = {}
	service._PlayerDataService.SendMail = function(_, _, letter)
		table.insert(service.letters, letter)
		return true
	end
	service._TrophyService = { Submit = function() end }
	service.rewards = {}
	service._KitService = {
		Reward = function(_, _, reward)
			table.insert(service.rewards, reward)
		end,
	}
	service._ResourceService = {
		Add = function(_, _, resource: string, amount: number): number
			service.paid[resource] += amount
			return amount
		end,
	}
	return service
end

local function startRaid(service: any, target: any?): any
	service:RegisterMatch(PLAYER, { m = { 10, 10, MINE, 1, 0, 0 } }, {
		{ UnitEnum = GOBLIN, TroopCount = 2, TroopLevel = 1 },
		{ UnitEnum = BARBARIAN, TroopCount = 1, TroopLevel = 1 },
	}, target or TARGET)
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
		service:EndRaid(PLAYER, FULL_TIME)
		testkit.ok(match.EndTick < FULL_TIME, `อ้างได้ถึง tick {match.EndTick}`)
		service:DeployTroop(PLAYER, GOBLIN, 5, 5, 1)
		testkit.eq(#match.Deployments, 1)
	end
)

testkit.test(
	"จบแล้ว server คิดผลเองจากทหารที่วางจริง",
	function()
		local service = setup()
		local match = startRaid(service)
		service:DeployTroop(PLAYER, GOBLIN, 7, 11, 0) -- ใกล้ mine ที่สุดเท่าที่วางได้
		match.StartTime -= FULL_TIME / 10
		service:EndRaid(PLAYER, FULL_TIME)
		testkit.eq(match.Result.Reason, "AllDestroyed")
		testkit.eq(match.Result.Stars, 3)
		testkit.eq(
			service.paid.Crystals,
			307,
			"โบนัสดาว + ของในเหมืองที่พัง"
		)
		testkit.eq(service.paid.Aethers, 300)
		testkit.eq(service.letters[1].Trophies, -30)
		testkit.eq(service.letters[1].Loot.m.Crystals, 7)
		service:EndRaid(PLAYER, FULL_TIME)
		testkit.eq(service.paid.Crystals, 307, "จ่ายครั้งเดียวต่อ raid")
		testkit.eq(service.save.Trophies, 130)

		match = startRaid(service)
		match.NotBefore = 0
		service:DeployTroop(PLAYER, GOBLIN, 11, 11, 0) -- บนตัวตึก: ข้าม
		match.StartTime -= FULL_TIME / 10
		service:EndRaid(PLAYER, FULL_TIME)
		testkit.eq(match.Result.Stars, 0)
		testkit.eq(match.Result.DestroyedPercent, 0)
		testkit.eq(service.paid.Crystals, 307, "0 ดาว = ไม่ได้อะไร")
		testkit.eq(service.save.Trophies, 115)
	end
)

testkit.test(
	"ฐานของคอมพิวเตอร์: ได้ของ เสียทหาร แต่ถ้วยกับโล่อยู่เหมือนเดิม",
	function()
		local service = setup()
		service.save.ShieldUntil = 5
		local target = table.clone(TARGET)
		target.UserId, target.Win, target.Lose = 0, 0, 0
		local match = startRaid(service, target)
		service:DeployTroop(PLAYER, GOBLIN, 7, 11, 0)
		match.StartTime -= FULL_TIME / 10
		service:EndRaid(PLAYER, FULL_TIME)
		testkit.eq(match.Result.Stars, 3)
		testkit.eq(service.paid.Crystals, 307)
		testkit.eq(service.used, 1)
		testkit.eq(service.save.Trophies, 100)
		testkit.eq(service.save.ShieldUntil, 5)
		testkit.eq(#service.letters, 0, "ไม่มีเจ้าของฐาน")
	end
)

testkit.test("วางได้เฉพาะทหารที่ยังมีอยู่จริง", function()
	local service = setup()
	service.owned = 1
	local match = startRaid(service)
	service:DeployTroop(PLAYER, GOBLIN, 5, 5, 0)
	service:DeployTroop(PLAYER, GOBLIN, 5, 5, 0)
	testkit.eq(#match.Deployments, 1)
	service:DeployTroop(PLAYER, 99, 5, 5, 0) -- ถูกปฏิเสธก่อน ต้องไม่ไปหักทหาร
	testkit.eq(service.used, 2)
end)

testkit.test("แค่ดูฐานแล้วออก = ไม่มีการรบค้าง", function()
	local service = setup()
	startRaid(service)
	service:EndRaid(PLAYER, 0)
	testkit.isNil(service._PlayerInmatch[PLAYER])
end)

testkit.test("ยิง raid รัวๆ ไม่ได้รางวัลเพิ่ม", function()
	local service = setup()
	local ticks = 0
	for _ = 1, 20 do
		local match = startRaid(service)
		service:DeployTroop(PLAYER, GOBLIN, 7, 11, 0)
		service:EndRaid(PLAYER, FULL_TIME)
		ticks += match.EndTick or 0
		service:RegisterMatch(PLAYER, {}, {}, TARGET)
		service:EndRaid(PLAYER, 0) -- แวะดูฐานคั่น ต้องไม่ล้างคิวเวลา
	end
	testkit.ok(
		ticks <= 31,
		`20 raid ในพริบตาเดียวได้เวลาเล่นรวม {ticks} tick`
	)
end)

process.exit(testkit.run())
