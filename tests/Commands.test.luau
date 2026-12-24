--!nonstrict
-- คำสั่งในแถบ Cmdr เรียกฟังก์ชันของเกมตรงๆ: เปลี่ยนชื่อฟังก์ชันแล้วคำสั่งพังโดยไม่มีใครรู้จนกว่าจะพิมพ์
local process = require("@lune/process")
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

process.exit(testkit.run())
