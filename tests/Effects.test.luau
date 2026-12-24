--!nonstrict
--[[
	ภาพและเสียงที่ไม่มีผลต่อกติกา: หลอดเลือด ซาก ท่าเดิน เสียง
		lune run tests/Effects.test.luau
]]
local fs = require("@lune/fs")
local process = require("@lune/process")
local testkit = require("./testkit")
local World = require("./world")
local test, eq, ok = testkit.test, testkit.eq, testkit.ok

local GOBLIN, BARBARIAN, ZOMBIE, HEALING = 1, 2, 3, 9
local TURRET, MINE = 2, 10
local TOWER, TREE, WALL, MORTAR, TRAP = 3, 4, 17, 18, 20
local CELL = 4

-- ออกไปเจอฐานนี้พร้อมกองทัพนี้
local function raider(buildings, troops)
	local world = World.new()
	world:rival(8, { PlayerBuildings = buildings })
	world:save(7, { Troops = troops })
	local me = world:server():join({ UserId = 7, Name = "Me" })
	me.battle = me:controller("BattleController")
	me:search()
	return me, world
end

local function building(me, buildingId: string)
	for _, state in me.battle._state.Buildings do
		if state.BuildingId == buildingId then
			return state
		end
	end
	return error(`no {buildingId}`)
end

local function healthBars(me)
	local bars = {}
	for _, child in me.battle._BattleFolder:GetChildren() do
		if child.Name == "Health" then
			table.insert(bars, child)
		end
	end
	return bars
end

local function waitUntil(world, isDone: () -> boolean)
	for _ = 1, 1200 do
		if isDone() then
			return
		end
		world:step(0.1)
	end
	error("it never happened", 2)
end

-- เขตที่ Zones วาดไว้ในโฟลเดอร์นี้ อ่านจากที่ที่แผ่นพื้นอยู่จริง: ช่องที่คลุม และขอบเขตยาวรวมกี่ช่อง
local function drawnZone(me, folder)
	local corner = me:controller("GridController"):GridCoordsToWorld(0, 0, 0, 0)
	local cells, border = {}, 0
	for _, piece in folder:GetChildren() do
		local size = piece.Size
		local from = piece.Position - size / 2 - corner
		ok(from.Y > 0.32 and from.Y + size.Y < 0.5, "on the grass, under the plates of the buildings")
		if piece:FindFirstChildOfClass("Texture") then
			for x = from.X // CELL, (from.X + size.X) // CELL - 1 do
				for z = from.Z // CELL, (from.Z + size.Z) // CELL - 1 do
					ok(not cells[x * 100 + z], `{x},{z} is covered twice`)
					cells[x * 100 + z] = true
				end
			end
		else
			border += (math.max(size.X, size.Z) - math.min(size.X, size.Z)) / CELL
		end
	end
	return cells, border
end

-- ขอบของกลุ่มช่องยาวกี่ช่อง
local function borderOf(cells): number
	local border = 0
	for key in cells do
		for _, step in { 100, -100, 1, -1 } do
			border += if cells[key + step] then 0 else 1
		end
	end
	return border
end

local function near(actual: number, expected: number, message: string?)
	ok(math.abs(actual - expected) < 0.01, `{message or ""} {actual}, expected {expected}`)
end

-- เสียงที่ได้ยินหลังวินาทีที่ since
local function heard(me, name: string, since: number?): number
	local count = 0
	for _, sound in me.sounds do
		if sound.Name == name and sound.At >= (since or 0) then
			count += 1
		end
	end
	return count
end

