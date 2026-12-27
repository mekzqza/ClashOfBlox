--!nonstrict
--[[
	ของขวัญรายวัน: วันละชิ้นเสมอ ไม่ว่าจะกดกี่ครั้ง ย้ายเซิร์ฟเวอร์ หรือหายไปกี่วัน
		lune run tests/Daily.test.luau
]]
local process = require("@lune/process")
local testkit = require("./testkit")
local World = require("./world")
local test, eq, ok = testkit.test, testkit.eq, testkit.ok

local DAY = 24 * 3600

local function badge(me): string?
	local label = me.gui.Menu:FindFirstChild("Daily", true):FindFirstChild("Badge")
	return if label and label.Visible then label.Text else nil
end

local function collect(me)
	me:press("Collect", "Daily rewards")
	me.world:step(0.5)
end

test("the first reward is ready at once, and there is only one a day", function()
	local me, world = World.solo({ Gems = 50 })
	local sent = me:record("C2S_COLLECT_DAILY")
	eq(badge(me), "1")
	me:press("Daily", "Menu")
	world:step(0.5)
	ok(me:sees("Your reward for today is ready!"))
	me:press("Day6", "Daily rewards")
	ok(me:sees("9 Moonstones, on another day"))
	eq(#sent, 0, "not yet")
	collect(me)
	eq(me:data().Gems, 55)
	ok(me:sees("+5 Gems! Tomorrow you get 3 Moonstones"))
	eq(badge(me), nil)
	ok(me:sees("Come back tomorrow"))

	collect(me)
	ok(me:sees("You already have today's reward"))
	eq(#sent, 1, "the grey button doesn't ask the server")
	for _ = 1, 3 do
		me:forge("C2S_COLLECT_DAILY")
	end
	world:step(1)
	eq(me:data().Gems, 55, "and the server doesn't believe a cheater")
	eq(me:data().Daily.Claimed, 1)
	world:check()
end)

test("many requests in the same moment give one reward", function()
	local me, world = World.solo({ Gems = 0 })
	for _ = 1, 5 do
		me.zap.C2S_COLLECT_DAILY.Fire()
	end
	world:step(1)
	eq(me:data().Gems, 5)
	world:check()
end)

test("a whole week, then it starts again; days you miss cost nothing", function()
	local me, world = World.solo({ Gems = 0, Moonstones = 0 })
	local config = me.side.h:require("ReplicatedStorage.Shared.DailyConfig")
	me:press("Daily", "Menu")
	world:step(0.5)
	local expected = { Gems = 0, Moonstones = 0 }
	for turn = 1, #config.WEEK + 1 do
		local reward = config.WEEK[(turn - 1) % #config.WEEK + 1]
		expected[reward.Resource] += reward.Amount
		collect(me)
		eq(me:data().Gems, expected.Gems, `turn {turn}`)
		eq(me:data().Moonstones, expected.Moonstones, `turn {turn}`)
		if turn == #config.WEEK then
			local picked = 0
			for day = 1, #config.WEEK do
				local card = me.gui["Daily rewards"]:FindFirstChild(`Day{day}`, true)
				picked += if me:read(card):find("Day", 1, true) then 1 else 0
				me:press(`Day{day}`, "Daily rewards")
				ok(me:sees("You already have this one"), `day {day} is done until tomorrow`)
			end
			eq(picked, 7)
		end
		world:skip(if turn == 3 then 9 * DAY else DAY)
		world:step(1.5)
		eq(badge(me), "1")
	end
	world:check()
end)

test("a new day begins at midnight UTC, also while the window is open", function()
	local me, world = World.solo()
	world:skip(DAY - world:time() % DAY - 60) -- 23:59
	me:press("Daily", "Menu")
	world:step(1)
	collect(me)
	eq(me:data().Daily.Claimed, 1)
	world:step(50)
	eq(badge(me), nil)
	world:step(12)
	eq(badge(me), "1")
	collect(me)
	eq(me:data().Daily.Claimed, 2)
	world:check()
end)

test("an old save gets it too, and another server knows what you already have", function()
	local world = World.new()
	world:save(7, { Gems = 10 }) -- without the field, like every save from before
	local server = world:server()
	local me = server:join({ UserId = 7, Name = "Me" })
	world:step(1)
	eq(me:sees("Tomorrow you get"), nil, "nothing to celebrate when the save arrives")
	me:press("Daily", "Menu")
	world:step(0.5)
	collect(me)
	eq(me:data().Gems, 15)
	server:leave(me)
	world:step(5)

	me = world:server():join({ UserId = 7, Name = "Me" })
	world:step(10)
	eq(badge(me), nil)
	eq(me:sees("Tomorrow you get"), nil)
	me:forge("C2S_COLLECT_DAILY")
	world:step(1)
	eq(me:data().Gems, 15)
	world:check()
end)

test("setdata me Daily.Day -1 makes the next reward ready", function()
	local me, world = World.solo({ Gems = 0 })
	me:forge("C2S_COLLECT_DAILY")
	world:step(1)
	eq(badge(me), nil)
	local command = me.server.side.h:require("ServerScriptService.CmdrCommands.setDataServer")
	ok(command(nil, me.player, "Daily.Day", -1):find("✅"))
	world:step(1.5)
	eq(badge(me), "1")
	world:check()
end)

process.exit(testkit.run())
