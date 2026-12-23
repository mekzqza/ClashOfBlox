--!strict
--[[
	หาคู่ต่อสู้: ต้องไม่เจอตัวเอง และเซฟเสียหรือ DataStore ล่มต้องไม่ทำให้หาไม่ได้
	รวมกติกาถ้วยและ league ใน RaidConfig
		lune run tests/RaidService.test.luau
]]

local process = require("@lune/process")
local testkit = require("./testkit")
local Harness = require("./harness")

local ME: any = { Name = "me", UserId = 1 }
local BASE = { PlayerBuildings = { n1 = { 18, 24, 7, 1, 0, 0 } } }

-- pool = คนที่ถ้วยใกล้เรา, saves = เซฟของแต่ละคน ("error" = อ่านไม่ได้), online = คนในเซิร์ฟเวอร์นี้
local function setup(pool: { number }, saves: { [number]: any }, online: { any }): any
	local h = Harness.new()
	h:mock("ReplicatedStorage.SystemsShared.EventBus", {})
	h:mock("ReplicatedStorage.Packages.Promise", {})
	rawset(h:getGame():GetService("Players"), "GetPlayers", function()
		return online
	end)

	local service = h:require("ServerScriptService.Services.GamePlay.Match.RaidService").new()
	service._TrophyService = {
		Near = function()
			local list = {}
			for _, userId in pool do
				table.insert(list, { UserId = userId, Trophies = 0 })
			end
			return list
		end,
	}
	service._PlayerDataService = {
		Get = function()
			return 0
		end,
		ViewData = function(_, userId: number)
			if saves[userId] == "error" then
				error("read failed")
			end
			return saves[userId]
		end,
	}
	return service
end

testkit.test("ไม่มีทางเจอฐานตัวเอง", function()
	local service = setup({ 1, 2 }, { [1] = BASE, [2] = table.clone(BASE) }, { ME })
	for _ = 1, 50 do
		testkit.eq((service:_findOpponent(ME)), 2)
	end
	testkit.isNil((setup({ 1 }, { [1] = BASE }, { ME }):_findOpponent(ME)), "มีแค่ตัวเอง")
end)

testkit.test(
	"ไม่เจอคนเดิมสองครั้งติดกัน ถ้ายังมีคนอื่น",
	function()
		local service = setup({ 2, 3 }, { [2] = BASE, [3] = BASE }, { ME })
		local last = nil
		for _ = 1, 20 do
			local userId = service:_findOpponent(ME)
			testkit.ok(userId and userId ~= last)
			last = userId
		end
	end
)

testkit.test(
	"ข้ามเซฟที่หาย ว่าง หรืออ่านไม่ได้",
	function()
		for _, bad in { "error", {}, { PlayerBuildings = {} } } :: { any } do
			for _ = 1, 20 do
				testkit.eq((setup({ 2, 3, 4 }, { [2] = bad, [4] = BASE }, { ME }):_findOpponent(ME)), 4)
			end
		end
		testkit.isNil((setup({ 2, 3 }, { [2] = "error" }, { ME }):_findOpponent(ME)))
	end
)

testkit.test(
	"DataStore ล่ม ยังตีคนในเซิร์ฟเวอร์เดียวกันได้",
	function()
		local service = setup({}, { [1] = {}, [-2] = BASE }, { ME, { Name = "Player2", UserId = -2 } })
		testkit.eq((service:_findOpponent(ME)), -2)
	end
)

testkit.test(
	"ถ้วย: ตีคนเก่งกว่าได้มากกว่า เสียไม่เกินที่มี",
	function()
		local RaidConfig = Harness.new():require("ReplicatedStorage.Shared.RaidConfig")
		local even = RaidConfig.NewTarget(500, 2, { Trophies = 500 })
		local hard = RaidConfig.NewTarget(500, 2, { Trophies = 800 })
		local easy = RaidConfig.NewTarget(500, 2, { Trophies = 100 })
		testkit.eq(even.Win, 30)
		testkit.eq(even.Lose, 15)
		testkit.ok(hard.Win > even.Win and hard.Lose < even.Lose)
		testkit.ok(easy.Win < even.Win and easy.Lose > even.Lose)
		testkit.eq(RaidConfig.NewTarget(4, 2, {}).Lose, 4)
		testkit.eq(RaidConfig.Reward(even, 1).Trophies, 10)
		testkit.eq(RaidConfig.Reward(even, 0).Trophies, -15)
		testkit.eq(RaidConfig.Reward(even, 2).Loot.Crystals, 800, "Gold league")
		testkit.eq(RaidConfig.League(199).Name, "Bronze")
		testkit.eq(RaidConfig.League(200).Name, "Silver")
		testkit.isNil(select(2, RaidConfig.League(1e6)))
	end
)

process.exit(testkit.run())
