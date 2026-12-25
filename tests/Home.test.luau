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

-- ตึกที่เป็นต้นไม้หรือหิน
local function obstacles(me): { string }
	local config = me.side.h:require("ReplicatedStorage.Shared.BuildingConfig")
	local ids = {}
	for id, record in me:data().PlayerBuildings do
		if config:GetCategoryByEnum(record[3]) == "Obstacle" then
			table.insert(ids, id)
		end
	end
	return ids
end

test("new player gets the starting base, money, and some trees to clear", function()
	local world = World.new()
	local me = world:server():join({ UserId = 7, Name = "Me" })
	eq(me:data().Crystals, 500)
	eq(me:data().Aethers, 500)
	world:step(2)
	local ids = obstacles(me)
	ok(#ids >= 5 and #ids <= 10, `{#ids} obstacles`)
	eq(count(me:data().PlayerBuildings), 4 + #ids)
	inSync(me)

	me:give("Experience", 48)
	me:clickBuilding(ids[1])
	ok(me:sees("Clear it for XP"))
	me:pressRow("Clear it for XP", "Clear")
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
	local bill = me.gui.BuildingData
	local function shows(text: string)
		eq(bill.MainFrame.BuildingLevel.Text, text)
		ok(bill.Adornee:IsDescendantOf(me:buildingModel("n5")), "the label hangs on the model that is there now")
	end
	me:place("ArcaneTurret", 2, 2)
	world:step(1)
	me:clickBuilding("n5")
	shows("Under construction")
	world:step(12)
	shows("Level: 1")
	me:pressRow("Arcane Turret, level 1", "Upgrade")
	world:step(45)
	shows("Level: 2")

	me:clickBuilding("tree")
	ok(bill.MainFrame.Visible)
	me:pressRow("Clear it for XP", "Clear")
	world:step(1)
	eq(bill.MainFrame.Visible, false)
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
	ok(me:sees("2 / 2"), "HUD shows both builders busy")
	world:step(6)
	eq(busy(), 1)
	me:place("ArcaneTurret", 10, 2)
	world:step(30)
	eq(busy(), 0)
	eq(count(me:data().PlayerBuildings), 7)
	ok(me:sees("0 / 2"))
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
	ok(me:data().Crystals >= 1580 and me:data().Crystals < 1590, "the other 80 were still there")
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
	ok(me:sees("1 > 2 per second"))
	me:pressRow("Crystal Mine, level 1", "Upgrade: 380 Aethers")
	world:step(1)
	eq(me:data().Aethers, 620)
	ok(me:sees("Crystal Mine: level 2 ready in"))
	ok(me:sees("1 / 2"), "a builder is busy")
	eq(me:data().PlayerBuildings.n4[4], 1)
	me:pressRow("level 2 ready", "Finish now")
	world:step(1)
	eq(me:data().PlayerBuildings.n4[4], 1, "no gems")
	world:step(41)
	eq(me:data().PlayerBuildings.n4[4], 2)
	inSync(me)

	me:give("Aethers", 5000)
	me:give("Gems", 10)
	me:pressRow("Crystal Mine, level 2", "Upgrade")
	world:step(1)
	me:pressRow("level 3 ready", "Finish now: 3 Gems")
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
	ok(me:sees("Arcane Turret 1/1"))
	me:press("MainButton", "ArcaneTurret")
	eq(me:controller("BuildingController")._session, nil)
	ok(me:sees("You need a level 2 Nexus first"))
	ok(me:sees("Summon Altar 0/1"), "a card was made for a building Studio has none for")
	me:clickBuilding("n2")
	me:pressRow("Nexus, level 1", "Upgrade: 1,000 Crystals")
	world:step(125)
	eq(me:data().PlayerBuildings.n2[4], 2)
	ok(me:sees("Arcane Turret 1/2"))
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
	eq(me:pressRow("Wall, level 1", "Upgrade").Text, "Upgrade: 30 Crystals", "no build time")
	world:step(1)
	eq(me:data().PlayerBuildings.w1[4], 2)
	eq(me:data().Crystals, 75)
	me:clickBuilding("w2")
	me:pressRow("Wall, level 1", "All of this level")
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
	me:forge("C2S_BUILDING_ACTION", { BuildingId = "n4", Action = "UpgradeAll" })
	world:step(1)
	eq(me:data().PlayerBuildings.n4[5], 0, "only for things that finish at once")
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
	eq(me:sees("Move row"), nil, "it stands alone")
	me:clickBuilding("w3")
	me:pressRow("Wall, level 1", "Move row")
	ok(me:sees("Hold the row"))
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
	eq(frames(), 0)
	eq(row(), "7,40 8,40 9,40 10,40 11,40")

	me:clickBuilding("w1")
	me:pressRow("Wall, level 1", "Move row")
	me:clickBuilding("short")
	eq(frames(), 0, "another building: the row is let go")
	me:move("w1", 7, 30)
	world:step(1)
	eq(row(), "7,30 8,40 9,40 10,40 11,40", "one wall again")

	forgeMove(me, "nothing", 30, 30, { "w1" })
	world:step(1)
	eq(row(), "7,30 8,40 9,40 10,40 11,40")
end)

test("a second hut brings a third builder", function()
	local me, world = World.solo(RICH)
	ok(me:sees("0 / 2"))
	me:place("ArtificerHut", 2, 2)
	world:step(5)
	ok(me:sees("1 / 2"))
	world:step(10)
	ok(me:sees("0 / 3"))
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
	local red, white = roblox.Color3.fromRGB(255, 80, 80), roblox.Color3.new(1, 1, 1)
	me:press("BuildingShop")
	local cards = me.gui:FindFirstChild("BuildingContrainer", true)
	local function price(name)
		return cards[name].DetailFrame.CostFrame.Cost.TextColor3
	end
	eq(price("ArcaneTurret"), white)
	eq(price("CrystalMine"), red)
	local controller = me:controller("BuildingController")
	me:press("MainButton", "CrystalMine")
	eq(controller._session, nil)
	me:press("MainButton", "ArcaneTurret")
	ok(controller._session, "placing a turret")
	controller:_stopPlacement()
	me:place("ArcaneTurret", 2, 2)
	world:step(1)
	eq(price("ArcaneTurret"), red)
	me:give("Crystals", 150)
	eq(price("ArcaneTurret"), white)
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
	me:press("Btn", "GiveUpframe")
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
	local cards = me.gui:FindFirstChild("BuildingContrainer", true)
	local function shown()
		local names = {}
		for _, card in cards:GetChildren() do
			if card:IsA("Frame") and card.Visible then
				table.insert(names, card.Name)
			end
		end
		table.sort(names)
		return table.concat(names, " ")
	end
	local all = shown()
	eq(all:find("Mushroom"), nil)
	eq(select(2, all:gsub("ArtificerHut", "")), 1, "the card that Studio has twice")

	me:press("Army", "Menu")
	me:press("BuildingShop")
	eq(me:sees("Army space"), nil, "the window makes room for the shop")
	ok(me.gui.Shop.DisplayOrder > me.gui.Menu.DisplayOrder, "the menu must not cover the shop")
	local tabs = me.gui:FindFirstChild("Category Frame", true)
	me:press("Trap", "Category Frame")
	eq(shown(), "BombTrap SkyMine SpringTrap")
	eq(tabs.Trap.Frame.Visible, false, "traps need a level 2 Nexus")
	me:press("Defrens", "Category Frame")
	eq(
		shown(),
		"ArcaneTurret ArcherTower EagleArtillery EmberSpire MageTower Mortar SkyBallista StormSpire Wall WindHorn"
	)
	eq(tabs.Defrens.Frame.TextLabel.Text, "2", "turret and wall")
	me:press("Defrens", "Category Frame")
	eq(shown(), all, "pressing it again shows everything")

	-- หมวดที่ไม่มีปุ่มใน Studio: ห้าปุ่มต้องอยู่แถวเดียวกัน
	eq(tabs.Decoration.Text, "Decorations")
	local grid = tabs.UIGridLayout
	ok(5 * grid.CellSize.X.Scale + 4 * grid.CellPadding.X.Scale <= 0.95, "five tabs fit in one row")
	me:press("Decoration", "Category Frame")
	eq(shown(), "ChristmasGlobe HalloweenPumpkin KrathongPond LunarDragon NewYearClock SongkranElephant")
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

test("the sample numbers from Studio stay hidden until the save is loaded", function()
	local me, world = World.solo({}, { latency = 0.5, settle = 0 })
	local bars = me.gui.MainDisPlay.MainFrame
	eq(bars.Visible, false)
	world:step(5)
	eq(bars.Visible, true)
	eq(bars.BuilderHutSlotFrame.Frame.Value.Text, "0 / 2", "the real numbers")
	world:check()
end)

test("the raid button replaces the one without a picture, and the name is not under Roblox's buttons", function()
	local me = World.solo()
	local gui = me.gui
	eq(gui.MainInPut.MainFrame.Test_Raid.Visible, false)
	eq(gui.MainInPut.MainFrame.BuildingShop.Visible, true)
	me:press("RaidButton")
	ok(me:sees("Your Army"), "no troops yet: the training window opens")
	eq(gui.MainDisPlay.MainFrame.ProfileFrame.Position.Y.Offset, 14, "the name started at -8 and must be at 6")
	me.world:check()
end)

process.exit(testkit.run())
