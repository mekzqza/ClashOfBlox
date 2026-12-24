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

-- ── ที่บ้าน ──────────────────────────────────────────────────────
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
