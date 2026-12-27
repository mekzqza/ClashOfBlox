--!nonstrict
--[[
	ภาพและเสียงที่ไม่มีผลต่อกติกา: หลอดเลือด ซาก ท่าเดิน เสียง
		lune run tests/Effects.test.luau
]]
local fs = require("@lune/fs")
local process = require("@lune/process")
local roblox = require("@lune/roblox")
local testkit = require("./testkit")
local World = require("./world")
local test, eq, ok = testkit.test, testkit.eq, testkit.ok
local CFrame, Vector3 = roblox.CFrame, roblox.Vector3

local GOBLIN, BARBARIAN, ZOMBIE, GARGOYLE, KNIGHT, GOLEM = 1, 2, 3, 7, 11, 15
local LIGHTNING, HEALING, RAGE = 8, 9, 10
local TURRET, MINE = 2, 10
local TOWER, TREE, HERO_CAMP, WALL, MORTAR, TRAP, STORM_SPIRE, MAGE_TOWER = 3, 4, 7, 17, 18, 20, 21, 22
local VAULT, EMBER_SPIRE, WIND_HORN = 11, 40, 41
local CELL = 4

-- ออกไปเจอฐานนี้พร้อมกองทัพนี้
local function raider(buildings, troops, options)
	local world = World.new()
	world:rival(8, { PlayerBuildings = buildings })
	world:save(7, { Troops = troops })
	local me = world:server():join({ UserId = 7, Name = "Me" }, options)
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

-- คลิปที่ยกตัวขึ้นไปค้างที่ความสูงนี้ตลอด ดูความสูงแล้วรู้ว่าคลิปไหนกำลังเล่น
local function raised(height: number, seconds: number?)
	return { { 0, CFrame.new(0, height, 0) }, { seconds or 1, CFrame.new(0, height, 0) } }
end

local function heightOf(model): number
	return model:FindFirstChild("RootJoint", true).Transform.Position.Y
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
	"ป้อมยิงจากยอด โดนที่ตัวทหาร; ระเบิดกลางฝูงที่บินอยู่ หรือที่พื้นใต้ตัวที่เดิน",
	function()
		for buildingEnum, unitEnum in { [STORM_SPIRE] = GARGOYLE, [MORTAR] = ZOMBIE, [MAGE_TOWER] = GARGOYLE } do
			local troops = { { UnitEnum = unitEnum, DoneAt = 0 } }
			local options = { buildingModels = { "StormSpire" } } -- ป้อมอื่นเป็นกล่องแทนโมเดล
			local me, world = raider({ a = { 20, 20, buildingEnum, 1, 0, 0 } }, troops, options)
			local zaps, balls, blasts = me:watch("zap"), me:watch("shootBall"), me:watch("explode")
			me:deploy(unitEnum, 14, 20)
			waitUntil(world, function()
				return #zaps + #balls > 0
			end)
			local unit = me.battle._unitModels.Unit_1:GetPivot().Position
			local tip = me.battle._buildingModels.a:FindFirstChildWhichIsA("Attachment", true)
			local isFlying = unitEnum == GARGOYLE
			local goal = if isFlying then unit + Vector3.new(0, 3, 0) else unit
			local blast
			if buildingEnum == STORM_SPIRE then
				eq(zaps[1][2], goal)
				eq(zaps[1][1], tip.Parent.CFrame:PointToWorldSpace(tip.Position))
				blast = blasts[1][2]
				eq(blasts[1][1], goal)
			else
				eq(balls[1][1], if buildingEnum == MORTAR then "Mortar" else "Magic")
				eq(balls[1][2], tip.Parent.CFrame:PointToWorldSpace(tip.Position))
				eq(balls[1][3], goal)
				blast = balls[1][4]
				ok(blast.time <= 0.3, "it has already hurt them")
			end
			eq(blast.inAir, isFlying)
			near(blast.radius, if buildingEnum == MAGE_TOWER then 6 else 10, "every cell that is hit")
			world:step(1)
			local sound = if buildingEnum == STORM_SPIRE
				then "Zap"
				elseif buildingEnum == MORTAR then "Mortar"
				else "Magic"
			ok(heard(me, sound) > 0, sound)
			eq(heard(me, "Blast") > 0, buildingEnum ~= STORM_SPIRE, "a zap is its own hit")
			world:check()
		end
	end
)

