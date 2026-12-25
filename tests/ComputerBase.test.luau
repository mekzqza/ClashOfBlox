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

local function stateOf(base: any): any
	local buildings = {}
	for id, r in base.PlayerBuildings do
		table.insert(buildings, Simulation.RegisterBuilding(id, r[1], r[2], r[3], r[4], r[5], r[6]))
	end
	return Simulation.NewState(buildings)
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
				local guards = Army.Guards(base.PlayerBuildings, base.TroopLevels, 0)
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

process.exit(testkit.run())
