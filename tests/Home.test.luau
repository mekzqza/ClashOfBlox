--!nonstrict
-- ฐานของผู้เล่น ผ่านเกมจริงทั้งสองฝั่ง: วาง ย้าย เก็บทรัพยากร ร้านค้า และซ่อน/คืนฐานตอน raid

local process = require("@lune/process")
local roblox = require("@lune/roblox")
local testkit = require("./testkit")
local World = require("./world")
local test, eq, ok = testkit.test, testkit.eq, testkit.ok

local NEXUS_5 = { n2 = { 23, 20, 1, 5, 0, 0 } } -- ตึกตั้งต้นอื่นเติมให้เองตอนโหลดเซฟ
local RICH = { Gems = 0, Crystals = 1000, Aethers = 1000, PlayerBuildings = NEXUS_5 }
local POOR = { Crystals = 200, Aethers = 0, PlayerBuildings = NEXUS_5 }

-- ฐานและเงินที่ผู้เล่นเห็นตรงกับที่ server เก็บ
local function inSync(me)
	me.world:check()
	local onServer, onClient = me:bases()
	eq(onClient, onServer, "base")
	for _, key in { "Crystals", "Aethers" } do
		eq(me:controller("PlayerDataController"):Get(key), me:data()[key], key)
	end
end

-- ข้อความวางตึกที่ผู้เล่นโกงส่งเอง
local function forgePlace(me, gridX: number, gridZ: number, buildingEnum: number)
	me:forge("C2S_PLAYER_REQUEST_PLACE", {
		Gridx = gridX,
		Gridz = gridZ,
		BuildingEnum = buildingEnum,
		Position = roblox.Vector3.zero,
	})
end

local function forgeMove(me, buildingId: string, gridX: number, gridZ: number, others: { string }?)
	me:forge("C2S_UPDATE_BUILDING_POSITION", {
		BuildingId = buildingId,
		Gridx = gridX,
		Gridz = gridZ,
		Others = others,
		Position = roblox.Vector3.zero,
	})
end

local function count(list): number
	local total = 0
	for _ in list do
		total += 1
	end
	return total
end

local MOON_ROCK = 48

-- ตึกที่เป็นต้นไม้หรือหิน ไม่นับ Moon Rock; ค่าที่สอง = Moon Rock
local function obstacles(me): ({ string }, string?)
	local config = me.side.h:require("ReplicatedStorage.Shared.BuildingConfig")
	local ids, rock = {}, nil
	for id, record in me:data().PlayerBuildings do
		if record[3] == MOON_ROCK then
			rock = id
		elseif config:GetCategoryByEnum(record[3]) == "Obstacle" then
			table.insert(ids, id)
		end
	end
	return ids, rock
end