test(
	"ทุกตัวที่ตีได้มีภาพของตัวเอง และตัวที่ตีจากไกลมีของลอยไปถึงเป้า",
	function()
		local me, world = World.solo()
		local h = me.side.h
		local Effects = h:require("ReplicatedStorage.Utils.Effects")
		local UnitConfig = h:require("ReplicatedStorage.Shared.UnitConfig")
		local BuildingConfig = h:require("ReplicatedStorage.Shared.BuildingConfig")
		local GameEnum = h:require("ReplicatedStorage.Shared.GameEnum")
		local all = {}
		for _, name in { "shootArrow", "shootBall", "zap", "beam", "slash", "hit", "explode", "gust" } do
			all[name] = me:watch(name)
		end
		local function drawn(look: string?, blast: number): { [string]: number }
			local counts = {}
			for name, calls in all do
				table.clear(calls)
			end
			Effects.attack(me.map, {
				Look = look,
				Level = 5,
				From = CFrame.new(0, 5, 0),
				To = Vector3.new(20, 0, 0),
				Blast = blast,
			})
			for name, calls in all do
				counts[name] = if #calls > 0 then #calls else nil
			end
			world:step(0.5)
			return counts
		end

		local shoots = { Arrow = "shootArrow", Cannon = "shootBall", Mortar = "shootBall", Magic = "shootBall" }
		shoots.Zap, shoots.Beam, shoots.Gust = "zap", "beam", "gust"
		for _, unitEnum in UnitConfig.ALL do
			local unitType = GameEnum:GetUnitTypeById(unitEnum)
			local unit = UnitConfig:GetUnitData(unitType)
			if not unit.Spell then
				local counts = drawn(unit.Look, unit.SplashRadius or 0)
				ok(next(counts), unitType)
				if unit[1].Range ~= 1 then
					ok(counts[shoots[unit.Look]], `{unitType} attacks from far away`)
				end
			end
		end
		for buildingEnum = 1, GameEnum.BUILDINGS do
			local data = BuildingConfig:GetBuildingDataByEnum(buildingEnum, 1)
			if data.AttackCooldown then
				local name = GameEnum:GetBuildingTypeById(buildingEnum)
				local counts = drawn(data.Look, data.SplashRadius or 0)
				if BuildingConfig:GetCategoryByEnum(buildingEnum) == "Trap" then
					ok(counts.explode or counts.gust, name)
				else
					ok(counts[shoots[data.Look]], name)
				end
			end
		end
		for _, to in { Vector3.new(20, 0, 0), Vector3.new(0, 20, 0) } do -- สปริงดีดขึ้นตรงๆ ได้
			Effects.attack(me.map, { Look = "Gust", Level = 1, From = CFrame.new(), To = to, Blast = 0 })
			near(all.gust[#all.gust][1].LookVector:Dot(to), 20, "the wind blows at the target")
		end
		world:check()
	end
)

test(
	"ของกระเด็นออกจากตึกที่พังเฉพาะตึกที่มีของ และชนะเท่านั้นที่มีพลุ",
	function()
		for stars, base in
			{
				[0] = { mine = { 20, 20, MINE, 1, 0, 0 }, a = { 40, 40, MINE, 1, 0, 0 }, b = { 45, 45, MINE, 1, 0, 0 } },
				[3] = {
					mine = { 20, 20, MINE, 1, 0, 0 },
					turret = { 20, 24, TURRET, 1, 0, 0 },
					emptyVault = { 24, 20, VAULT, 1, 0, 0 },
				},
			}
		do
			local me, world = raider(base, World.army(0, 12))
			local falls, loot, fireworks = me:watch("collapse"), me:watch("loot"), me:watch("victory")
			local arrivals, ghosts = me:watch("deploy"), me:watch("defeat")
			local ended = me:record("LOCAL_RAID_ENDED")
			for z = 18, 29 do
				me:deploy(BARBARIAN, 15, z)
			end
			eq(#arrivals, 12)
			waitUntil(world, function()
				return #falls == (if stars == 3 then 3 else 1)
			end)
			eq(#loot, 1, "only the mine has something to steal")
			eq(loot[1][1], "Crystals")
			if stars == 0 then
				me:giveUp()
			end
			world:step(2)
			eq(#ended, 1)
			eq(ended[1].Stars, stars)
			eq(#fireworks, if stars > 0 then 1 else 0)
			eq(#ghosts > 0, stars == 3, "the turret shot somebody")
			world:check()
		end
	end
)

test(
	"ดูย้อนหลัง: ทหารที่โดนตั้งแต่ tick แรกที่วาง เห็นทั้งระเบิดและตัวที่ตาย",
	function()
		local me, world = World.solo()
		local battle = me:controller("BattleController")
		local blasts, ghosts = me:watch("explode"), me:watch("defeat")
		battle:_watch({
			Buildings = { trap = { 20, 20, TRAP, 5, 0, 0 }, mine = { 40, 40, MINE, 1, 0, 0 } },
			Guards = {},
			Deployments = {
				{ Tick = 5, UnitEnum = GOBLIN, UnitLevel = 1, Position = { GridX = 20, GridZ = 20 } },
			},
			EndTick = 30,
			TroopCount = 1,
		}, 9)
		world:step(2)
		eq(#blasts, 1)
		eq(#ghosts, 1, "it dies once and does not come back")
		eq(next(battle._unitModels), nil)
		world:check()
	end
)

test(
	"เวทมนตร์: วงกว้างเท่าที่ได้ผลจริง นานเท่าที่ได้ผลจริง และรู้ว่าใครอยู่ในสนาม",
	function()
		local troops = World.army(2)
		for _, spell in { LIGHTNING, HEALING, RAGE } do
			table.insert(troops, { UnitEnum = spell, DoneAt = 0 })
		end
		local me, world = raider({ mine = { 40, 40, MINE, 1, 0, 0 } }, troops)
		local bolts, spells = me:watch("lightning"), me:watch("castSpell")
		me:deploy(GOBLIN, 5, 5)
		me:deploy(LIGHTNING, 40, 40)
		me:deploy(HEALING, 5, 6)
		me:deploy(RAGE, 5, 6)
		world:step(0.5)
		eq(#bolts, 1)
		eq(bolts[1][1], me.battle:GridCoordsToWorld(40, 40, 1, 1))
		eq(#spells, 2)
		for index, expected in { { "Healing", 10 }, { "Rage", 8 } } do
			local name, _, options = table.unpack(spells[index])
			eq(name, expected[1])
			ok(math.abs(options.time - expected[2]) < 0.2, `{name}: {options.time} seconds`)
			eq(options.radius, 18)
			eq(options.units()[1], me.battle._unitModels.Unit_1)
		end
		world:check()
	end
)

test(
	"Ember Spire: ลำแสงเส้นเดียวต่อหนึ่งเป้า ตามเป้าไป และดับเมื่อเป้าตาย",
	function()
		local me, world = raider({ a = { 20, 20, EMBER_SPIRE, 1, 0, 0 } }, World.army(0, 2))
		local beams = me:watch("beam")
		me:deploy(BARBARIAN, 13, 20)
		waitUntil(world, function()
			return #beams == 1
		end)
		local unit = me.battle._state.Units[1]
		local where = beams[1][2]
		eq(where(), me.battle._unitModels.Unit_1:GetPivot().Position + Vector3.new(0, 3, 0))
		local spire = World.BuildingConfig:GetBuildingData("EmberSpire", 1)
		local shots = me.side.h:require("ReplicatedStorage.Shared.Simulation").MAX_HEAT / spire.HeatUp
		near(beams[1][3].heatTime, shots * spire.AttackCooldown / 10, "as red as it is strong")
		world:step(1)
		eq(#beams, 1)
		ok(unit.Hp < unit.MaxHp - 20, "it did shoot many times")
		waitUntil(world, function()
			return unit.Hp <= 0
		end)
		world:step(0.2)
		eq(where(), nil, "nobody there any more")
		eq(next(me.battle._beams), nil, "the beam is off")
		me:deploy(BARBARIAN, 13, 22)
		waitUntil(world, function()
			return #beams == 2
		end)
		me:giveUp()
		eq(next(me.battle._beams), nil)
		world:check()
	end
)

test(
	"Wind Horn: เป่าไปหาตัวที่บินอยู่ ตัวที่โดนปลิวถอยหลังโดยยังหันหน้าเข้าหาป้อม",
	function()
		local troops = { { UnitEnum = GARGOYLE, DoneAt = 0 } }
		local me, world = raider({ a = { 20, 20, WIND_HORN, 1, 0, 0 } }, troops)
		local gusts = me:watch("gust")
		me:deploy(GARGOYLE, 8, 20)
		local model = me.battle._unitModels.Unit_1
		local closest, farthest = 0, 0
		waitUntil(world, function()
			closest = math.max(closest, model:GetPivot().Position.X)
			return #gusts == 1
		end)
		for _ = 1, 10 do
			world:step(0.05)
			farthest = math.max(farthest, closest - model:GetPivot().Position.X)
			ok(model:GetPivot().LookVector.X > 0.9, "still looks at the tower")
		end
		ok(farthest > 1.5 * CELL, `{farthest} studs back`)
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
		local function shown(): number
			local count = 0
			for _, part in me.pool.CombatEffectsInUse:GetChildren() do
				count += if part:IsA("BasePart") and part.Transparency < 1 then 1 else 0
			end
			return count
		end
		ok(shown() > 20, "the healing circle")
		me:giveUp()
		eq(shown(), 0)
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
	"เดินแล้วกระโดดทีละก้าว เฉพาะทหารที่ยังไม่มีคลิปท่าเดิน",
	function()
		local clips = { Zombie = { Moving = { { 0, CFrame.new() }, { 1, CFrame.new(0, 1, 0) } } } }
		local rises = {}
		for index, unitEnum in { GOBLIN, ZOMBIE } do
			local troops = {}
			for _ = 1, 3 do
				table.insert(troops, { UnitEnum = unitEnum, DoneAt = 0 })
			end
			local me, world = raider({ mine = { 40, 40, MINE, 1, 0, 0 } }, troops, { clips = clips })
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
	"คลิป: ท่าระหว่าง key การวน และการค้างท่าสุดท้าย",
	function()
		local far = CFrame.new(8, 0, 0)
		local clips = {
			Goblin = {
				Moving = { { 0, CFrame.new() }, { 1, far }, { 2, CFrame.new() } },
				Dead = { { 0, CFrame.new(), "CubicV2" }, { 1, far, "CubicV2" } },
			},
		}
		local me = World.solo({}, { clips = clips })
		local Poses = me.side.h:require("ReplicatedStorage.Utils.Poses")
		local folder = me.side.game.ReplicatedStorage.__children.Assets.UnitsAnimations.Goblin
		local walk, dead = Poses.read(folder.Moving), Poses.read(folder.Dead)
		local function x(clip, at: number): number
			return Poses.sample(clip, "Torso", at).Position.X
		end
		eq(walk.Length, 2)
		near(x(walk, 0.25), 2, "steady")
		near(x(walk, 1.5), 4, "on the way back")
		near(x(walk, 2.25), 2, "starts again")
		near(x(dead, 0.25), 1.25, "starts slowly")
		near(x(dead, 0.5), 4, "half way")
		near(x(dead, 99), 8, "stays down")
		eq(Poses.sample(walk, "HumanoidRootPart", 1), CFrame.new(), "weight 0 is not a pose")
	end
)

test(
	"ท่าจากคลิป: ของตัวเองก่อนของกลาง เปลี่ยนตามสถานะ ท่าตายจบแล้วค่อยหาย และไม่ติดไปถึงคนถัดไป",
	function()
		local clips = {
			Goblin = { Moving = raised(1) },
			Default = { Moving = raised(9), Attacking = raised(2), Dead = raised(3, 0.6) },
		}
		local me, world = raider({ a = { 20, 20, TURRET, 1, 0, 0 } }, World.army(2), { clips = clips })
		me:deploy(GOBLIN, 17, 21)
		local unit = me.battle._state.Units[1]
		local model = me.battle._unitModels[unit.UnitId]
		eq(model.HumanoidRootPart.Anchored, true)
		eq(model.Torso.Anchored, false, "or the joint cannot move it")
		world:step(0.3)
		near(heightOf(model), 1, "its own walk")
		waitUntil(world, function()
			return unit.state == 3
		end)
		world:step(0.3)
		near(heightOf(model), 2, "the shared attack")
		waitUntil(world, function()
			return unit.state == 4
		end)
		world:step(0.4)
		near(heightOf(model), 3)
		eq(model.Parent, me.battle._BattleFolder, "still falling")
		world:step(0.5)
		ok(model:IsDescendantOf(me.pool))
		eq(heightOf(model), 0)

		me:deploy(GOBLIN, 17, 21)
		eq(me.battle._unitModels.Unit_2, model, "used again")
		world:step(0.3)
		near(heightOf(model), 1)
		world:check()
	end
)

test(
	"ตัวที่ไม่มี HumanoidRootPart ขยับตามคลิปได้เหมือนกัน โดยตรึง PrimaryPart ไว้",
	function()
		local options = { clips = { Golem = { Moving = raised(2) } }, unitModels = { "Golem" } }
		local troops = { { UnitEnum = GOLEM, DoneAt = 0 } }
		local me, world = raider({ mine = { 40, 40, MINE, 1, 0, 0 } }, troops, options)
		me:deploy(GOLEM, 5, 5)
		world:step(0.5)
		local model = me.battle._unitModels.Unit_1
		eq(model.Base.Anchored, true)
		eq(model.Torso.Anchored, false)
		near(heightOf(model), 2, "walks by its clip")
		world:check()
	end
)

test(
	"ตัวบินกระพือปีกต่อระหว่างการโจมตี ตัวบนพื้นค้างท่าสุดท้าย",
	function()
		local clips = { Default = { Idle = raised(5), Attacking = raised(6, 0.2) } }
		for unitEnum, lowest in { [GARGOYLE] = 5, [ZOMBIE] = 6 } do
			local troops = { { UnitEnum = unitEnum, DoneAt = 0 } }
			local options = { clips = clips, unitModels = { "Gargoyle", "Zombie" } }
			local me, world = raider({ mine = { 20, 20, MINE, 1, 0, 0 } }, troops, options)
			me:deploy(unitEnum, 17, 20)
			local unit = me.battle._state.Units[1]
			local model = me.battle._unitModels[unit.UnitId]
			waitUntil(world, function()
				return unit.state == 3
			end)
			world:step(2)
			local low, high = math.huge, -math.huge
			for _ = 1, 90 do
				world:step(1 / 30)
				low, high = math.min(low, heightOf(model)), math.max(high, heightOf(model))
			end
			near(low, lowest)
			ok(high > 5.9, `{high}`)
			world:check()
		end
	end
)

test(
	"ออกจาก raid ตอนท่าตายยังไม่จบ: ตัวนั้นกลับเข้า pool ครั้งเดียว",
	function()
		local clips = { Default = { Dead = raised(3, 5) } }
		local me, world = raider({ a = { 20, 20, TURRET, 1, 0, 0 } }, World.army(2), { clips = clips })
		me:deploy(GOBLIN, 14, 21)
		local unit = me.battle._state.Units[1]
		local model = me.battle._unitModels[unit.UnitId]
		waitUntil(world, function()
			return unit.state == 4
		end)
		eq(model.Parent, me.battle._BattleFolder)
		me:giveUp()
		ok(model:IsDescendantOf(me.pool))
		world:step(6)
		eq(#me:controller("UnitController")._unitAvaliable.Goblin[1], 1)
		eq(#me.battle._BattleFolder:GetChildren(), 0)
		world:check()
	end
)

test(
	"เสียงการรบ: วาง ตี พัง ชนะ และเสียงเดียวกันไม่รัวเกินไป",
	function()
		local me, world = raider({ a = { 20, 20, TURRET, 1, 0, 0 }, b = { 25, 25, MINE, 1, 0, 0 } }, World.army(20, 10))
		local since = world.now - 5
		for z = 10, 29 do
			me:deploy(GOBLIN, 12, z)
		end
		for z = 10, 19 do
			me:deploy(BARBARIAN, 11, z)
		end
		waitUntil(world, function()
			return not me.battle:IsAway()
		end)
		for _, name in { "RaidFound", "Deploy", "Hit", "Cannon", "Collapse", "Win" } do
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
		me:giveUp()
		world:step(1)
		eq(heard(me, "Win") + heard(me, "Lose"), 0)

		me, world = raider(base, World.army(3))
		me:deploy(GOBLIN, 5, 5)
		me:giveUp()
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
		eq(check(), 5 * 5 + 3 * 3 + 4 * 4)
		local kept = folder:FindFirstChild("29,29,3,1")
		ok(kept, "the first strip around the wall")

		me:deploy(BARBARIAN, 20, 20)
		eq(kept.Transparency < 1, true, "a wrong tap lights it up")
		me:deploy(BARBARIAN, 17, 20)
		me:deploy(BARBARIAN, 17, 21)
		waitUntil(world, function()
			return not me.battle._buildingModels.mine
		end)
		eq(check(), 5 * 5 + 3 * 3 + 4 * 4, "the same after a building falls")
		eq(kept.Parent, folder, "and not drawn again")
		for z = 20, 23 do
			me:deploy(BARBARIAN, 10, z)
		end
		me:deploy(HEALING, 10, 20)
		world:step(0.2)
		eq(#folder:GetChildren(), 0, "nothing left to drop")
		me:giveUp()
		world:check()
	end
)

test(
	"หน้าตาเปลี่ยนทุก 3 level: โมเดล 1 ใช้ถึง level 3 โมเดล 4 ใช้ต่อจากนั้น",
	function()
		local me = World.solo()
		local Placeholder = me.side.h:require("ReplicatedStorage.Utils.Placeholder")
		local folder = roblox.Instance.new("Folder")
		for _, name in { "1", "4" } do
			local model = roblox.Instance.new("Model")
			model.Name = name
			model.Parent = folder
		end
		for level = 1, 6 do
			local model = Placeholder.forLevel(folder, "Tower", level, Vector3.one)
			eq(model.Name, if level < 4 then "1" else "4", `level {level}`)
		end
		eq(Placeholder.forLevel(nil, "Tower", 4, Vector3.one).Name, "Tower", "no model at all: a box with a name")
	end
)

test(
	"ชิ้นส่วนของตึกขยับตาม attribute ป้อมหันทางที่ใกล้กว่า ถอยตอนยิง แล้วเลิกขยับเมื่อตึกถูกลบ",
	function()
		local me, world = World.solo()
		local Motion = me.side.h:require("ReplicatedStorage.Utils.Motion")
		local model = roblox.Instance.new("Model")
		model.Parent = me.map
		local base = World.make("Part", "Base", model)
		local function joint(name: string, on, attributes)
			local still = CFrame.new()
			local part = World.make("Part", "Piece", model)
			local motor = World.make("Motor6D", name, on, { Part0 = on, Part1 = part, C0 = still, C1 = still })
			for key, value in attributes do
				motor:SetAttribute(key, value)
			end
			return motor
		end
		local crystal = joint("Crystal", base, { Bob = 2, Speed = 3 })
		local aim = joint("Aim", base, {})
		local recoil = joint("Recoil", aim.Part1, { Kick = 1, Muzzle = Vector3.new(0, 0, -4) })
		Motion.add(model)

		local low, high = 0, 0
		for _ = 1, 60 do
			world:step(0.05)
			local y = crystal.Transform.Position.Y
			low, high = math.min(low, y), math.max(high, y)
		end
		ok(low < -1.9 and low >= -2 and high > 1.9 and high <= 2, `floats between -2 and 2, got {low} to {high}`)

		Motion.aim(model, Vector3.new(10, 0, 0))
		world:step(2)
		near(aim.Transform.LookVector.X, 1, "looks at the target on the right")
		-- เป้าถัดไปอยู่ข้างหลัง: ต้องหันผ่านด้านหลัง ไม่ใช่กวาดผ่านด้านหน้า
		Motion.aim(model, Vector3.new(-1, 0, 10))
		for _ = 1, 40 do
			world:step(0.05)
			ok(aim.Transform.LookVector.Z > -0.01, "takes the shorter way")
		end
		ok(aim.Transform.LookVector.Z > 0.99, "looks behind")

		local muzzle = Motion.fire(model, Vector3.new(30, 0, 40))
		near(muzzle.X, 4 * 0.6, "the shot leaves the muzzle, on the side of the target")
		near(muzzle.Z, 4 * 0.8, "even when there was no time to turn")
		world:step(0.05)
		ok(recoil.Transform.Position.Z > 0.3, "kicked back")
		world:step(1)
		eq(recoil.Transform.Position.Z, 0, "and forward again")

		model:RobloxDestroy()
		local last = crystal.Transform
		world:step(0.3)
		eq(crystal.Transform, last, "a building that is gone does not move")

		local plain = roblox.Instance.new("Model")
		Motion.add(plain)
		eq(Motion.fire(plain, Vector3.one), nil, "a tower without joints uses the old place")
	end
)

test(
	"ป้อมหันตามคนบุก และลำกล้องถอยตอนยิง",
	function()
		local me, world = raider({
			turret = { 20, 20, TURRET, 1, 0, 0 },
			mine = { 40, 40, MINE, 1, 0, 0 },
		}, World.army(0, 1))
		local model = me.battle._buildingModels.turret
		local aim, recoil = model:FindFirstChild("Aim", true), model:FindFirstChild("Recoil", true)
		me:deploy(BARBARIAN, 14, 21)
		waitUntil(world, function()
			return recoil.Transform.Position.Z > 0.1
		end)
		-- ในเทส PivotTo ไม่ย้าย part: ข้อต่ออยู่ที่จุด 0 ของโลก ทิศไปหาเป้าจึงเท่ากับตำแหน่งของเป้า
		local _, attacker = next(me.battle._unitModels)
		for _ = 1, 20 do
			local to = attacker:GetPivot().Position
			local look = aim.Transform.LookVector
			local cos = (look.X * to.X + look.Z * to.Z) / math.sqrt(to.X ^ 2 + to.Z ^ 2)
			ok(cos > 0.999, `follows the attacker, also between the shots: {cos}`)
			world:step(0.1)
		end
		world:check()
	end
)

-- ── ที่บ้าน ──────────────────────────────────────────────────────
test(
	"ฮีโร่เดินเล่นรอบค่าย ไม่เหยียบตึกหรือกำแพง ตามค่ายไป และไม่อยู่บ้านตอนเราไปบุก",
	function()
		local world = World.new()
		world:rival(8, { PlayerBuildings = { mine = { 40, 40, MINE, 1, 0, 0 } } })
		local buildings = {
			n1 = { 20, 20, HERO_CAMP, 1, 0, 0 },
			n2 = { 30, 30, 1, 2, 0, 0 },
			mine = { 14, 17, MINE, 1, 0, 0 },
		}
		for x = 15, 26 do
			buildings[`wall{x}`] = { x, 26, WALL, 1, 0, 0 }
		end
		world:save(7, { Troops = World.army(3), PlayerBuildings = buildings })
		local me = world:server():join({ UserId = 7, Name = "Me" })
		local heroes, grid = me:controller("HomeHeroController")._heroes, me:controller("GridController")
		eq(next(heroes), nil, "the camp is too low")

		me:give("PlayerBuildings.n1", { 20, 20, HERO_CAMP, 2, 0, 0 })
		local hero = heroes[KNIGHT]
		local function watch(postX: number, postZ: number, seconds: number): number
			local cells, count = {}, 0
			for _ = 1, seconds * 10 do
				world:step(0.1)
				local x, z = hero.Cell.GridX, hero.Cell.GridZ
				ok(grid:CanPlaceAt(x, z, 1, 1), `stands on something at {x},{z}`)
				ok(math.max(math.abs(x - postX), math.abs(z - postZ)) <= 6, `{x},{z} is too far away`)
				local shown = hero.Model:GetPivot().Position * Vector3.new(1, 0, 1)
				local center = grid:GridCoordsToWorld(x, z, 1, 1) * Vector3.new(1, 0, 1)
				ok((shown - center).Magnitude <= CELL + 0.01, "the model follows")
				count += if cells[x * 100 + z] then 0 else 1
				cells[x * 100 + z] = true
			end
			return count
		end
		ok(watch(19, 19, 60) > 10, "walks around")
		ok(hero.Model:IsDescendantOf(me.map))
		eq(hero.Model.PrimaryPart.CanQuery, false, "a tap goes through to the building behind")
		me:give("Crystals", 5)
		ok(heroes[KNIGHT] == hero, "the same one after a change that has nothing to do with it")

		me:move("n1", 40, 10)
		world:step(0.5)
		hero = heroes[KNIGHT]
		watch(39, 9, 10)
		me:give("TroopLevels", { Knight = { Level = 2, DoneAt = 0 } })
		eq(heroes[KNIGHT].Level, 2)
		local cell = heroes[KNIGHT].Cell
		me:give("PlayerBuildings.rock", { cell.GridX, cell.GridZ, WALL, 1, 0, 0 })
		hero = heroes[KNIGHT]
		ok(grid:CanPlaceAt(hero.Cell.GridX, hero.Cell.GridZ, 1, 1), "steps aside for a new building")

		local function nameplate(model: any): string
			return me:read(model:FindFirstChild("Nameplate"))
		end
		eq(nameplate(hero.Model), "Level 2 Knight")
		me:give("TroopLevels", { Knight = { Level = 3, DoneAt = world:time() + 5 } })
		eq(nameplate(heroes[KNIGHT].Model), "Level 2 Knight", "still busy with the upgrade")
		world:step(6)
		eq(nameplate(heroes[KNIGHT].Model), "Level 3 Knight", "nobody has to tell it that the time is up")

		local model = heroes[KNIGHT].Model
		eq(model.Nameplate.Enabled, true)
		me:search()
		eq(next(heroes), nil)
		eq(model.Nameplate.Enabled, false, "waits in the pool, where nobody may see its name")
		me:giveUp()
		ok(heroes[KNIGHT].Model:IsDescendantOf(me.map))
		eq(heroes[KNIGHT].Model.Nameplate.Enabled, true)
		world:check()
	end
)

test("finished troops stand around the campfires, follow a moved camp, and are away during a raid", function()
	local CAMP = 46
	local world = World.new()
	world:rival(8, { PlayerBuildings = { mine = { 40, 40, MINE, 1, 0, 0 } } })
	local army = World.army(6, 1)
	table.insert(army, { UnitEnum = LIGHTNING, DoneAt = 0 })
	table.insert(army, { UnitEnum = BARBARIAN, DoneAt = world:time() + 5 })
	world:save(7, {
		Raids = 9,
		Troops = army,
		PlayerBuildings = {
			a = { 4, 4, CAMP, 1, 0, 0 },
			b = { 10, 4, CAMP, 1, 0, 0 },
			site = { 4, 40, CAMP, 0, world:time() + 900, 0 },
		},
	})
	local me = world:server():join({ UserId = 7, Name = "Me" })
	world:step(1)
	local grid = me:controller("GridController")
	-- ที่ยืนจริงในโลก: { [ค่าย]: { [ชนิด]: จำนวน } } และทุกตัวหันเข้าหากองไฟของตัวเอง ไม่ยืนทับกัน
	local models = {}
	local function campers()
		local found, taken = {}, {}
		table.clear(models)
		for _, model in me.map:GetDescendants() do
			if model.Name == "Camper" then
				table.insert(models, model)
				local place = model:GetPivot()
				for id, record in me:data().PlayerBuildings do
					local fire = record[3] == CAMP and grid:GridCoordsToWorld(record[1], record[2], 4, 4)
					local away = fire and (place.Position - fire) * Vector3.new(1, 0, 1)
					if away and away.Magnitude < 8 then
						ok(math.abs(away.Magnitude - 4.6) < 0.01, `{away.Magnitude} studs from the fire`)
						ok(place.LookVector:Dot(away.Unit) < -0.99, "looks at the fire")
						found[id] = found[id] or {}
						local kind = model:GetAttribute("UnitType")
						found[id][kind] = (found[id][kind] or 0) + 1
						local spot = `{id} {math.round(place.X * 10)} {math.round(place.Z * 10)}`
						eq(taken[spot], nil, "two on one mat")
						taken[spot] = true
					end
				end
			end
		end
		return found
	end
	local found = campers()
	eq(#models, 7, "without the spell and the one in training")
	eq((found.a.Goblin or 0) + (found.a.Barbarian or 0), 4)
	eq((found.b.Goblin or 0) + (found.b.Barbarian or 0), 3)
	eq(found.site, nil, "nobody at a camp that is not built yet")

	local before = table.clone(models)
	world:step(5)
	found = campers()
	eq(#models, 8, "the Barbarian finished, and nobody had to tell")
	for _, model in before do
		ok(table.find(models, model), "the others stay the same models")
	end

	me:move("a", 20, 40)
	world:step(0.5)
	found = campers()
	eq((found.a.Goblin or 0) + (found.a.Barbarian or 0), 4)
	eq(before[1].PrimaryPart.CanQuery, false, "a tap goes through to the camp")

	me:search()
	campers()
	eq(#models, 0)
	me:giveUp()
	world:step(0.5)
	campers()
	eq(#models, 8)

	me:give("Troops", World.army(30, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 3))
	world:step(0.5)
	found = campers()
	local seats = { Goblin = 1, Gargoyle = 2, Ogre = 2, Golem = 3 }
	for _, id in { "a", "b" } do
		local used = 0
		for kind, count in found[id] do
			used += seats[kind] * count
		end
		eq(used, 8, "every mat is taken, big ones need more of them")
	end
	eq((found.a.Golem or 0) + (found.b.Golem or 0), 2, "there is no room for the third")
	eq((found.a.Ogre or 0) + (found.b.Ogre or 0), 1)
	me:give("PlayerBuildings.a", nil)
	me:give("PlayerBuildings.b", nil)
	world:step(0.5)
	campers()
	eq(#models, 0, "no camp, nobody around")
	world:check()
end)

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
					for x = math.max(record[1] - 1, 0), math.min(record[1] + size, 50) do
						for z = math.max(record[2] - 1, 0), math.min(record[2] + size, 50) do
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
		me:giveUp()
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
		local lights, loot = me:watch("levelUp"), me:watch("loot")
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
		eq(#lights, 1)
		eq(lights[1][1], me:buildingModel("n5"), "around the finished building, not the building site")
		world:step(120)
		eq(heard(me, "Collect"), 0)
		me:clickBuilding("n5")
		world:step(1)
		eq(heard(me, "Collect"), 1)
		eq(#loot, 1)
		eq(loot[1][1], "Aethers")

		-- โดนปล้น: ของในเหมืองลดลงเหมือนตอนเก็บ แต่ไม่ใช่เรื่องน่าฉลอง
		world:step(5)
		local robbed = table.clone(me:data().PlayerBuildings.n5)
		robbed[6] += 2
		me:give("PlayerBuildings.n5", robbed)
		world:step(1)
		eq(heard(me, "Collect"), 1)
		eq(#loot, 1)

		me:move("n5", 5, 9)
		world:step(1)
		eq(heard(me, "Place"), 2)
		world:check()
	end
)

test("sounds of the Rune Lab, a cleared tree, the Moon Rock, and an army that is ready", function()
	local ALTAR, RUNE_LAB, MOON_ROCK = 6, 43, 48
	local me, world = World.solo({
		Crystals = 1000,
		Aethers = 1000,
		TroopLevels = { Archer = { Level = 1, DoneAt = 0 } },
		PlayerBuildings = {
			n1 = { 18, 24, HERO_CAMP, 2, 0, 0 },
			altar = { 5, 5, ALTAR, 2, 0, 0 },
			lab = { 10, 5, RUNE_LAB, 1, 0, 0 },
			tree = { 15, 5, TREE, 1, 0, 0 },
			rock = { 19, 5, MOON_ROCK, 1, 0, 0 },
		},
	})
	local loot = me:watch("loot")
	world:step(1)
	for _, name in { "Research", "Clear", "Dig", "ArmyReady", "Done" } do
		eq(heard(me, name), 0, name)
	end
	local function act(event: string, payload)
		me:forge(event, payload)
		world:step(0.5)
	end
	act("C2S_TROOP_ACTION", { UnitEnum = GOBLIN, Action = "Upgrade" })
	eq(heard(me, "Research"), 1)
	act("C2S_TROOP_ACTION", { UnitEnum = GOBLIN, Action = "FinishNow" })
	eq(heard(me, "Research"), 1)
	eq(heard(me, "Done"), 1)
	act("C2S_BUILDING_ACTION", { BuildingId = "tree", Action = "Clear" })
	eq(heard(me, "Clear"), 1)
	eq(#loot, 0)
	act("C2S_BUILDING_ACTION", { BuildingId = "rock", Action = "Clear" })
	eq(heard(me, "Dig"), 1)
	eq(loot[1][1], "Moonstones")
	me:forge("C2S_TROOP_ACTION", { UnitEnum = GOBLIN, Action = "Train" })
	act("C2S_TROOP_ACTION", { UnitEnum = GOBLIN, Action = "Train" })
	eq(#me:data().Troops, 2)
	world:step(2)
	eq(heard(me, "ArmyReady"), 0, "one is still being trained")
	world:step(3)
	eq(heard(me, "ArmyReady"), 1)
	world:check()
end)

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

-- ── เพลง และเสียงที่วน ───────────────────────────────────────────
local function playing(me, name: string): boolean
	local sound = me.soundService:FindFirstChild(name)
	eq(sound.Looped, true, name)
	return sound.Playing and sound.Volume > 0
end

test("music: the village, silence while searching, the battle, and home again", function()
	local world = World.new()
	world:rival(8, { PlayerBuildings = { mine = { 20, 20, MINE, 1, 0, 0 } } })
	world:save(7, { Troops = World.army(3), PlayerBuildings = { n1 = { 18, 24, 1, 1, 0, 0 } } })
	local me = world:server():join({ UserId = 7, Name = "Me" })
	local function scene(village: boolean, battle: boolean)
		world:step(2)
		eq(playing(me, "VillageMusic"), village, "VillageMusic")
		eq(playing(me, "VillageAmbience"), village, "VillageAmbience")
		eq(playing(me, "BattleMusic"), battle, "BattleMusic")
	end
	scene(true, false)
	me:search()
	scene(false, true)
	eq(heard(me, "RaidFound"), 1)
	me:giveUp()
	scene(true, false)
	world:check()
end)

test("the campfire is heard at a finished Army Camp of your own, and only at home", function()
	local ARMY_CAMP = 46
	local world = World.new()
	local camp = { 30, 30, ARMY_CAMP, 1, 0, 0 }
	world:rival(8, { PlayerBuildings = { mine = { 20, 20, MINE, 1, 0, 0 }, camp = camp } })
	world:save(7, { Troops = World.army(3), PlayerBuildings = { mine = { 5, 5, HERO_CAMP, 1, 0, 0 }, camp = camp } })
	local me = world:server():join({ UserId = 7, Name = "Me" })
	world:step(1)
	local fire = me:buildingModel("camp"):FindFirstChild("Campfire", true)
	eq(fire.Looped, true)
	eq(me:buildingModel("mine"):FindFirstChild("Campfire", true), nil)
	me:search()
	eq(me:controller("BattleController")._BattleFolder:FindFirstChild("Campfire", true), nil, "not in the enemy's camp")
	world:check()
end)

test("the last ten seconds of a raid are counted", function()
	local me, world = raider({ wall = { 40, 40, MINE, 5, 0, 0 } }, World.army(1))
	local Simulation = me.side.h:require("ReplicatedStorage.Shared.Simulation")
	me:deploy(GOBLIN, 1, 1)
	me.battle._state.Buildings[1].Hp = 1e9 -- ไม่มีวันพัง
	me.battle._state.Buildings[1].MaxHp = 1e9
	world:step(100)
	eq(heard(me, "Countdown"), 0, "too early")
	waitUntil(world, function()
		return me.battle._state.Tick >= Simulation.MATCH_TICKS or not me.battle:IsAway()
	end)
	eq(heard(me, "Countdown"), 10)
end)

test("Gems that are spent have a sound; Gems that arrive don't", function()
	local me, world = World.solo({ Crystals = 0, Aethers = 0, Gems = 40 })
	me:give("Gems", 60)
	world:step(1)
	eq(heard(me, "Buy"), 0)
	me:forge("C2S_BUY_WITH_GEMS", { Offer = "Crystals" })
	world:step(1)
	eq(heard(me, "Buy"), 1)
	me:press("Army")
	eq(heard(me, "Open"), 1, "a window opens")
	world:step(5)
	eq(heard(me, "Open"), 1, "drawing it again is silent")
	world:check()
end)

-- ── รายการเสียง ──────────────────────────────────────────────────
test(
	"ทุกเสียงที่โค้ดเรียกมีอยู่ในรายการ และทุกเสียงในรายการถูกใช้",
	function()
		-- เสียงที่ชื่อมาจากข้อมูล: Look ในไฟล์ config และเสียงที่วน
		local listed, used = {}, {}
		for _, file in { "BuildingConfig", "UnitConfig", "SkillConfig" } do
			for look in fs.readFile(`src/ReplicatedStorage/Shared/{file}.luau`):gmatch('Look = "(%w+)"') do
				used[look] = true
			end
		end
		for name in fs.readFile("src/ReplicatedStorage/Utils/Sounds.luau"):gmatch("\n\t(%w+) = {[^\n]*Scene = ") do
			used[name] = true
		end
		used.Campfire = true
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
		used.Slash, used.Bomb = nil, nil -- เสียงเดียวกับ Hit และ Blast
		for name in used do
			ok(listed[name], `{name} is not in Sounds.luau`)
		end
		for name in listed do
			ok(used[name], `{name} is never played`)
		end
	end
)

process.exit(testkit.run())
