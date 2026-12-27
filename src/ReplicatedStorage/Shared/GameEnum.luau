local GameEnum = {}
-- Enum maps
local BuildingTypeById: { [number]: string } = {
	[1] = "Nexus",
	[2] = "ArcaneTurret",
	[3] = "ArcherTower",
	[4] = "Tree",
	[5] = "ArtificerHut",
	[6] = "SummonAltar",
	[7] = "HeroCamp",
	[8] = "AetherWell",
	[9] = "AetherSiphon",
	[10] = "CrystalMine",
	[11] = "CrystalVault",
	[12] = "Crystal",
	[13] = "Stump",
	[14] = "RockStone",
	[15] = "Mushroom",
	[16] = "Log",
	[17] = "Wall",
	[18] = "Mortar",
	[19] = "SkyBallista",
	[20] = "BombTrap",
	[21] = "StormSpire",
	[22] = "MageTower",
	[23] = "EagleArtillery",
	[24] = "TreeSmall",
	[25] = "TreeMedium",
	[26] = "TreeLarge",
	[27] = "TreeSuperLarge",
	[28] = "StoneSmall",
	[29] = "StoneMedium",
	[30] = "StoneLarge",
	[31] = "StoneSuperLarge",
	[32] = "ChristmasGlobe",
	[33] = "NewYearClock",
	[34] = "LunarDragon",
	[35] = "SongkranElephant",
	[36] = "HalloweenPumpkin",
	[37] = "KrathongPond",
	[38] = "SkyMine",
	[39] = "SpringTrap",
	[40] = "EmberSpire",
	[41] = "WindHorn",
	[42] = "SpellForge",
	[43] = "RuneLab",
	[44] = "AllianceHall",
	[45] = "RewardChest",
	[46] = "ArmyCamp",
	[47] = "SkillShrine",
	[48] = "MoonRock",
}

local UnitTypeById: { [number]: string } = {
	[1] = "Goblin",
	[2] = "Barbarian",
	[3] = "Zombie",
	[4] = "Bomber",
	[5] = "Archer",
	[6] = "Wizard",
	[7] = "Gargoyle",
	[8] = "Lightning",
	[9] = "Healing",
	[10] = "Rage",
	[11] = "Knight",
	[12] = "Ogre",
	[13] = "Airship",
	[14] = "Wyvern",
	[15] = "Golem",
	[16] = "CrystalWarden",
	[17] = "Commander",
	[18] = "Witch",
	[19] = "Skeleton",
}

local MapSkinById: { [number]: string } = {
	[1] = "Default",
	[2] = "Desert",
	[3] = "Snow",
	[4] = "Lava",
}

local BuildingTypeIdByName: { [string]: number } = {}
for id, name in BuildingTypeById do
	BuildingTypeIdByName[name] = id
end

GameEnum.BUILDINGS = #BuildingTypeById -- ตึกมีกี่ชนิด: วนได้ตั้งแต่ 1 ถึงเลขนี้

-- ชื่อที่ผู้เล่นเห็น: "SummonAltar" → "Summon Altar"
function GameEnum.Display(name: string): string
	return (string.gsub(name, "(%l)(%u)", "%1 %2"))
end

function GameEnum:GetBuildingTypeById(id: number): string
	return BuildingTypeById[id] or "Unknown"
end

function GameEnum:GetBuildingTypeIdByName(name: string): number
	return BuildingTypeIdByName[name]
end

local UnitTypeIdByName: { [string]: number } = {}
for id, name in UnitTypeById do
	UnitTypeIdByName[name] = id
end

function GameEnum:GetUnitTypeById(id: number): string
	return UnitTypeById[id] or "Unknown"
end

function GameEnum:GetUnitTypeIdByName(name: string): number
	return UnitTypeIdByName[name]
end

local MapSkinNameByName: { [string]: number } = {}
for id, name in MapSkinById do
	MapSkinNameByName[name] = id
end

function GameEnum:GetMapSkinById(id: number): string
	return MapSkinById[id] or "Unknown"
end

function GameEnum:GetMapSkinIdByName(name: string): number
	return MapSkinNameByName[name]
end

return GameEnum
