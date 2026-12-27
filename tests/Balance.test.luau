--!nonstrict
--[[
	สมดุลของเกม: กองทัพแบบที่คนใช้จริง บุกฐานของคอมพิวเตอร์ ทุก level ของ Nexus
		lune run tests/Balance.test.luau         -- raid ไม่กี่ครั้ง: ดาวยังอยู่ในขอบเขตไหม
		lune run tests/Balance.test.luau 20      -- ตารางของทุกกองทัพ ช่องละ 20 raid (ราว 2 นาที)
		lune run tests/Balance.test.luau 20 5    -- เฉพาะ Nexus 5
	ก่อนแก้ตัวเลขของทหารหรือตึก รันตารางไว้ก่อน แล้วเทียบกับหลังแก้
]]
local process = require("@lune/process")
local testkit = require("./testkit")
local Harness = require("./harness")

local h = Harness.new()
local newComputerBase = h:require("ServerScriptService.Services.GamePlay.Match.ComputerBase")
local Army = h:require("ReplicatedStorage.Shared.Army")
local BuildingConfig = h:require("ReplicatedStorage.Shared.BuildingConfig")
local GameEnum = h:require("ReplicatedStorage.Shared.GameEnum")
local RaidConfig = h:require("ReplicatedStorage.Shared.RaidConfig")
local Simulation = h:require("ReplicatedStorage.Shared.Simulation")
local TownHallConfig = h:require("ReplicatedStorage.Shared.TownHallConfig")
local UnitConfig = h:require("ReplicatedStorage.Shared.UnitConfig")

type Part = { Unit: string, Share: number } -- ส่วนของที่ในกองทัพ
local function army(...): { Part }
	local parts, words = {}, { ... }
	for index = 1, #words, 2 do
		table.insert(parts, { Unit = words[index], Share = words[index + 1] })
	end
	return parts
end
-- ตัวที่ลงก่อนอยู่หน้า ชนิดที่ยังฝึกไม่ได้ถูกข้าม แล้วชนิดสุดท้ายที่มีได้ที่ที่เหลือทั้งหมด
local ARMIES = {
	{ "Goblins", army("Goblin", 1) },
	{ "Barbarians, Archers", army("Barbarian", 0.5, "Bomber", 0.06, "Archer", 0.44) },
	{ "Zombies, Archers", army("Zombie", 0.35, "Bomber", 0.08, "Archer", 0.57) },
	{ "Zombies, Wizards", army("Zombie", 0.3, "Bomber", 0.05, "Wizard", 0.65) },
	{ "Ogres, Wizards", army("Ogre", 0.5, "Bomber", 0.05, "Wizard", 0.45) },
	{ "Golems, Wizards", army("Golem", 0.35, "Bomber", 0.05, "Wizard", 0.6) },
	{ "Golems, Witches", army("Golem", 0.25, "Bomber", 0.05, "Wizard", 0.2, "Witch", 0.5) },
	{ "Airships, Gargoyles", army("Airship", 0.5, "Gargoyle", 0.5) },
	{ "Wyverns", army("Wyvern", 1) },
}
local HEROES = { "Knight", "CrystalWarden", "Commander" }

local function spaceIn(building: string, nexus: number, key: string): number
	local count, level = TownHallConfig.MaxCount(building, nexus), TownHallConfig.MaxLevel(building, nexus)
	return if count > 0 then count * BuildingConfig:GetBuildingData(building, level)[key] else 0
end

