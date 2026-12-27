--!strict
--[[
	ฐานที่คอมพิวเตอร์สร้าง: ตึกครบตามที่ Nexus ให้ ไม่ทับกัน เหลือที่วางทหาร และผู้เล่นใหม่ชนะได้
		lune run tests/ComputerBase.test.luau
]]

local process = require("@lune/process")
local testkit = require("./testkit")
local Harness = require("./harness")

local h = Harness.new()
local newComputerBase = h:require("ServerScriptService.Services.GamePlay.Match.ComputerBase")
local Army = h:require("ReplicatedStorage.Shared.Army")
local BaseStats = h:require("ReplicatedStorage.Shared.BaseStats")
local BuildingConfig = h:require("ReplicatedStorage.Shared.BuildingConfig")
local GameEnum = h:require("ReplicatedStorage.Shared.GameEnum")
local RaidConfig = h:require("ReplicatedStorage.Shared.RaidConfig")
local Simulation = h:require("ReplicatedStorage.Shared.Simulation")
local TownHallConfig = h:require("ReplicatedStorage.Shared.TownHallConfig")

local LAST_CELL = 49 -- เขตของผู้เล่นคือช่อง 0 ถึง 49
local GOBLIN = 1
local WALL = GameEnum:GetBuildingTypeIdByName("Wall")

local function stateOf(base: any): any
	local buildings = {}
	for id, r in base.PlayerBuildings do
		table.insert(buildings, Simulation.RegisterBuilding(id, r[1], r[2], r[3], r[4], r[5], r[6]))
	end
	local state = Simulation.NewState(buildings)
	Simulation.CloseInside(state)
	return state
end

