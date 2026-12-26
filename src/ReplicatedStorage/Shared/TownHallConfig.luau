--!strict
-- Nexus แต่ละ level ให้สร้างอะไรได้กี่หลัง และอัปเกรดได้ถึง level ไหน ไม่มีในตาราง = สร้างไม่ได้
local TownHallConfig = {}

local DECORATION = { { 2, 1 }, { 2, 1 }, { 2, 1 }, { 2, 1 }, { 2, 1 } }

-- { จำนวนสูงสุด, level สูงสุด } เมื่อ Nexus อยู่ที่ level       1         2         3         4         5
local LIMITS: { [string]: { { number } } } = {
	Nexus = { { 1, 5 }, { 1, 5 }, { 1, 5 }, { 1, 5 }, { 1, 5 } },
	ArtificerHut = { { 1, 1 }, { 2, 1 }, { 3, 1 }, { 4, 1 }, { 4, 1 } },
	HeroCamp = { { 1, 1 }, { 1, 2 }, { 1, 3 }, { 1, 4 }, { 1, 5 } },
	ArmyCamp = { { 1, 1 }, { 1, 2 }, { 2, 3 }, { 2, 4 }, { 3, 5 } },
	SummonAltar = { { 1, 1 }, { 1, 2 }, { 1, 3 }, { 1, 4 }, { 1, 5 } },
	SpellForge = { { 0, 0 }, { 1, 1 }, { 1, 2 }, { 1, 3 }, { 1, 5 } },
	RuneLab = { { 0, 0 }, { 1, 1 }, { 1, 2 }, { 1, 3 }, { 1, 5 } },
	AllianceHall = { { 0, 0 }, { 0, 0 }, { 1, 2 }, { 1, 3 }, { 1, 5 } },
	SkillShrine = { { 0, 0 }, { 0, 0 }, { 1, 2 }, { 1, 3 }, { 1, 5 } },

	CrystalMine = { { 1, 2 }, { 2, 3 }, { 3, 4 }, { 4, 5 }, { 5, 5 } },
	AetherSiphon = { { 1, 2 }, { 2, 3 }, { 3, 4 }, { 4, 5 }, { 5, 5 } },
	CrystalVault = { { 1, 2 }, { 2, 3 }, { 3, 4 }, { 3, 5 }, { 4, 5 } },
	RewardChest = { { 0, 0 }, { 1, 1 }, { 1, 1 }, { 1, 1 }, { 1, 1 } },
	AetherWell = { { 1, 2 }, { 2, 3 }, { 3, 4 }, { 3, 5 }, { 4, 5 } },

	Wall = { { 25, 1 }, { 50, 2 }, { 75, 3 }, { 100, 4 }, { 125, 5 } },
	BombTrap = { { 0, 0 }, { 2, 2 }, { 4, 3 }, { 6, 4 }, { 8, 5 } },
	SpringTrap = { { 0, 0 }, { 0, 0 }, { 1, 2 }, { 2, 3 }, { 3, 5 } },
	SkyMine = { { 0, 0 }, { 0, 0 }, { 1, 2 }, { 2, 3 }, { 4, 5 } },
	ArcaneTurret = { { 1, 2 }, { 2, 3 }, { 3, 4 }, { 4, 5 }, { 5, 5 } },
	ArcherTower = { { 0, 0 }, { 1, 2 }, { 2, 3 }, { 3, 4 }, { 4, 5 } },
	Mortar = { { 0, 0 }, { 0, 0 }, { 1, 2 }, { 2, 3 }, { 3, 5 } },
	SkyBallista = { { 0, 0 }, { 0, 0 }, { 1, 2 }, { 2, 3 }, { 3, 5 } },
	MageTower = { { 0, 0 }, { 0, 0 }, { 1, 2 }, { 1, 3 }, { 2, 5 } },
	WindHorn = { { 0, 0 }, { 0, 0 }, { 1, 2 }, { 1, 3 }, { 2, 5 } },
	EmberSpire = { { 0, 0 }, { 0, 0 }, { 0, 0 }, { 1, 3 }, { 1, 5 } },
	StormSpire = { { 0, 0 }, { 0, 0 }, { 0, 0 }, { 1, 3 }, { 2, 5 } },
	EagleArtillery = { { 0, 0 }, { 0, 0 }, { 0, 0 }, { 0, 0 }, { 1, 5 } },

	ChristmasGlobe = DECORATION,
	NewYearClock = DECORATION,
	LunarDragon = DECORATION,
	SongkranElephant = DECORATION,
	HalloweenPumpkin = DECORATION,
	KrathongPond = DECORATION,
}

-- Nexus level ต่ำสุดที่มีตึกชนิดนี้ได้ count หลัง และไปถึง level นี้ได้; nil = ไม่มีทางได้
function TownHallConfig.NexusNeeded(buildingType: string, count: number, level: number): number?
	local limits: { { number } } = LIMITS[buildingType] or {}
	for nexusLevel, limit in limits do
		if count <= limit[1] and level <= limit[2] then
			return nexusLevel
		end
	end
	return nil
end

function TownHallConfig.MaxCount(buildingType: string, nexusLevel: number): number
	local limits = LIMITS[buildingType]
	return if limits then limits[math.clamp(nexusLevel, 1, #limits)][1] else 0
end

function TownHallConfig.MaxLevel(buildingType: string, nexusLevel: number): number
	local limits = LIMITS[buildingType]
	return if limits then limits[math.clamp(nexusLevel, 1, #limits)][2] else 0
end

return TownHallConfig