-- { ชนิด, จำนวน }; nil = ตัวหลักของกองทัพนี้ยังฝึกไม่ได้
local function troopsOf(parts: { Part }, nexus: number): { { any } }?
	local left = spaceIn("HeroCamp", nexus, "ArmySpace") + spaceIn("ArmyCamp", nexus, "ArmySpace")
	local total, troops = left, {}
	for _, part in parts do
		local data = UnitConfig:GetUnitData(part.Unit)
		if data.UnlockLevel <= nexus then
			local size = data.Space or 1
			local count = if part == parts[#parts] then left // size else math.round(total * part.Share / size)
			left -= count * size
			table.insert(troops, { part.Unit, count })
		elseif part.Share > 0.2 then
			return nil
		end
	end
	return troops
end

-- raid หนึ่งครั้ง: ทหารเรียงแถวลงทางซ้าย ฮีโร่ตามไป แล้ววางเวทมนตร์ตรงกลางของตัวที่ยังอยู่
local function raid(nexus: number, troops: { { any } }): (any, number)
	local base = newComputerBase(nexus)
	local state = Simulation.Load(base.PlayerBuildings, Army.Guards(base.PlayerBuildings, base, 0))
	Simulation.CloseInside(state)
	local edge = {} -- ช่องที่ชิดฐานที่สุดเท่าที่วางได้
	for z = 8, 42 do
		for x = 0, 49 do
			if not Simulation.CanDeploy(state, x + 1, z) then
				table.insert(edge, { GridX = x, GridZ = z })
				break
			end
		end
	end

	local queue = {}
	for _, troop in troops do
		for index = 1, troop[2] do
			table.insert(queue, { troop[1], edge[index * 7 % #edge + 1] })
		end
	end
	for _, hero in HEROES do
		if UnitConfig:GetUnitData(hero).UnlockLevel <= nexus then
			table.insert(queue, { hero, edge[#edge // 2] })
		end
	end
	local spells = {}
	for index = 1, spaceIn("SpellForge", nexus, "SpellSpace") // 5 do
		local spell = if index % 2 == 1 then "Healing" else "Rage"
		if UnitConfig:GetUnitData(spell).UnlockLevel <= nexus then
			table.insert(spells, spell)
		end
	end

	local function deploy(kind: string, position: any)
		Simulation.DeployUnit(state, GameEnum:GetUnitTypeIdByName(kind), nexus, position)
	end
	local dropped, reason = 0, nil
	repeat
		for _ = 1, 3 do
			if dropped < #queue then
				dropped += 1
				deploy(queue[dropped][1], queue[dropped][2])
			end
		end
		state.TroopsLeft = #queue - dropped
		if #spells > 0 and state.Tick >= 80 and state.Tick % 70 == 0 then
			local alive = {}
			for _, unit in state.Units do
				if unit.Hp > 0 then
					table.insert(alive, unit)
				end
			end
			if #alive > 0 then
				deploy(table.remove(spells, 1) :: string, alive[#alive // 2 + 1].Position)
			end
		end
		Simulation.stepTick(state)
		reason = Simulation.GetEndReason(state)
	until reason
	local result = Simulation.GetResult(state, reason)
	local loot = RaidConfig.LootIn(base.PlayerBuildings, base, os.time())
	return result, RaidConfig.Sum(loot, result.Destroyed).Aethers
end

-- เฉลี่ยของ raid หลายครั้ง: ดาว ส่วนที่พัง ของที่ได้ และราคาของกองทัพ
local function measure(nexus: number, troops: { { any } }, games: number): (number, number, number, number)
	math.randomseed(nexus)
	local stars, percent, loot, cost = 0, 0, 0, 0
	for _ = 1, games do
		local result, stolen = raid(nexus, troops)
		stars += result.Stars / games
		percent += result.DestroyedPercent / games
		loot += stolen / games
	end
	for _, troop in troops do
		cost += troop[2] * UnitConfig:GetUnitLevelData(troop[1], nexus).TrainCost
	end
	return stars, percent, loot, cost
end

local games = tonumber(process.args[1])
if games then
	local only = tonumber(process.args[2])
	for nexus = only or 1, only or 5 do
		print(`\nNexus {nexus}               stars   destroyed   loot   army costs`)
		for _, entry in ARMIES do
			local troops = troopsOf(entry[2], nexus)
			if troops then
				local stars, percent, loot, cost = measure(nexus, troops, games)
				print(string.format("%-22s %5.2f %10d%% %6d %12d", entry[1], stars, percent, loot, cost))
			end
		end
	end
	process.exit(0)
end

-- { ต่ำสุด, สูงสุด } ของดาวเฉลี่ย: ง่ายตอนเริ่ม แล้วค่อยๆ ยากขึ้น แต่ไม่มี level ไหนที่ชนะหรือแพ้ทุกครั้ง
local LIMITS = { { 2.5, 3 }, { 2, 3 }, { 1.7, 2.9 }, { 1.5, 2.8 }, { 1.3, 2.7 } }
for nexus, limit in LIMITS do
	testkit.test(`Nexus {nexus}: a raid is a fight, and pays for the army`, function()
		local total, count = 0, 0
		for index = 2, 4 do
			local troops = troopsOf(ARMIES[index][2], nexus)
			if troops then
				local stars, _, loot, cost = measure(nexus, troops, 4)
				total += stars
				count += 1
				testkit.ok(cost < loot, `{ARMIES[index][1]} cost {cost} and bring {loot // 1} Aethers`)
			end
		end
		local stars = total / count
		testkit.ok(stars >= limit[1] and stars <= limit[2], `{stars} stars, not between {limit[1]} and {limit[2]}`)
	end)
end

process.exit(testkit.run())