testkit.test(
	"ทุก level: ตึกครบตามที่ Nexus ให้ ไม่ทับกัน และวางทหารได้รอบเขต",
	function()
		for nexusLevel = 1, 5 do
			for _ = 1, 10 do
				local base = newComputerBase(nexusLevel)
				local state = stateOf(base)
				local counts: { [string]: number } = {}
				local owners: { [string]: string } = {}
				for _, building in state.Buildings do
					local kind = GameEnum:GetBuildingTypeById(building.BuildingEnum)
					counts[kind] = (counts[kind] or 0) + 1
					local needed = TownHallConfig.NexusNeeded(kind, counts[kind], building.BuildingLevel)
					testkit.ok(needed and needed <= nexusLevel, `{kind} level {building.BuildingLevel}`)
					for x = building.Position.GridX, building.Position.GridX + building.Dimensions.Width - 1 do
						for z = building.Position.GridZ, building.Position.GridZ + building.Dimensions.Length - 1 do
							testkit.isNil(owners[`{x},{z}`], `{kind} stands on something at {x},{z}`)
							testkit.ok(x >= 0 and z >= 0 and x <= LAST_CELL and z <= LAST_CELL, `{kind} at {x},{z}`)
							owners[`{x},{z}`] = kind
						end
					end
				end

				for buildingEnum = 1, GameEnum.BUILDINGS do
					local kind = GameEnum:GetBuildingTypeById(buildingEnum)
					local category = BuildingConfig:GetCategoryByEnum(buildingEnum)
					if category == "Decoration" then
						testkit.isNil(counts[kind], kind)
					elseif category ~= "Wall" then -- ล้อมครบก่อนกำแพงหมดได้
						testkit.eq(counts[kind] or 0, TownHallConfig.MaxCount(kind, nexusLevel), kind)
					end
				end
				testkit.eq(BaseStats.LevelOf(base.PlayerBuildings, "Nexus"), nexusLevel)
				local guards = Army.Guards(base.PlayerBuildings, base, 0)
				local camp = BaseStats.LevelOf(base.PlayerBuildings, "HeroCamp")
				testkit.eq(#guards, if camp >= 4 then 2 elseif camp >= 2 then 1 else 0, "heroes")
				for _, guard in guards do
					testkit.eq(guard.UnitLevel, camp - 1, "as strong as the camp")
				end

				for cell = 0, LAST_CELL do
					for _, spot in { { 0, cell }, { LAST_CELL, cell }, { cell, 0 }, { cell, LAST_CELL } } do
						testkit.ok(Simulation.CanDeploy(state, spot[1], spot[2]), `troops at {spot[1]},{spot[2]}`)
					end
				end

				local loot = RaidConfig.Sum(RaidConfig.LootIn(base.PlayerBuildings, base, os.time()))
				testkit.ok(loot.Crystals > 0 and loot.Aethers > 0)
			end
		end
	end
)

testkit.test("nobody can drop troops behind the walls of the computer, but in a player's base they can", function()
	-- a ring of walls with a gap in it, and a big empty yard inside
	local base = {}
	for cell = 10, 20 do
		base[`a{cell}`] = { cell, 10, WALL, 1, 0, 0 }
		base[`b{cell}`] = { cell, 20, WALL, 1, 0, 0 }
		base[`c{cell}`] = { 10, cell, WALL, 1, 0, 0 }
		base[`d{cell}`] = if cell > 12 and cell < 18 then nil else { 20, cell, WALL, 1, 0, 0 }
	end
	local state = Simulation.Load(base)
	testkit.eq(Simulation.CanDeploy(state, 15, 15), true, "a player closes this spot themselves")
	Simulation.CloseInside(state)
	for x = 10, 20 do
		for z = 10, 20 do
			testkit.eq(Simulation.CanDeploy(state, x, z), false, `{x},{z}`)
		end
	end
	testkit.eq(Simulation.CanDeploy(state, 21, 15), true, "right outside the gap")
	testkit.eq(Simulation.CanDeploy(state, 8, 15), true)

	local open = Simulation.Load({ mine = { 10, 10, 10, 1, 0, 0 } })
	Simulation.CloseInside(open)
	testkit.eq(Simulation.CanDeploy(open, 20, 20), true, "no walls, nothing to close")
end)

testkit.test("กด Next แล้วไม่ได้ฐานเดิม", function()
	local function layout(): string
		local lines = {}
		for id, record in newComputerBase(1).PlayerBuildings do
			table.insert(lines, `{id} {record[1]},{record[2]}`)
		end
		table.sort(lines)
		return table.concat(lines, " ")
	end
	testkit.ok(layout() ~= layout())
end)

-- ARMY_SIZE ใน TutorialVisualize
testkit.test("raid แรกของบทเรียน: Goblin 15 ตัวชนะเสมอ", function()
	for _ = 1, 30 do
		local deployments = {}
		for index = 0, 14 do
			table.insert(deployments, {
				Tick = index,
				UnitEnum = GOBLIN,
				UnitLevel = 1,
				Position = { GridX = index % 2, GridZ = 18 + index },
			})
		end
		local state = stateOf(newComputerBase(1))
		state.TroopsLeft = #deployments
		testkit.ok(Simulation.runMathc(state, deployments, Simulation.MATCH_TICKS).Stars >= 1)
	end
end)

-- ป้อมใหม่ใน TownHallConfig มาอยู่ในฐานนี้เอง: ถ้าเติมจนแทบไม่มีใครชนะได้ เทสนี้ต้องฟ้อง
testkit.test(
	"Nexus 5: กองทัพเต็มค่ายที่วางเรียงกันง่ายๆ ทำลายได้ราวครึ่งฐานโดยเฉลี่ย",
	function()
		local GAMES, BARBARIAN, BOMBER, ARCHER, KNIGHT = 6, 2, 4, 5, 11
		local space = BuildingConfig:GetBuildingData("HeroCamp", 5).ArmySpace
			+ TownHallConfig.MaxCount("ArmyCamp", 5) * BuildingConfig:GetBuildingData("ArmyCamp", 5).ArmySpace
		math.randomseed(5)
		local total = 0
		for _ = 1, GAMES do
			local base = newComputerBase(5)
			local state = Simulation.Load(base.PlayerBuildings, Army.Guards(base.PlayerBuildings, base, 0))
			Simulation.CloseInside(state)
			local edge = {} -- ช่องที่ชิดฐานที่สุดเท่าที่วางได้ ทางด้านซ้าย
			for z = 10, 40 do
				for x = 0, LAST_CELL do
					if not Simulation.CanDeploy(state, x + 1, z) then
						table.insert(edge, { GridX = x, GridZ = z })
						break
					end
				end
			end
			local deployments = {}
			for index = 0, space do
				table.insert(deployments, {
					Tick = index,
					UnitEnum = if index == 0
						then KNIGHT
						elseif index % 12 == 0 then BOMBER
						elseif index < space * 0.4 then BARBARIAN
						else ARCHER,
					UnitLevel = 5,
					Position = edge[index * 5 % #edge + 1],
				})
			end
			state.TroopsLeft = #deployments
			total += Simulation.runMathc(state, deployments, Simulation.MATCH_TICKS).DestroyedPercent
		end
		local destroyed = total / GAMES
		testkit.ok(destroyed >= 45 and destroyed <= 90, `{destroyed}%: the defence needs a chance too`)
	end
)

process.exit(testkit.run())