test("new player gets the starting base, money, and some trees to clear", function()
	local world = World.new()
	local me = world:server():join({ UserId = 7, Name = "Me" })
	eq(me:data().Crystals, 500)
	eq(me:data().Aethers, 500)
	world:step(2)
	local ids, rock = obstacles(me)
	ok(#ids >= 5 and #ids <= 9, `{#ids} obstacles`)
	eq(count(me:data().PlayerBuildings), 4 + #ids + 1)
	inSync(me)

	me:clickBuilding(rock)
	me:press("Info", "BuildingPanel")
	ok(me:sees("Dig it up, it's free"))
	me:press("Info", "BuildingPanel")
	me:press("Dig", "BuildingPanel")
	world:step(1)
	ok(me:sees("You found 3 Moonstones!"))
	eq(me:data().Moonstones, 3)
	eq(me:data().Crystals, 500)
	eq(select(2, obstacles(me)), nil)
	inSync(me)

	me:give("Experience", 48)
	me:clickBuilding(ids[1])
	eq(me:sees("Clear it for XP"), nil, "only the buttons, until you ask for more")
	me:press("Info", "BuildingPanel")
	ok(me:sees("Clear it for XP"))
	me:press("Clear", "BuildingPanel")
	world:step(1)
	eq(#obstacles(me), #ids - 1)
	eq(me:sees("Clear it for XP"), nil, "the panel closes")
	eq(me:data().Level, 2)
	eq(me:data().Experience, 3)
	ok(me:data().Gems >= 10)
	ok(me:sees("You reached level 2! +10 Gems"))
	inSync(me)
end)

test("the name label follows the selected building: built, upgraded, cleared", function()
	local me, world = World.solo({
		Crystals = 2000,
		Aethers = 2000,
		PlayerBuildings = { n1 = { 23, 20, 1, 2, 0, 0 }, tree = { 5, 20, 4, 1, 0, 0 } },
	})
	local function shows(text: string)
		local label = me.gui.BuildingLabel
		eq(me:read(label), text)
		ok(label.Adornee:IsDescendantOf(me:buildingModel("n5")), "the label hangs on the model that is there now")
	end
	me:place("ArcaneTurret", 2, 2)
	world:step(1)
	me:clickBuilding("n5")
	shows("Arcane Turret Under construction")
	world:step(12)
	shows("Arcane Turret Level 1")
	me:pressRow("Arcane Turret, level 1", "Upgrade")
	world:step(45)
	shows("Arcane Turret Level 2")

	me:clickBuilding("tree")
	eq(me:read(me.gui.BuildingLabel), "Tree", "a tree has no level")
	me:press("Clear", "BuildingPanel")
	world:step(1)
	eq(me.gui:FindFirstChild("BuildingLabel"), nil)
	world:check()
end)

test("placing charges the right resource once, and finishes", function()
	local me, world = World.solo(RICH)
	me:place("ArcaneTurret", 2, 2)
	me:place("CrystalMine", 6, 2)
	world:step(20)
	eq(me:data().Crystals, 850)
	eq(me:data().Aethers, 850)
	eq(me:data().PlayerBuildings.n5[3], 2)
	eq(me:data().PlayerBuildings.n5[4], 1)
	inSync(me)
end)

test("money for one: the second placement is stopped, no desync", function()
	local me, world = World.solo(POOR, { latency = 0.5 })
	me:place("ArcaneTurret", 2, 2)
	me:place("ArcaneTurret", 6, 2)
	me:place("CrystalMine", 10, 2)
	world:step(20)
	eq(me:data().Crystals, 50)
	eq(count(me:data().PlayerBuildings), 5)
	inSync(me)
end)

test("only as many buildings at once as there are builders", function()
	local me, world = World.solo(RICH)
	local function busy(): number
		local total = 0
		for _, record in me:data().PlayerBuildings do
			total += if record[5] ~= 0 then 1 else 0
		end
		return total
	end
	me:place("ArcaneTurret", 2, 2)
	world:step(5)
	me:place("ArcaneTurret", 6, 2)
	world:step(1)
	me:place("ArcaneTurret", 10, 2)
	forgePlace(me, 14, 2, 2)
	eq(busy(), 2)
	ok(me:sees("0/2 Builders"), "both are busy")
	world:step(6)
	eq(busy(), 1)
	me:place("ArcaneTurret", 10, 2)
	world:step(30)
	eq(busy(), 0)
	eq(count(me:data().PlayerBuildings), 7)
	ok(me:sees("2/2 Builders"))
	inSync(me)
end)

test("server refuses forged placements and takes no money", function()
	local me = World.solo(POOR)
	local before = me:bases()
	for _, forged in
		{
			{ 24, 21, 2, "on the nexus" },
			{ 21, 18, 2, "corner overlap" },
			{ 48, 2, 2, "past the x edge" },
			{ 2, 48, 2, "past the z edge" },
			{ 60000, 60000, 2, "far away" },
			{ 2, 2, 10, "no aethers" },
			{ 2, 2, 3, "no config" },
			{ 2, 2, 200, "unknown building" },
		}
	do
		forgePlace(me, forged[1], forged[2], forged[3])
		eq(me:bases(), before, forged[4])
	end
	eq(me:data().Crystals, 200)
	forgePlace(me, 47, 47, 2)
	ok(me:data().PlayerBuildings.n5, "the exact corner is legal")
	eq(me:data().Crystals, 50)
	me.world:check()
end)

test("the player is told why, and the message goes away", function()
	local me, world = World.solo(POOR)
	eq(me:sees("Not enough"), nil)
	forgePlace(me, 2, 2, 10)
	world:step(0.5)
	ok(me:sees("Not enough Aethers"))
	forgePlace(me, 24, 21, 2)
	world:step(0.5)
	ok(me:sees("You can't build there"))
	world:step(4)
	eq(me:sees("You can't"), nil)
end)

test("a new building shows up when the server has saved it, at a free spot near the middle", function()
	local me, world = World.solo(RICH, { latency = 0.5 })
	local controller = me:controller("BuildingController")
	controller:_startPlacement("ArcaneTurret")
	ok(controller._session.CanPlace, "the preview starts on free ground")
	local gridX, gridZ = controller._session.Gridx, controller._session.Gridz
	ok(math.abs(gridX - 25) < 10 and math.abs(gridZ - 25) < 10, "near the middle")
	me:press("ConfirmBnt")
	eq(controller._session, nil)
	eq(me:buildingModel("n5"), nil, "not guessed")
	world:step(2)
	ok(me:buildingModel("n5"))
	eq(me:data().PlayerBuildings.n5[1], gridX)
	inSync(me)
end)

test("a full storage leaves the rest in the mine", function()
	local me, world = World.solo({ Crystals = 1980, Aethers = 0 })
	world:step(150)
	me:clickBuilding("n4")
	world:step(1)
	eq(me:data().Crystals, 2000, "the nexus holds 2000")
	ok(me:sees("Your Crystals storage is full"))
	me:give("Crystals", 1500)
	me:clickBuilding("n4")
	world:step(1)
	local rest = World.BuildingConfig:GetBuildingData("CrystalMine", 1).Capacity - 20
	ok(me:data().Crystals >= 1500 + rest and me:data().Crystals < 1510 + rest, "the rest was still there")
	inSync(me)
end)

test("Reward Chest: ten Gems a day, a part of a Gem is not lost, and raiders get none", function()
	local me, world = World.solo({ Gems = 5 })
	local quarter = 86400 / 4
	local function chest(age: number)
		me:give("PlayerBuildings.chest", { 5, 5, 45, 1, 0, world:time() - age })
		world:step(1)
	end
	chest(quarter)
	local loot = me:watch("loot")
	me:clickBuilding("chest")
	me:press("Info", "BuildingPanel")
	ok(me:sees("Makes 10 Gems a day"))
	world:step(1)
	eq(me:data().Gems, 7)
	eq(loot[1][1], "Gems")
	local kept = world:time() - me:data().PlayerBuildings.chest[6]
	ok(math.abs(kept - quarter / 5) < 5, `half a Gem is still there: {kept}`)
	me:clickBuilding("chest")
	world:step(1)
	eq(me:data().Gems, 7, "not a whole one yet")

	chest(30 * 86400)
	local record = me:data().PlayerBuildings.chest
	local h = me.side.h
	local RaidConfig = h:require("ReplicatedStorage.Shared.RaidConfig")
	eq(next(RaidConfig.LootIn({ chest = record }, me:data(), world:time())), nil)
	eq(#h:require("ReplicatedStorage.Shared.BaseStats").Holds(record), 0)
	me:clickBuilding("chest")
	world:step(1)
	eq(me:data().Gems, 27, "it holds 20")
	inSync(me)
end)

test("upgrade a mine from the panel, then finish the next one with gems", function()
	local me, world = World.solo(RICH)
	me:clickBuilding("n4")
	ok(me:sees("Crystal Mine, level 1"))
	eq(me:sees("600 > 900 per hour"), nil)
	me:press("Info", "BuildingPanel")
	ok(me:sees("600 > 900 per hour"))
	me:clickBuilding("n1")
	ok(me:sees("army space"), "the card stays open for the next building")
	me:clickBuilding("n4")
	me:press("Info", "BuildingPanel")
	eq(me:sees("600 > 900 per hour"), nil)
	me:pressRow("Crystal Mine, level 1", "Upgrade 380 Aethers 40s")
	world:step(1)
	eq(me:data().Aethers, 620)
	ok(me:sees("Crystal Mine", "Level 2 ready in"))
	ok(me:sees("1/2 Builders"), "a builder is busy")
	eq(me:data().PlayerBuildings.n4[4], 1)
	me:pressRow("Level 2 ready", "Finish now")
	world:step(1)
	eq(me:data().PlayerBuildings.n4[4], 1, "no gems")
	world:step(41)
	eq(me:data().PlayerBuildings.n4[4], 2)
	inSync(me)

	me:give("Aethers", 5000)
	me:give("Gems", 10)
	me:pressRow("Crystal Mine, level 2", "Upgrade")
	world:step(1)
	me:pressRow("Level 3 ready", "Finish now 3 Gems")
	world:step(1)
	eq(me:data().PlayerBuildings.n4[4], 3)
	eq(me:data().Gems, 7)
	inSync(me)
	me:controller("BuildingPanelVisualize"):_select(nil)
	eq(me:sees("Crystal Mine, level"), nil)
end)

test("the nexus opens the next level, and the shop says what is missing", function()
	local me, world = World.solo({ Crystals = 2000, Aethers = 2000 })
	me:place("ArcaneTurret", 2, 2)
	world:step(12)
	me:press("BuildingShop")
	me:press("Defence", "Shop")
	ok(me:sees("1/1", "Arcane Turret Nexus 2 Lock"))
	me:press("ArcaneTurret", "Shop")
	eq(me:controller("BuildingController")._session, nil)
	ok(me:sees("You need a level 2 Nexus first"))
	me:clickBuilding("n2")
	me:pressRow("Nexus, level 1", "Upgrade 1,000 Crystals")
	world:step(125)
	eq(me:data().PlayerBuildings.n2[4], 2)
	me:press("BuildingShop")
	ok(me:sees("1/2", "Arcane Turret 150 Crystals"), "the same tab is still open")
	ok(me:sees("Max: 4,400"))
	inSync(me)
end)

test("walls: each one starts the next in the same direction, at once, while the builders are busy", function()
	local world = World.new()
	world:save(7, RICH)
	local me = world:server():join({ UserId = 7, Name = "Me" })
	world:step(1)
	me:place("CrystalVault", 2, 2)
	me:place("AetherWell", 7, 2)
	world:step(1)
	eq(me:sees("builders are busy"), nil)
	me:give("Crystals", 45)

	local controller = me:controller("BuildingController")
	local function confirm(x: number, z: number)
		eq(`{controller._session.Gridx},{controller._session.Gridz}`, `{x},{z}`)
		controller:_confirmPlacement()
		world:step(1)
	end
	me:place("Wall", 2, 40)
	world:step(1)
	confirm(3, 40)
	controller:_moveTo(3, 41)
	confirm(3, 41)
	confirm(3, 42)
	eq(controller._session, nil, "no money for a fifth")
	eq(me:data().Crystals, 5)
	local walls = 0
	for _, record in me:data().PlayerBuildings do
		if record[3] == 17 then
			walls += 1
			eq(record[4], 1)
			eq(record[5], 0)
		end
	end
	eq(walls, 4)
	inSync(me)
end)

test("walls: upgrade one, or all of the same level as far as the money goes", function()
	local world = World.new()
	local base = { n2 = NEXUS_5.n2, w9 = { 40, 9, 17, 2, 0, 0 } }
	for index = 1, 5 do
		base[`w{index}`] = { 40, index, 17, 1, 0, 0 }
	end
	world:save(7, { Crystals = 105, PlayerBuildings = base })
	local me = world:server():join({ UserId = 7, Name = "Me" })
	world:step(1)
	me:clickBuilding("w1")
	ok(me:sees("Upgrade 3 90 Crystals"), "105 Crystals pay for three of the five")
	eq(me:read(me:pressRow("Wall, level 1", "Upgrade")), "Upgrade 30 Crystals Upgrade", "no build time")
	world:step(1)
	eq(me:data().PlayerBuildings.w1[4], 2)
	eq(me:data().Crystals, 75)
	me:clickBuilding("w2")
	me:pressRow("Wall, level 1", "Upgrade 2")
	world:step(1)
	local levels = {}
	for id, record in me:data().PlayerBuildings do
		if record[3] == 17 then
			levels[record[4]] = (levels[record[4]] or 0) + 1
		end
	end
	eq(levels[1], 2, "75 Crystals pay for two")
	eq(levels[2], 4)
	eq(levels[3], nil)
	eq(me:data().Crystals, 15)
	eq(me:sees("Not enough"), nil)

	-- รายชื่อปลอม: กติกาเดิมทุกหลัง และจบที่หลังแรกที่ไม่ได้
	me:give("Crystals", 45)
	local walls = {}
	for id, record in me:data().PlayerBuildings do
		if record[3] == 17 and record[4] == 1 then
			table.insert(walls, id)
		end
	end
	me:forge("C2S_BUILDING_ACTION", { BuildingId = walls[1], Action = "Upgrade", Others = { "nothing", walls[2] } })
	world:step(1)
	eq(me:data().PlayerBuildings[walls[1]][4], 2)
	eq(me:data().PlayerBuildings[walls[2]][4], 1)
	eq(me:data().Crystals, 15)
	me:forge("C2S_BUILDING_ACTION", { BuildingId = walls[2], Action = "Upgrade", Others = { "w1", "w9" } })
	world:step(1)
	eq(me:data().Crystals, 15)
	inSync(me)
end)

test("walls: a whole row moves at once, or not at all", function()
	local world = World.new()
	local base = {
		n2 = NEXUS_5.n2,
		tree = { 30, 40, 4, 1, 0, 0 },
		short = { 8, 41, 17, 1, 0, 0 },
		apart = { 12, 40, 17, 1, 0, 0 },
	}
	for index = 1, 5 do
		base[`w{index}`] = { 5 + index, 40, 17, 1, 0, 0 }
	end
	world:save(7, { PlayerBuildings = base })
	local me = world:server():join({ UserId = 7, Name = "Me" })
	world:step(1)
	local controller = me:controller("BuildingController")
	-- ที่ของกำแพงทั้งแถว แล้วตรวจว่าจอกับช่องที่ว่างตรงกับเซฟด้วย
	local function row(): string
		inSync(me)
		local cells = {}
		for _, record in me:data().PlayerBuildings do
			for cell in me:controller("GridController"):GetCells(record[1], record[2], 1, 1) do
				cells[cell] = true
			end
		end
		for cell in cells do
			ok(me:controller("GridController")._occupiedCells[cell], `{cell} is taken`)
		end
		eq(me:controller("GridController")._occupiedCells["5,40"], nil, "nobody ever stood here")
		local places = {}
		for index = 1, 5 do
			local record = me:data().PlayerBuildings[`w{index}`]
			table.insert(places, `{record[1]},{record[2]}`)
		end
		return table.concat(places, " ")
	end
	local function frames(): number
		local total = 0
		for id in me:data().PlayerBuildings do
			total += if me:buildingModel(id):FindFirstChildOfClass("SelectionBox") then 1 else 0
		end
		return total
	end

	me:clickBuilding("apart")
	eq(me:sees("Select row"), nil, "it stands alone")
	me:clickBuilding("w3")
	me:pressRow("Wall, level 1", "Select row")
	ok(me:sees("Hold the row"))
	world:step(0.1)
	ok(me:sees("Row of 5 walls", "Turn", "Upgrade 5 150 Crystals"))
	eq(frames(), 5, "the longer of the two rows through this wall")

	me:clickBuilding("w5")
	eq(frames(), 5, "any wall of the row will do")
	me:move("w5", 11, 40)
	world:step(1)
	eq(row(), "7,40 8,40 9,40 10,40 11,40", "each one takes the place of the next")
	eq(me:controller("GridController")._occupiedCells["6,40"], nil, "and the first cell is free")
	eq(me:data().PlayerBuildings.short[2], 41, "the crossing wall stays")
	eq(frames(), 5, "still selected")

	controller:MoveBuilding("w1")
	controller:_moveTo(8, 40)
	eq(controller._session.CanPlace, false, "the last one would stand on the wall apart")
	controller:_confirmMove()
	eq(row(), "7,40 8,40 9,40 10,40 11,40")
	local others = { "w2", "w3", "w4", "w5", "w5", "nothing" }
	forgeMove(me, "w1", 8, 40, others)
	world:step(1)
	ok(me:sees("You can't move it there"), "and the server says the same")
	forgeMove(me, "w1", 46, 10, others)
	forgeMove(me, "w1", 7, 30, { "w2", "tree" })
	world:step(1)
	eq(row(), "7,40 8,40 9,40 10,40 11,40", "all or nothing")

	-- ข้อมูลใหม่มาระหว่างลาก: กลับที่เดิมทั้งแถว
	controller:MoveBuilding("w2")
	controller:_moveTo(8, 30)
	me:give("Crystals", 100)
	me:forge("C2S_BUILDING_ACTION", { BuildingId = "w4", Action = "Upgrade" })
	world:step(1)
	eq(controller._session, nil)
	eq(frames(), 5, "the new model has its frame too")
	eq(row(), "7,40 8,40 9,40 10,40 11,40")
	me:clickBuilding("short")
	eq(frames(), 0, "another building: the row is let go")
	me:move("w1", 7, 30)
	world:step(1)
	eq(row(), "7,30 8,40 9,40 10,40 11,40", "one wall again")

	forgeMove(me, "nothing", 30, 30, { "w1" })
	world:step(1)
	eq(row(), "7,30 8,40 9,40 10,40 11,40")
end)

-- เซฟที่มีกำแพงแถวนอน w1 ถึง w5 ที่ 6..10, 40
local function wallRow(more: any?): (any, any)
	local base = { n2 = NEXUS_5.n2, mine = { 20, 5, 10, 1, 0, 0 } }
	for index = 1, 5 do
		base[`w{index}`] = { 5 + index, 40, 17, 1, 0, 0 }
	end
	for id, record in more or {} do
		base[id] = record
	end
	local world = World.new()
	world:save(7, { Crystals = 1000, PlayerBuildings = base })
	local me = world:server():join({ UserId = 7, Name = "Me" })
	world:step(1)
	return me, world
end
local function wallsAt(me): string
	local places = {}
	for index = 1, 5 do
		local record = me:data().PlayerBuildings[`w{index}`]
		table.insert(places, `{record[1]},{record[2]}`)
	end
	return table.concat(places, " ")
end

test("walls: a selected row turns around the wall you tapped, and is upgraded at once", function()
	local me, world = wallRow({ tree = { 30, 40, 4, 1, 0, 0 }, blocked = { 7, 44, 17, 1, 0, 0 } })
	local controller = me:controller("BuildingController")
	local function arrows(): string
		local at = me:controller("GridController")
			:GetFootPrintStart(controller._moveIndicator:GetPivot().Position, 0, 0)
		return `{controller._moveIndicator.Parent.Name} {at}`
	end
	me:clickBuilding("w2")
	eq(arrows(), "w2 7", "the arrows stand around the wall you tapped")
	me:pressRow("Wall, level 1", "Select row")
	eq(arrows(), "w2 8", "and around the middle of the row")
	world:step(0.1)

	me:press("Turn", "BuildingPanel")
	world:step(1)
	eq(wallsAt(me), "7,39 7,40 7,41 7,42 7,43")
	ok(me:sees("Row of 5 walls"), "still selected")
	eq(arrows(), "w2 7")
	inSync(me)
	me:press("Turn", "BuildingPanel")
	world:step(1)
	eq(wallsAt(me), "8,40 7,40 6,40 5,40 4,40", "a second turn: the same line, the other way round")
	inSync(me)

	-- ไม่มีที่ให้หมุน: ไม่ส่งอะไรไป
	me:move("w2", 7, 46)
	world:step(1)
	eq(wallsAt(me), "8,46 7,46 6,46 5,46 4,46")
	local sent = me:record("C2S_UPDATE_BUILDING_POSITION")
	me:press("Turn", "BuildingPanel")
	ok(me:sees("There is no room to turn it here"), "the wall at 7,44 is in the way, and so is the edge")
	eq(#sent, 0)
	eq(controller._session, nil)

	me:press("Upgrade 5", "BuildingPanel")
	world:step(1)
	eq(me:data().Crystals, 850)
	eq(me:data().PlayerBuildings.w5[4], 2)
	eq(me:data().PlayerBuildings.blocked[4], 1, "only the row")
	ok(me:sees("Row of 5 walls", "Upgrade 5"), "ready for the next level")
	eq(arrows(), "w2 6", "with new arrows")
	inSync(me)

	-- ข้อความปลอม: หมุนได้เฉพาะกำแพง
	me:forge("C2S_UPDATE_BUILDING_POSITION", {
		BuildingId = "w2",
		Gridx = 20,
		Gridz = 30,
		Others = { "mine" },
		IsTurned = true,
	})
	world:step(1)
	ok(me:sees("You can't move it there"))
	eq(me:data().PlayerBuildings.mine[1], 20)
	eq(me:data().PlayerBuildings.w2[2], 46)
	inSync(me)
end)

test("walls: tap the grass and the new row goes there, as far as the money goes", function()
	local me, world = wallRow({ mine = nil, tower = { 30, 20, 3, 1, 0, 0 } })
	local controller = me:controller("BuildingController")
	local function newWalls(): string
		world:step(0.1) -- ปุ่มและแถบวาดใหม่ท้ายเฟรม
		local cells = {}
		for _, part in controller._session.Parts do
			table.insert(cells, `{controller._session.Gridx + part.X},{controller._session.Gridz + part.Z}`)
		end
		return table.concat(cells, " ")
	end
	local function wallCount(): number
		local total = 0
		for _, record in me:data().PlayerBuildings do
			total += if record[3] == 17 then 1 else 0
		end
		return total
	end
	me:give("Crystals", 75)
	me:press("BuildingShop")
	me:press("Defence", "Shop")
	me:press("Wall", "Shop")
	controller:_moveTo(10, 20)
	eq(newWalls(), "10,20")
	ok(me:sees("New wall", "Tap the grass where the row should end.", "10 Crystals"))
	me:tap(13, 21)
	eq(newWalls(), "10,20 11,20 12,20 13,20", "straight, along the longer way")
	ok(me:sees("4 new walls", "40 Crystals"))
	me:tap(9, 17)
	eq(newWalls(), "10,20 10,19 10,18 10,17")
	me:tap(10, 40)
	eq(newWalls(), "10,20 10,21 10,22 10,23 10,24 10,25 10,26", "75 Crystals pay for seven")
	ok(me:sees("You can build 7 more now"))
	me:tap(10, 20)
	eq(newWalls(), "10,20")

	-- ลากทั้งแถวไปทับของอื่น: วางไม่ได้
	me:tap(12, 20)
	controller:_moveTo(29, 20)
	eq(newWalls(), "29,20 30,20 31,20")
	eq(controller._session.CanPlace, false)
	me:press("ConfirmBnt")
	ok(me:sees("You can't build there"))
	eq(wallCount(), 5)
	controller:_moveTo(10, 20)
	me:press("ConfirmBnt")
	world:step(1)
	eq(wallCount(), 8)
	eq(me:data().Crystals, 45)
	eq(newWalls(), "13,20", "and the next one is ready where the row ended")
	me:tap(16, 20)
	me:press("CancelBnt")
	world:step(0.1)
	eq(controller._session, nil)
	eq(me:sees("new walls"), nil)
	eq(#me:controller("BuildingController")._BuildingFolder:GetChildren(), count(me:data().PlayerBuildings))
	inSync(me)

	-- ข้อความปลอม: เฉียงไม่ได้ และจบที่ชิ้นแรกที่วางไม่ได้
	local function forge(x: number, z: number, toX: number, toZ: number)
		me:forge("C2S_PLAYER_REQUEST_PLACE", { Gridx = x, Gridz = z, BuildingEnum = 17, ToX = toX, ToZ = toZ })
		world:step(1)
	end
	forge(20, 20, 24, 24)
	eq(wallCount(), 8)
	forge(28, 20, 65535, 20)
	eq(wallCount(), 10, "two, then the tower")
	forge(2, 1, 2, 0)
	eq(wallCount(), 12)
	eq(me:data().Crystals, 5)
	inSync(me)
end)

test("a second hut brings a third builder", function()
	local me, world = World.solo(RICH)
	ok(me:sees("2/2 Builders"))
	me:place("ArtificerHut", 2, 2)
	world:step(5)
	ok(me:sees("1/2 Builders"))
	world:step(10)
	ok(me:sees("3/3 Builders"))
	inSync(me)
end)

test("the admin reset redraws the whole screen", function()
	local me, world = World.solo(RICH)
	me:place("ArcaneTurret", 2, 2)
	world:step(20)
	ok(me:buildingModel("n5"))
	me.server:service("PlayerDataService"):ResetAllData(me.player)
	world:step(1)
	eq(me:data().Crystals, 500)
	for _, record in me:data().PlayerBuildings do
		ok(record[3] ~= 2, "the turret is gone")
	end
	inSync(me)
end)

test("buildings may touch", function()
	local me, world = World.solo(RICH)
	me:place("ArcaneTurret", 27, 20)
	me:place("ArcaneTurret", 23, 17)
	world:step(20)
	eq(count(me:data().PlayerBuildings), 6)
	inSync(me)
end)

test("move: saved, old cells freed, new cells blocked, forged moves refused", function()
	local me, world = World.solo(RICH)
	me:move("n4", 5, 5)
	world:step(1)
	eq(me:data().PlayerBuildings.n4[1], 5)
	forgePlace(me, 6, 6, 2)
	eq(count(me:data().PlayerBuildings), 4)
	me:place("ArcaneTurret", 26, 26)
	world:step(15)
	eq(count(me:data().PlayerBuildings), 5)
	forgeMove(me, "n4", 24, 21)
	forgeMove(me, "nope", 1, 1)
	inSync(me)
	me:move("n4", 6, 5)
	world:step(1)
	eq(me:data().PlayerBuildings.n4[1], 6, "may overlap its own old spot")
	inSync(me)
end)

test("moving a building under construction keeps the construction", function()
	local me, world = World.solo(RICH)
	me:place("ArcaneTurret", 2, 2)
	world:step(3)
	me:move("n5", 8, 2)
	world:step(20)
	eq(me:data().PlayerBuildings.n5[1], 8)
	eq(me:data().PlayerBuildings.n5[4], 1)
	inSync(me)
end)

test("moving and collecting do not undo each other", function()
	local me, world = World.solo(RICH)
	world:step(50)
	me:move("n4", 5, 5)
	world:step(1)
	me:clickBuilding("n4")
	world:step(1)
	eq(me:data().PlayerBuildings.n4[1], 5)
	ok(me:data().Crystals > 1040, "collected")
	local collectedAt = me:data().PlayerBuildings.n4[6]
	me:move("n4", 9, 9)
	world:step(1)
	eq(me:data().PlayerBuildings.n4[6], collectedAt)
	inSync(me)
end)

test("a wrong clock on the player's device does not matter", function()
	for _, skew in { -30, 30 } do
		local me, world = World.solo(RICH, { skew = skew, latency = 0.3 })
		me:place("ArcaneTurret", 2, 2)
		world:step(20)
		eq(me:data().PlayerBuildings.n5[4], 1, `skew {skew}`)
		inSync(me)
	end
end)

test("shop: the price turns red and the card does nothing when too poor", function()
	local me, world = World.solo(POOR)
	local red = me.side.h:require("ReplicatedStorage.Utils.Ui").COLORS.Missing
	local function isRed(tab: string, name: string): boolean
		if not me:window() then
			me:press("BuildingShop")
		end
		me:press(tab, "Shop")
		for _, label in me.gui:FindFirstChild(name, true):FindFirstChild("Strip", true):GetDescendants() do
			if label:IsA("TextLabel") and label.TextColor3 == red then
				return true
			end
		end
		return false
	end
	local controller = me:controller("BuildingController")
	ok(isRed("Resources", "CrystalMine"))
	me:press("CrystalMine", "Shop")
	eq(controller._session, nil)
	ok(me:sees("Not enough Aethers"))
	eq(isRed("Defence", "ArcaneTurret"), false)
	me:press("ArcaneTurret", "Shop")
	ok(controller._session, "placing a turret")
	eq(me:window(), nil, "the window is out of the way")
	controller:_stopPlacement()
	me:place("ArcaneTurret", 2, 2)
	world:step(1)
	ok(isRed("Defence", "ArcaneTurret"))
	me:give("Crystals", 150)
	eq(isRed("Defence", "ArcaneTurret"), false)
end)

-- ── ฐานระหว่าง raid ──────────────────────────────────────────────
local function look(me, buildingId: string): string
	local model = me:buildingModel(buildingId)
	local height = model:GetPivot().Position.Y
	if not model:IsDescendantOf(me.map) or height > 400 then
		return "hidden"
	end
	return if height < -100 then "underground" else "home"
end

local function allBuildings(me, expected: string): number
	local total = 0
	for id in me:controller("BuildingStore"):GetBuildings() do
		total += 1
		eq(look(me, id), expected, id)
	end
	me.world:check()
	return total
end

local function raider()
	return World.solo({ Crystals = 5000, Aethers = 5000, Troops = World.army(30) })
end

local function giveUp(me)
	me:giveUp()
	me.world:step(3)
end

test("the base hides for a raid and comes back, twice in a row", function()
	local me = raider()
	allBuildings(me, "home")
	for _ = 1, 2 do
		me:search()
		allBuildings(me, "hidden")
		me:deploy(1, 2, 40)
		me.world:step(0.2)
		allBuildings(me, "hidden")
		giveUp(me)
		allBuildings(me, "home")
	end
end)

test("a building that finishes during the raid is there at home", function()
	local me, world = raider()
	me:place("ArcaneTurret", 5, 5)
	world:step(1)
	me:search()
	me:deploy(1, 2, 40)
	eq(me:data().PlayerBuildings.n5[4], 0, "not finished yet")
	world:step(12)
	eq(me:data().PlayerBuildings.n5[4], 1, "finished during the raid")
	allBuildings(me, "hidden")
	giveUp(me)
	allBuildings(me, "home")
	inSync(me)
end)

test("dragging a building, or placing one, when the raid starts", function()
	local me = raider()
	me:controller("BuildingController"):MoveBuilding("n4")
	me:search()
	allBuildings(me, "hidden")
	giveUp(me)
	allBuildings(me, "home")
	inSync(me)

	me = raider()
	me:controller("BuildingController"):_startPlacement("CrystalMine")
	me:search()
	allBuildings(me, "hidden")
	giveUp(me)
	allBuildings(me, "home")
	me:controller("BuildingController"):_stopPlacement()
	inSync(me)
end)

test("every base is taken: newcomers wait in line for the next free one", function()
	local world = World.new()
	local server = world:server({ zones = 1 })
	local first = server:join({ UserId = 1, Name = "First" })
	local second = server:join({ UserId = 2, Name = "Second" })
	ok(second:sees("Every base here is taken"))
	ok(world:warned("maximum players to 1"), "tells the owner of the game how to avoid this")
	local quitter = server:join({ UserId = 3, Name = "Quitter" })
	local third = server:join({ UserId = 4, Name = "Third" })
	ok(first:buildingModel("n2"))
	eq(second:buildingModel("n2"), nil)

	server:leave(quitter)
	server:leave(first)
	world:step(2)
	ok(second:buildingModel("n2"), "first in line")
	eq(third:buildingModel("n2"), nil)
	server:leave(second)
	world:step(2)
	ok(third:buildingModel("n2"), "the one who left the line does not block it")
	inSync(third)
end)

test("asking for a base again does not take a second one", function()
	local world = World.new()
	local server = world:server({ zones = 2 })
	local me = server:join({ UserId = 1, Name = "Me" })
	me:forge("C2S_CLIENT_READY")
	me:forge("C2S_CLIENT_READY")
	local friend = server:join({ UserId = 2, Name = "Friend" })
	ok(friend:buildingModel("n2"))
	inSync(me)
	inSync(friend)
end)

test("shop: a tab shows only its buildings, and nothing that is not for sale is listed", function()
	local me = World.solo({ Crystals = 1000, Aethers = 1000 })
	local function cards(tab: string): string
		me:press(tab, "Shop")
		local names = {}
		for _, button in me:buttons(me:window()) do
			if button:FindFirstChild("Strip", true) then
				table.insert(names, button.Name)
			end
		end
		return table.concat(names, " ")
	end
	me:press("Army", "Menu")
	me:press("BuildingShop")
	eq(me:sees("Army space"), nil, "one window at a time")
	eq(me:read(me:window():FindFirstChild("Traps", true)), "Traps", "all need a level 2 Nexus, so no red badge")
	eq(cards("Traps"), "BombTrap SkyMine SpringTrap")
	eq(
		cards("Defence"),
		"ArcaneTurret Wall ArcherTower Mortar SkyBallista StormSpire MageTower EagleArtillery EmberSpire WindHorn",
		"what can be built now comes first"
	)
	ok(me:sees("Defence 2"), "turret and wall")
	eq(cards("Decorations"), "ChristmasGlobe NewYearClock LunarDragon SongkranElephant HalloweenPumpkin KrathongPond")
	eq(me:sees("Decorations 6"), nil, "a decoration does not help the base, so no badge")
	me.world:check()
end)

test("a decoration: bought at once without a builder, can be moved, and raiders never meet it", function()
	local me, world = World.solo({ Crystals = 1000 })
	me:place("LunarDragon", 5, 5)
	world:step(1)
	local dragon = "n5" -- ฐานตั้งต้นมีสี่หลัง
	eq(me:data().Crystals, 500)
	eq(me:data().PlayerBuildings[dragon][4], 1, "ready at once")
	me:clickBuilding(dragon)
	me:press("Info", "BuildingPanel")
	ok(me:sees("Brings luck in the Lunar New Year"))
	eq(me:sees("highest level"), nil, "it has no levels")
	eq(me:sees("Level: 1"), nil)
	me:move(dragon, 35, 35)
	world:step(1)
	eq(me:data().PlayerBuildings[dragon][1], 35)

	me:forge("C2S_BUILDING_ACTION", { BuildingId = dragon, Action = "Clear" })
	me:forge("C2S_BUILDING_ACTION", { BuildingId = dragon, Action = "Upgrade" })
	eq(me:data().PlayerBuildings[dragon][4], 1)
	eq(me:data().Crystals, 500)

	local stats = me.side.h:require("ReplicatedStorage.Shared.BaseStats")
	local raided = stats.AsRaided(me:data().PlayerBuildings, world:time())
	ok(raided.n1 and not raided[dragon])
	inSync(me)
end)

test("no numbers on the screen until the save is loaded", function()
	local me, world = World.solo({}, { latency = 0.5, settle = 0 })
	eq(#me:texts(), 0, table.concat(me:texts(), " | "))
	world:step(5)
	ok(me:sees("0/50 XP"))
	ok(me:sees("2/2 Builders"))
	world:check()
end)

test(
	"only our own screens: the ones from Studio are gone, also after a respawn; Roblox's list and chat are closed",
	function()
		local me = World.solo()
		eq(me:sees("old "), nil)
		me:respawn()
		eq(me:sees("old "), nil)
		eq(me.coreGui.PlayerList, false)
		eq(me.coreGui.ChatActive, false, "the chat would cover the name and the level")
		me:press("RaidButton")
		ok(me:sees("Your Army"), "no troops yet: the training window opens")
		me.world:check()
	end
)

process.exit(testkit.run())
