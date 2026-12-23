--!strict
--[[
	หาคู่ต่อสู้: ต้องไม่เจอตัวเอง และเซฟเสียหรือ DataStore ล่มต้องไม่ทำให้หาไม่ได้
		lune run tests/RaidService.test.luau
]]

local process = require("@lune/process")
local testkit = require("./testkit")
local Harness = require("./harness")

local ME: any = { Name = "me", UserId = 1 }
local BASE = { PlayerBuildings = { n1 = { 18, 24, 7, 1, 0, 0 } } }

-- pool = คนที่เข้าเกมล่าสุด, saves = เซฟของแต่ละคน ("error" = อ่านไม่ได้), online = คนในเซิร์ฟเวอร์นี้
local function setup(pool: { number }?, saves: { [number]: any }, online: { any }): any
	local h = Harness.new()
	h:mock("ReplicatedStorage.SystemsShared.EventBus", {})
	h:mock("ReplicatedStorage.Packages.Promise", {})
	local game = h:getGame()
	rawset(game:GetService("Players"), "GetPlayers", function()
		return online
	end)

	local service: any
	rawset(game:GetService("DataStoreService"), "GetOrderedDataStore", function()
		service.poolReads += 1
		local page = {}
		for _, userId in pool or error("DataStore down") do
			table.insert(page, { key = tostring(userId), value = 0 })
		end
		return {
			GetSortedAsync = function()
				return {
					GetCurrentPage = function()
						return page
					end,
				}
			end,
		}
	end)

	service = h:require("ServerScriptService.Services.GamePlay.Match.RaidService").new()
	service.poolReads = 0
	service._PlayerDataService = {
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
	local other = table.clone(BASE)
	local service = setup({ 1, 2 }, { [1] = BASE, [2] = other }, { ME })
	for _ = 1, 50 do
		testkit.eq(service:_findOpponent(ME), other)
	end
	testkit.eq(
		service.poolReads,
		1,
		"โหลดรายชื่อครั้งเดียว ไม่ใช่ทุกครั้งที่หา"
	)
end)

testkit.test("มีแค่ตัวเอง = ไม่มีคู่ต่อสู้", function()
	testkit.isNil(setup({ 1 }, { [1] = BASE }, { ME }):_findOpponent(ME))
end)

testkit.test(
	"ข้ามเซฟที่หาย ว่าง หรืออ่านไม่ได้",
	function()
		for _, bad in { "error", {}, { PlayerBuildings = {} } } :: { any } do
			for _ = 1, 20 do
				testkit.eq(setup({ 2, 3, 4 }, { [2] = bad, [4] = BASE }, { ME }):_findOpponent(ME), BASE)
			end
		end
		testkit.isNil(setup({ 2, 3 }, { [2] = "error" }, { ME }):_findOpponent(ME))
	end
)

testkit.test(
	"DataStore ล่ม ยังตีคนในเซิร์ฟเวอร์เดียวกันได้",
	function()
		local service = setup(nil, { [1] = {}, [-2] = BASE }, { ME, { Name = "Player2", UserId = -2 } })
		testkit.eq(service:_findOpponent(ME), BASE)
	end
)

process.exit(testkit.run())
