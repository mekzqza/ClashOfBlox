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
local BASE = { PlayerBuildings = { n1 = { 18, 24, 7, 1, 0, 0 } }, Raids = 3 } -- 3 = เลยช่วงมือใหม่แล้ว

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
		Get = function(_, player: any, key: string)
			return if key ~= "Raids" then 0 elseif player == ME then 3 else saves[player.UserId].Raids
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
	"ข้ามคนที่มีโล่ และจำไว้ไม่อ่านเซฟซ้ำ",
	function()
		local shielded = { PlayerBuildings = BASE.PlayerBuildings, Raids = 3, ShieldUntil = os.time() + 100 }
		local service = setup({ 2, 3 }, { [2] = shielded, [3] = BASE }, { ME })
		for _ = 1, 20 do
			testkit.eq((service:_findOpponent(ME)), 3)
		end
		service._lastOpponent = {}
		service._PlayerDataService.ViewData = function(_, userId: number)
			testkit.ok(
				userId ~= 2,
				"อ่านเซฟของคนที่รู้อยู่แล้วว่ามีโล่"
			)
			return BASE
		end
		for _ = 1, 20 do
			service:_findOpponent(ME)
		end
	end
)

testkit.test(
	"มือใหม่ที่ยังค้างอยู่ในตารางถ้วย: ไม่มีใครตีได้",
	function()
		for _, raids in { 0, 2, "ไม่มี field นี้" } :: { any } do
			local beginner = { PlayerBuildings = BASE.PlayerBuildings, Raids = tonumber(raids) }
			local service = setup({ 2, 3 }, { [2] = beginner, [3] = BASE }, { ME })
			for _ = 1, 20 do
				testkit.eq((service:_findOpponent(ME)), 3)
			end
		end
	end
)

testkit.test(
	"เซิร์ฟเวอร์ที่เกือบทุกคนเป็นมือใหม่: คนเดียวที่ตีได้ ยังเจอทุกครั้ง",
	function()
		local online: { any }, saves: { [number]: any } = { ME, { Name = "real", UserId = 2 } }, { [2] = BASE }
		for userId = 3, 22 do
			table.insert(online, { Name = "new", UserId = userId })
			saves[userId] = { PlayerBuildings = BASE.PlayerBuildings, Raids = 0 }
		end
		for _ = 1, 20 do
			testkit.eq((setup({}, saves, online):_findOpponent(ME)), 2)
		end
	end
)

local MINE, NEXUS, VAULT, TURRET = 10, 1, 11, 2
local NOW = 1_000_000
local function target(myTrophies: number, owner: any): any
	local RaidConfig = Harness.new():require("ReplicatedStorage.Shared.RaidConfig")
	return RaidConfig, RaidConfig.NewTarget(myTrophies, 2, owner, owner.PlayerBuildings, NOW)
end
local function result(stars: number, destroyed: { string }): any
	return { Stars = stars, Destroyed = destroyed, DestroyedPercent = 0, Reason = "GiveUp" }
end

testkit.test(
	"ถ้วย: ตีคนเก่งกว่าได้มากกว่า เสียไม่เกินที่มี",
	function()
		local RaidConfig, even = target(500, { Trophies = 500, PlayerBuildings = {} })
		local _, hard = target(500, { Trophies = 800, PlayerBuildings = {} })
		local _, easy = target(500, { Trophies = 100, PlayerBuildings = {} })
		testkit.eq(even.Win, 30)
		testkit.eq(even.Lose, 15)
		testkit.ok(hard.Win > even.Win and hard.Lose < even.Lose)
		testkit.ok(easy.Win < even.Win and easy.Lose > even.Lose)
		testkit.eq(select(2, target(4, { PlayerBuildings = {} })).Lose, 4)
		testkit.eq(RaidConfig.Reward(even, result(1, {})).Trophies, 10)
		testkit.eq(RaidConfig.Reward(even, result(0, {})).Trophies, -15)
		testkit.eq(RaidConfig.Reward(even, result(2, {})).Total.Crystals, 800, "Gold league")
		testkit.eq(RaidConfig.League(199).Name, "Bronze")
		testkit.eq(RaidConfig.League(200).Name, "Silver")
		testkit.isNil(select(2, RaidConfig.League(1e6)))
	end
)

testkit.test(
	"ของที่ปล้นได้: 20% ของคลังแบ่งตามความจุ + ครึ่งหนึ่งของเหมือง เฉพาะตึกที่พัง",
	function()
		local owner = {
			Crystals = 1000,
			Aethers = 100,
			PlayerBuildings = {
				nexus = { 1, 1, NEXUS, 1, 0, 0 },
				vault = { 9, 1, VAULT, 1, 0, 0 },
				unfinished = { 20, 1, VAULT, 0, NOW + 9, 0 },
				mine = { 9, 9, MINE, 1, 0, 0 }, -- เต็มแล้ว
				turret = { 1, 9, TURRET, 1, 0, 0 },
			},
		}
		local RaidConfig, found = target(0, owner)
		testkit.isNil(found.Loot.turret)
		testkit.isNil(found.Loot.unfinished)
		local fromStorage = found.Loot.nexus.Crystals + found.Loot.vault.Crystals
		testkit.ok(fromStorage >= 199 and fromStorage <= 200, tostring(fromStorage))
		testkit.eq(found.Loot.nexus.Aethers, 20)
		testkit.eq(found.Loot.vault.Aethers, 0)
		testkit.ok(found.Loot.mine.Crystals > 0)

		local reward = RaidConfig.Reward(found, result(0, { "vault", "turret" }))
		testkit.eq(
			reward.Total.Crystals,
			found.Loot.vault.Crystals,
			"0 ดาวก็ยังได้ของที่ปล้นมา"
		)
		testkit.eq(reward.Total.Aethers, 0)
	end
)

process.exit(testkit.run())
