--!nonstrict
-- คำสั่งในแถบ Cmdr เรียกฟังก์ชันของเกมตรงๆ: เปลี่ยนชื่อฟังก์ชันแล้วคำสั่งพังโดยไม่มีใครรู้จนกว่าจะพิมพ์
local process = require("@lune/process")
local Harness = require("./harness")
local testkit = require("./testkit")
local World = require("./world")
local test, eq, ok = testkit.test, testkit.eq, testkit.ok

local function onScreen(me, file: string, ...): string
	local command = me.side.h:require(`ReplicatedStorage.Cmdr.Commands.{file}`)
	local answer = command.ClientRun({}, ...)
	me.world:step(1)
	me.world:check()
	return answer
end

local function onServer(me, file: string, ...): string
	local command = me.server.side.h:require(`ServerScriptService.CmdrCommands.{file}`)
	local args, answer = table.pack(...), nil
	me.server:run(function()
		answer = command({}, me.player, table.unpack(args, 1, args.n))
	end)
	me.world:step(1)
	me.world:check()
	return answer
end

test("commands that run on the player's screen", function()
	local me = World.solo({ Troops = World.army(5) })
	ok(onScreen(me, "PlayerDataclient", "all"):find("Crystals"))
	ok(onScreen(me, "PlayerDataclient", "debug"):find("ControllerLocator"))
	ok(onScreen(me, "BuildingMove", "n4"):find("n4"))
	ok(onScreen(me, "TestCameraAngle", "Pitch", 50):find("50"))

	ok(onScreen(me, "TestPathFinding"):find("Start a raid first"))
	me:search()
	ok(onScreen(me, "TestPathFinding", 3, 4):find("3,4"))
	eq(#me:controller("BattleController")._state.Units, 2, "both troops are walking")
	me.world:step(125)
	eq(me:controller("BattleController"):IsAway(), false, "the raid can end")
	me.world:check()
end)

test("commands that change a save", function()
	local me = World.solo()
	ok(onServer(me, "getdataServer"):find("PlayerBuildings"))
	ok(onServer(me, "setDataServer", "Gems", 5):find("55"))
	eq(me:data().Gems, 55)
	ok(onServer(me, "setDataServer", "Nope", 5):find("❌"))
	ok(onServer(me, "setDataServer", "Raids", 3):find("✅"), "two test players can skip the raids on the computer")
	ok(onServer(me, "setDataServer", "Moonstones", 30):find("✅"), "to try skill rolls without raiding")
	ok(onServer(me, "resetDataServer", "Gems, Crystals"):find("2 field"))
	eq(me:data().Gems, 50)
	me:place("AetherSiphon", 5, 5)
	me.world:step(1)
	ok(me:buildingModel("n5"))
	onServer(me, "resetDataServer", "RESET_ALL_FIELD")
	for _, record in me:data().PlayerBuildings do
		ok(record[3] ~= 9, "the siphon is gone") -- n5 เป็นต้นไม้ที่งอกใหม่แล้ว
	end
	local onServerSide, onClientSide = me:bases()
	eq(onClientSide, onServerSide)
end)

test("restart: from zero again, also in the clan and the ranking, but not in the middle of a raid", function()
	local me, world = World.solo({ Troops = World.army(5), Trophies = 700, Raids = 9, Crystals = 5000 })
	me:forge("C2S_CLAN_ACTION", { Action = "Create", Text = "Bears" })
	world:step(3)
	eq(me:data().ClanId, "Bears")
	me:give("Items", { RubyRing = { Level = 2 } })
	me:place("AetherSiphon", 5, 5)
	me:press("Hide")
	me:search()
	me:deploy(1, 2, 2)
	world:step(1)
	ok(onServer(me, "restartServer"):find("in a raid"))
	eq(me:data().Trophies ~= 0, true, "nothing happened")
	me:giveUp()
	world:step(5)

	ok(onServer(me, "restartServer"):find("starts again"))
	world:step(3)
	local save = me:data()
	eq(save.Trophies, 0)
	eq(save.Raids, 0)
	eq(save.Crystals, 500)
	eq(save.ClanId, "")
	eq(#save.Troops, 0)
	eq(next(save.Items), nil)
	eq(next(world.stores.COB_Clans_v1.Bears.Members), nil, "nobody is left in the clan")
	eq(world.stores["ordered:COB_Trophies_v1"]["7"], 0)
	ok(me:sees("Getting started 1/10"), "the tutorial starts again, although it was hidden")
	local onServerSide, onClientSide = me:bases()
	eq(onClientSide, onServerSide)
	eq(onServer(me, "restartServer"):find("starts again") ~= nil, true, "a second time, without a clan")
end)

-- รายชื่อแอดมินอยู่ในเครื่องเท่านั้น (gitignore); ถ้าไม่มีไฟล์ Cmdr ไม่ให้ใครใช้คำสั่งเลยในเกมจริง
test("only admins can use the commands", function()
	local h = Harness.new()
	local game = h:getGame()
	local secrets = game:GetService("ServerStorage"):FindFirstChild("Secrets")
	if not (secrets and secrets:FindFirstChild("Hooks")) then
		return print("    skipped: there is no admin list on this computer")
	end
	local beforeRun
	h:require("ServerStorage.Secrets.Hooks.Admins")({
		RegisterHook = function(_, _, hook)
			beforeRun = hook
		end,
	})
	local groups = { DefaultAdmin = true, DefaultDebug = true } -- มากับ Cmdr: kick, teleport, ...
	for _, script in game:GetService("ServerScriptService").CmdrCommands:GetChildren() do
		if not script.Name:match("Server$") then
			groups[h:require(script).Group] = true
		end
	end
	ok(groups.Admin, "our own commands were checked")
	for group in groups do
		ok(beforeRun({ Group = group, Executor = { UserId = 1 } }), `a stranger is refused in {group}`)
	end
end)

process.exit(testkit.run())