-- ── การรบ ────────────────────────────────────────────────────────
test(
	"หลอดเลือดของตึก: ขึ้นเมื่อโดนตี ลดตามเลือดจริง หายไปเมื่อพัง เหลือซาก",
	function()
		local me, world =
			raider({ mine = { 20, 20, MINE, 1, 0, 0 }, far = { 40, 40, MINE, 1, 0, 0 } }, World.army(0, 3))
		eq(#healthBars(me), 0, "nothing is hurt yet")
		me:deploy(BARBARIAN, 15, 21)
		local model = me.battle._buildingModels.mine
		waitUntil(world, function()
			return building(me, "mine").Hp < building(me, "mine").MaxHp
		end)
		local bars, state = healthBars(me), building(me, "mine")
		eq(#bars, 1, "only the one that was hit")
		ok(bars[1].Adornee:IsDescendantOf(model), "above that building")
		local shown = bars[1]:FindFirstChild("Fill", true).Size.X.Scale
		ok(math.abs(shown - state.Hp / state.MaxHp) < 0.001, `{shown}`)

		waitUntil(world, function()
			return state.Hp <= 0
		end)
		world:step(2)
		eq(#healthBars(me), 0)
		eq(me.battle._buildingModels.mine, nil)
		local rubble = 0
		for _, child in me.battle._BattleFolder:GetChildren() do
			rubble += if child:IsA("Part") then 1 else 0
		end
		eq(rubble, 1, "the flying pieces are gone, the rubble stays")
		world:check()
	end
)

test(
	"หลอดเลือดของทหาร: ขึ้นเมื่อโดนยิง หายไปพร้อมตัว",
	function()
		local me, world = raider({ a = { 20, 20, TURRET, 1, 0, 0 }, far = { 45, 45, MINE, 1, 0, 0 } }, World.army(3))
		me:deploy(GOBLIN, 14, 20)
		local unit = me.battle._state.Units[1]
		waitUntil(world, function()
			return unit.Hp < unit.MaxHp
		end)
		local bars = healthBars(me)
		eq(#bars, 1)
		ok(bars[1].Adornee:IsDescendantOf(me.battle._unitModels[unit.UnitId]))
		waitUntil(world, function()
			return unit.state == 4
		end)
		world:step(0.2)
		eq(#healthBars(me), 0)
		eq(heard(me, "Died"), 1)
		world:check()
	end
)

test(
	"ออกจาก raid แล้วไม่มีอะไรค้างบนฐานตัวเอง แม้เวทมนตร์ยังไม่หมดเวลา",
	function()
		local troops = World.army(3)
		table.insert(troops, { UnitEnum = HEALING, DoneAt = 0 })
		local me, world = raider({ mine = { 20, 20, MINE, 1, 0, 0 } }, troops)
		me:deploy(GOBLIN, 14, 20)
		me:deploy(HEALING, 20, 20)
		world:step(1)
		ok(#me.battle._BattleFolder:GetChildren() > 2)
		me:press("Btn", "GiveUpframe")
		eq(#me.battle._BattleFolder:GetChildren(), 0)
		world:step(15)
		eq(#me.battle._BattleFolder:GetChildren(), 0)
		world:check()
	end
)

test(
	"ยืนตีตึกที่อยู่เฉียงๆ แล้วหันหน้าเข้าหาตึก ไม่ใช่ทางที่เดินมา",
	function()
		local me, world = raider({ mine = { 20, 20, MINE, 1, 0, 0 } }, World.army(0, 1))
		me:deploy(BARBARIAN, 15, 22)
		local unit = me.battle._state.Units[1]
		local model = me.battle._unitModels[unit.UnitId]
		waitUntil(world, function()
			return unit.state == 2 and model:GetPivot().LookVector.X > 0.99
		end)
		waitUntil(world, function()
			return unit.state == 3
		end)
		world:step(2)
		local center = me.battle:_buildingCenterWorld("mine")
		local toTarget = center - me.battle:GridCoordsToWorld(unit.Position.GridX, unit.Position.GridZ, 1, 1)
		ok(math.abs(toTarget.Z) > 1, "the target is off to the side")
		local wanted = toTarget.Unit
		local look = model:GetPivot().LookVector
		ok((look - wanted).Magnitude < 0.05, `looks {look}, target is at {wanted}`)
		world:check()
	end
)

test(
	"เดินแล้วกระโดดทีละก้าว เฉพาะทหารที่ยังไม่มีอนิเมชันเดิน",
	function()
		local rises = {}
		for index, unitEnum in { GOBLIN, ZOMBIE } do -- Zombie มี id ท่าเดินแล้ว
			local troops = {}
			for _ = 1, 3 do
				table.insert(troops, { UnitEnum = unitEnum, DoneAt = 0 })
			end
			local me, world = raider({ mine = { 40, 40, MINE, 1, 0, 0 } }, troops)
			me:deploy(unitEnum, 5, 5)
			local model = me.battle._unitModels[me.battle._state.Units[1].UnitId]
			local low, high = math.huge, -math.huge
			for _ = 1, 60 do
				world:step(1 / 30)
				local y = model:GetPivot().Position.Y
				low, high = math.min(low, y), math.max(high, y)
			end
			rises[index] = high - low
			world:check()
		end
		ok(rises[1] > 0.8 and rises[1] <= 1, `goblin hops {rises[1]}`)
		eq(rises[2], 0, "the zombie has its own animation")
	end
)

test(
	"เสียงการรบ: วาง ตี พัง ชนะ และเสียงเดียวกันไม่รัวเกินไป",
	function()
		local me, world = raider({ a = { 20, 20, TURRET, 1, 0, 0 }, b = { 25, 25, MINE, 1, 0, 0 } }, World.army(20, 10))
		local since = world.now
		for z = 10, 29 do
			me:deploy(GOBLIN, 12, z)
		end
		for z = 10, 19 do
			me:deploy(BARBARIAN, 11, z)
		end
		waitUntil(world, function()
			return not me.battle:IsAway()
		end)
		for _, name in { "Deploy", "Hit", "Shot", "Collapse", "Win" } do
			ok(heard(me, name, since) > 0, name)
		end
		eq(heard(me, "Lose"), 0)
		local last = {}
		for _, sound in me.sounds do
			ok(sound.At - (last[sound.Name] or -1) >= 0.0799, `{sound.Name} at {sound.At}`)
			last[sound.Name] = sound.At
		end
		world:check()
	end
)

test(
	"ยอมแพ้: ไม่มีดาว = เสียงแพ้, ยังไม่ได้วางทหาร = เงียบ",
	function()
		local base = { mine = { 20, 20, MINE, 1, 0, 0 } }
		local me, world = raider(base, World.army(3))
		me:press("Btn", "GiveUpframe")
		world:step(1)
		eq(heard(me, "Win") + heard(me, "Lose"), 0)

		me, world = raider(base, World.army(3))
		me:deploy(GOBLIN, 5, 5)
		me:press("Btn", "GiveUpframe")
		eq(heard(me, "Lose"), 1)
		world:check()
	end
)

test(
	"พื้นแดง = ทุกช่องที่วางทหารไม่ได้ ตลอดการรบ และไม่บอกใบ้กับดัก",
	function()
		local troops = World.army(0, 6)
		table.insert(troops, { UnitEnum = HEALING, DoneAt = 0 })
		local me, world = raider({
			mine = { 20, 20, MINE, 1, 0, 0 },
			wall = { 30, 30, WALL, 1, 0, 0 },
			corner = { 0, 0, MINE, 1, 0, 0 },
			trap = { 40, 10, TRAP, 1, 0, 0 },
		}, troops)
		local folder = me.battle._BattleFolder.NoDrop
		local function check(): number
			local cells, border = drawnZone(me, folder)
			local count = 0
			for x = -2, 52 do
				for z = -2, 52 do
					local isClosed = x >= 0 and z >= 0 and x <= 50 and z <= 50 and not me.battle:CanDeploy(x, z, GOBLIN)
					eq(cells[x * 100 + z] == true, isClosed, `{x},{z}`)
					count += if isClosed then 1 else 0
				end
			end
			near(border, borderOf(cells), "the line goes all the way around")
			return count
		end
		eq(check(), 7 * 7 + 5 * 5 + 5 * 5)
		local kept = folder:FindFirstChild("28,28,5,1")
		ok(kept, "the first strip around the wall")

		me:deploy(BARBARIAN, 20, 20)
		eq(kept.Transparency < 1, true, "a wrong tap lights it up")
		me:deploy(BARBARIAN, 17, 20)
		me:deploy(BARBARIAN, 17, 21)
		waitUntil(world, function()
			return not me.battle._buildingModels.mine
		end)
		eq(check(), 5 * 5 + 5 * 5, "smaller at once when a building falls")
		eq(kept.Parent, folder, "what did not change was not drawn again")
		for z = 20, 23 do
			me:deploy(BARBARIAN, 10, z)
		end
		me:deploy(HEALING, 10, 20)
		world:step(0.2)
		eq(#folder:GetChildren(), 0, "nothing left to drop")
		me:press("Btn", "GiveUpframe")
		world:check()
	end
)

-- ── ที่บ้าน ──────────────────────────────────────────────────────
test(
	"เส้นขาวที่บ้าน = เขตที่คนบุกวางทหารไม่ได้ ตามตึกไปทุกครั้งที่ฐานเปลี่ยน",
	function()
		local world = World.new()
		world:rival(8, { PlayerBuildings = { mine = { 40, 40, MINE, 1, 0, 0 } } })
		world:save(7, {
			Crystals = 1000,
			Troops = World.army(3),
			PlayerBuildings = {
				n2 = { 23, 20, 1, 5, 0, 0 },
				tree = { 5, 40, TREE, 1, 0, 0 },
				trap = { 40, 5, TRAP, 1, 0, 0 },
				a = { 10, 40, WALL, 1, 0, 0 },
				b = { 11, 40, WALL, 1, 0, 0 },
			},
		})
		local me = world:server():join({ UserId = 7, Name = "Me" })
		world:step(1)
		local folder = me:controller("GridController"):GetPlayerFolder().BaseOutline
		-- คิดเขตเองจากเซฟ ไม่ถามโค้ดที่กำลังทดสอบ
		local function check()
			local config = me.side.h:require("ReplicatedStorage.Shared.BuildingConfig")
			local cells = {}
			for id, record in me:data().PlayerBuildings do
				local category = config:GetCategoryByEnum(record[3])
				local size = config:GetBuildingDimensionByEnum(record[3]).Length
				if category ~= "Obstacle" and category ~= "Trap" then
					for x = math.max(record[1] - 2, 0), math.min(record[1] + size + 1, 50) do
						for z = math.max(record[2] - 2, 0), math.min(record[2] + size + 1, 50) do
							cells[x * 100 + z] = true
						end
					end
				end
			end
			local covered, border = drawnZone(me, folder)
			eq(next(covered), nil, "a line, not a floor")
			near(border, borderOf(cells))
		end
		check()
		me:move("b", 0, 49)
		world:step(1)
		check()
		me:place("Mortar", 30, 5)
		world:step(1)
		check()

		me:search()
		eq(folder.Parent, nil, "away from home")
		me:press("Btn", "GiveUpframe")
		check()
		eq(folder.Parent, me:controller("GridController"):GetPlayerFolder())
		world:check()
	end
)

test(
	"วงระยะยิง: ขึ้นกับตึกที่เลือกหรือกำลังวาง กว้างเท่าที่ยิงถึงจริง",
	function()
		local me, world = World.solo({
			Crystals = 5000,
			PlayerBuildings = {
				n2 = { 23, 20, 1, 5, 0, 0 },
				tower = { 5, 5, TOWER, 1, 0, 0 },
				mortar = { 5, 40, MORTAR, 1, 0, 0 },
				mine = { 40, 5, MINE, 1, 0, 0 },
			},
		})
		-- รัศมี (ช่อง) ของเส้นรอบวงทุกวงบนจอ จากวงนอกสุด
		local function rings(): string
			local radii = {}
			for _, disc in me:controller("GridController"):GetPlayerFolder():GetDescendants() do
				if disc:IsA("CylinderHandleAdornment") and disc.InnerRadius > 0 then
					table.insert(radii, disc.Radius / CELL)
				end
			end
			table.sort(radii, function(a, b)
				return a > b
			end)
			return table.concat(radii, " ")
		end
		eq(rings(), "")
		me:clickBuilding("tower")
		eq(rings(), "9.5", "8 cells from the edge of a building of 3")
		me:clickBuilding("mortar")
		eq(rings(), "12.5 3.5", "and too close is out of reach")
		me:clickBuilding("mine")
		eq(rings(), "", "a mine does not shoot")

		me:clickBuilding("tower")
		me:pressRow("Archer Tower, level 1", "Upgrade")
		world:step(1)
		eq(rings(), "9.5", "still there after the model was replaced")

		me:controller("BuildingController"):_startPlacement("ArcaneTurret")
		eq(rings(), "9.5 6.5")
		me:clickBuilding("fake_building_id_for_preview")
		eq(rings(), "6.5", "the one being placed keeps its own")
		me:clickBuilding("mine")
		eq(rings(), "6.5")
		me:controller("BuildingController"):_stopPlacement()
		eq(rings(), "")
		world:check()
	end
)

test(
	"ฐานของเรา: โหลดเสร็จเงียบๆ วางตึก สร้างเสร็จ และเก็บของ มีเสียง",
	function()
		local me, world = World.solo({ Crystals = 1000 })
		for _, name in { "Place", "Done", "Collect", "Collapse" } do
			eq(heard(me, name), 0, name)
		end
		me:place("AetherSiphon", 5, 5)
		world:step(1)
		eq(heard(me, "Place"), 1)
		eq(heard(me, "Done"), 0)
		waitUntil(world, function()
			local mine = me:data().PlayerBuildings.n5
			return mine[4] == 1
		end)
		world:step(1)
		eq(heard(me, "Done"), 1)
		world:step(120)
		eq(heard(me, "Collect"), 0)
		me:clickBuilding("n5")
		world:step(1)
		eq(heard(me, "Collect"), 1)
		me:move("n5", 5, 9)
		world:step(1)
		eq(heard(me, "Place"), 2)
		world:check()
	end
)

test(
	"ตึกที่สร้างเสร็จระหว่าง raid ไม่ส่งเสียงกลางสนามรบ",
	function()
		local world = World.new()
		world:rival(8, { PlayerBuildings = { mine = { 40, 40, MINE, 1, 0, 0 } } })
		world:save(7, {
			Troops = World.army(3),
			PlayerBuildings = { new = { 5, 5, MINE, 1, world:time() + 8, 0 } },
		})
		local me = world:server():join({ UserId = 7, Name = "Me" })
		me:search()
		world:step(15)
		eq(me:data().PlayerBuildings.new[4], 2, "it was finished")
		eq(heard(me, "Done"), 0)
		world:check()
	end
)

test(
	"ปุ่มทุกปุ่มมีเสียงคลิก ทั้งของ Studio และที่สร้างด้วยโค้ด; ข้อความจาก server มีเสียงเตือน",
	function()
		local me, world = World.solo({ Crystals = 0 })
		me:press("BuildingShop")
		eq(heard(me, "Click"), 1)
		world:step(1)
		me:press("Army")
		eq(heard(me, "Click"), 2)
		eq(heard(me, "Notice"), 0)
		me:forge("C2S_BUILDING_ACTION", { BuildingId = "n1", Action = "Upgrade" })
		world:step(0.5)
		eq(heard(me, "Notice"), 1)
		world:check()
	end
)

-- ── รายการเสียง ──────────────────────────────────────────────────
test(
	"ทุกเสียงที่โค้ดเรียกมีอยู่ในรายการ และทุกเสียงในรายการถูกใช้",
	function()
		local listed, used = {}, {}
		for name in fs.readFile("src/ReplicatedStorage/Utils/Sounds.luau"):gmatch("\n\t(%w+) = { Id") do
			listed[name] = true
		end
		local function scan(folder: string)
			for _, entry in fs.readDir(folder) do
				local path = `{folder}/{entry}`
				if fs.isDir(path) then
					if entry ~= "Packages" and entry ~= "Secrets" then
						scan(path)
					end
				elseif path:match("%.luau$") and not path:match("Sounds%.luau$") then
					for call in fs.readFile(path):gmatch("Sounds%.play(%b())") do
						for name in call:gmatch('"(%w+)"') do
							used[name] = true
						end
					end
				end
			end
		end
		scan("src")
		ok(next(used), "found the calls")
		for name in used do
			ok(listed[name], `{name} is not in Sounds.luau`)
		end
		for name in listed do
			ok(used[name], `{name} is never played`)
		end
	end
)

process.exit(testkit.run())
