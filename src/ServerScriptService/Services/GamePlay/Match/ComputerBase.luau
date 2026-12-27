--!strict
--[[
    ฐานที่คอมพิวเตอร์สร้างให้ตี เมื่อไม่มีผู้เล่นคนไหนว่าง: สุ่มใหม่ทุกครั้ง แรงตาม Nexus ของคนตี
    จำนวนและ level ของตึกมาจาก TownHallConfig: เพิ่มตึกชนิดใหม่ในเกม มันก็โผล่ในฐานพวกนี้เอง
]]
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Army = require(ReplicatedStorage.Shared.Army)
local BaseStats = require(ReplicatedStorage.Shared.BaseStats)
local BuildingConfig = require(ReplicatedStorage.Shared.BuildingConfig)
local GameEnum = require(ReplicatedStorage.Shared.GameEnum)
local Pathfinding = require(ReplicatedStorage.Shared.Pathfinding)
local TownHallConfig = require(ReplicatedStorage.Shared.TownHallConfig)
local UnitConfig = require(ReplicatedStorage.Shared.UnitConfig)

local CONFIG = {
	-- ตาม level ของ Nexus
	NAMES = { "Bandit Camp", "Bandit Hideout", "Bandit Village", "Bandit Fort", "Bandit Castle" },
	FULL = 0.25, -- คลังกับเหมืองมีของเท่าไหร่ เทียบกับความจุ; ฐานพวกนี้ไม่มีโล่ ตีซ้ำได้ไม่จำกัด
	ZONE_CELLS = 50,
	EDGE = 4, -- ช่องว่างริมเขต ไว้วางทหาร
	SHAKE = 2, -- มาก = ตึกห่างกัน และแต่ละฐานต่างกันมากขึ้น
	TRAP_SPOTS = 300, -- กับดักสุ่มอยู่ในกี่ช่องแรก นับจากกลางฐาน
}

-- เซฟเท่าที่การ raid ต้องอ่าน
type ComputerBase = {
	IsComputer: true, -- ไม่มีตัวผู้เล่นออกมาเฝ้าฐาน ดู Army.Guards
	Name: string,
	Level: number,
	PlayerBuildings: BaseStats.Buildings,
	TroopLevels: Army.TroopLevels,
	Crystals: number,
	Aethers: number,
}

type Spot = { X: number, Z: number, Order: number }

-- ทุกช่องในเขต เรียงจากกลางออกไป
local function spotsFromCenter(): { Spot }
	local center = CONFIG.ZONE_CELLS / 2
	local spots: { Spot } = {}
	for x = 0, CONFIG.ZONE_CELLS - 1 do
		for z = 0, CONFIG.ZONE_CELLS - 1 do
			local distance = math.sqrt((x - center) ^ 2 + (z - center) ^ 2)
			table.insert(spots, { X = x, Z = z, Order = distance + math.random() * CONFIG.SHAKE })
		end
	end
	table.sort(spots, function(a, b)
		return a.Order < b.Order
	end)
	return spots
end

-- ต่ำกว่าที่ Nexus ให้ได้ไม่เกินหนึ่งขั้น และไม่สูงกว่า Nexus เอง: raid แรกของผู้เล่นใหม่ต้องชนะได้
local function randomLevel(buildingType: string, nexusLevel: number): number
	if buildingType == "Nexus" then
		return nexusLevel
	end
	return math.clamp(TownHallConfig.MaxLevel(buildingType, nexusLevel) - math.random(0, 1), 1, nexusLevel)
end

return function(nexusLevel: number): ComputerBase
	local buildings: BaseStats.Buildings = {}
	local total = 0
	local taken: { [number]: boolean } = {}
	local spots = spotsFromCenter()

	local function put(buildingType: string, x: number, z: number)
		local level = randomLevel(buildingType, nexusLevel)
		local size: any = BuildingConfig:GetBuildingDimensions(buildingType)
		local data: any = BuildingConfig:GetBuildingData(buildingType, level)
		for cellX = x, x + size.Width - 1 do
			for cellZ = z, z + size.Length - 1 do
				taken[Pathfinding.key(cellX, cellZ)] = true
			end
		end
		local lastCollected = if data.ProductionRate
			then os.time() - CONFIG.FULL * data.Capacity * 3600 // data.ProductionRate
			else 0
		total += 1
		buildings[`c{total}`] = { x, z, GameEnum:GetBuildingTypeIdByName(buildingType), level, 0, lastCollected }
	end

	-- วางในที่ว่างแรก นับจาก spots[from]; gap = เว้นรอบตึกกี่ช่อง
	local function add(buildingType: string, gap: number, from: number)
		local size: any = BuildingConfig:GetBuildingDimensions(buildingType)
		local last = CONFIG.ZONE_CELLS - CONFIG.EDGE
		local function isFree(x: number, z: number): boolean
			if x < CONFIG.EDGE or z < CONFIG.EDGE or x + size.Width > last or z + size.Length > last then
				return false
			end
			for cellX = x - gap, x + size.Width - 1 + gap do
				for cellZ = z - gap, z + size.Length - 1 + gap do
					if taken[Pathfinding.key(cellX, cellZ)] then
						return false
					end
				end
			end
			return true
		end
		for index = from, #spots do
			local x, z = spots[index].X - size.Width // 2, spots[index].Z - size.Length // 2
			if isFree(x, z) then
				put(buildingType, x, z)
				return
			end
		end
	end

	-- ลงป้อมกับคลังก่อน แล้วล้อมกำแพง ที่เหลือลงตรงไหนที่ยังว่างก็ได้
	local core: { string }, others: { string }, traps: { string } = {}, {}, {}
	for buildingEnum = 1, GameEnum.BUILDINGS do
		local buildingType = GameEnum:GetBuildingTypeById(buildingEnum)
		local category = BuildingConfig:GetCategoryByEnum(buildingEnum)
		local data: any = BuildingConfig:GetBuildingData(buildingType, 1)
		local isStorage = data.Capacity and not data.ProductionRate
		local group = if category == "Trap" then traps elseif category == "Defence" or isStorage then core else others
		if buildingType ~= "Nexus" and category ~= "Wall" and category ~= "Decoration" then
			for _ = 1, TownHallConfig.MaxCount(buildingType, nexusLevel) do
				table.insert(group, math.random(#group + 1), buildingType) -- แทรกแบบสุ่ม = สับลำดับไปในตัว
			end
		end
	end

	add("Nexus", 1, 1)
	for _, buildingType in core do
		add(buildingType, 1, 1)
	end

	-- กำแพงเดินรอบทุกอย่างที่วางไปแล้ว ห่างหนึ่งช่อง
	local left, top, right, bottom = math.huge, math.huge, 0, 0
	for _, record in buildings do
		local x, z = record[BaseStats.FIELD.Gridx], record[BaseStats.FIELD.Gridz]
		local size: any = BuildingConfig:GetBuildingDimensionByEnum(record[BaseStats.FIELD.BuildingEnum])
		left, top = math.min(left, x - 2), math.min(top, z - 2)
		right, bottom = math.max(right, x + size.Width + 1), math.max(bottom, z + size.Length + 1)
	end
	local ring: { { number } } = {}
	local wallX, wallZ = left, top
	for _, step in { { 1, 0 }, { 0, 1 }, { -1, 0 }, { 0, -1 } } do
		for _ = 1, if step[1] ~= 0 then right - left else bottom - top do
			table.insert(ring, { wallX, wallZ })
			wallX += step[1]
			wallZ += step[2]
		end
	end
	-- กำแพงไม่พอ = ช่องที่เหลือติดกันเป็นทางเข้า อยู่คนละที่ทุกฐาน
	local start = math.random(#ring)
	for index = 1, math.min(#ring, TownHallConfig.MaxCount("Wall", nexusLevel)) do
		local cell = ring[(start + index) % #ring + 1]
		put("Wall", cell[1], cell[2])
	end

	for _, buildingType in traps do
		add(buildingType, 0, math.random(CONFIG.TRAP_SPOTS))
	end
	for _, buildingType in others do
		add(buildingType, 1, 1)
	end

	-- ฮีโร่ที่เฝ้าฐานเก่งตามค่ายของมัน
	local heroLevel = math.max(BaseStats.LevelOf(buildings, "HeroCamp") - 1, 1)
	local troopLevels: Army.TroopLevels = {}
	for _, unitEnum in UnitConfig.ALL do
		if UnitConfig.IsHero(unitEnum) then
			troopLevels[GameEnum:GetUnitTypeById(unitEnum)] = { Level = heroLevel, DoneAt = 0 }
		end
	end

	local storage = BaseStats.Storage(buildings)
	return {
		IsComputer = true,
		Name = CONFIG.NAMES[nexusLevel],
		Level = nexusLevel,
		PlayerBuildings = buildings,
		TroopLevels = troopLevels,
		Crystals = storage.Crystals * CONFIG.FULL,
		Aethers = storage.Aethers * CONFIG.FULL,
	}
end
