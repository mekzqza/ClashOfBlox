--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local GameEnum = require(ReplicatedStorage.Shared.GameEnum)
local growLevels = require(ReplicatedStorage.Shared.LevelGrowth)

--[[
    @ Building Config Eack Level
    - UpgradeCost: ราคาของการขึ้นมา level นี้ (level 1 = สร้างใหม่; Obstacle = ราคาที่จ่ายเพื่อเอาออก)
    - UpgradeTime: วินาทีที่ใช้สร้างหรืออัปเกรดมา level นี้
    - MaxHp: Maximum health points of the building at this level

    เขียนแค่ level 1 พอ: level 2-5 คิดจาก level ก่อนหน้า × GROWTH (ดูท้ายตาราง)
    อยากกำหนดเองก็เขียน [2] = { UpgradeCost = 1000 } ทับเฉพาะค่าที่ต้องการได้
]]

local BuildingConfig = {}
-- ใช้เลือกเป้าหมายของทหาร (UnitConfig.Prefers) และแยกสิ่งที่ไม่นับเป็น % ของฐาน (Wall, Trap, Obstacle, Decoration)
-- Trap = ป้อมที่คนบุกมองไม่เห็น ยิงได้ครั้งเดียวต่อการบุก
-- Obstacle (งอกเอง) กับ Decoration (ซื้อมาแต่งฐาน) ไม่ได้อยู่ในฐานที่คนบุกเจอ
export type Category = "Army" | "Resources" | "Defence" | "Wall" | "Trap" | "Obstacle" | "Decoration"
-- หน้าตาของการโจมตี ไม่มีผลกับการรบ (Effects.attack)
export type Look = "Arrow" | "Cannon" | "Mortar" | "Magic" | "Zap" | "Beam" | "Slash" | "Bomb" | "Gust"
export type ResourceType = "Crystals" | "Aethers"
export type Dimensions = { Width: number, Length: number }

export type BuildingLevelData = {
	UpgradeCost: number,
	UpgradeTime: number,
	UpgradeResourceType: number?,
	MaxHp: number,

	FireRange: number?, -- ระยะยิง (ช่อง) นับจากขอบตึก
	MinRange: number?, -- ใกล้กว่านี้ยิงไม่ได้
	SplashRadius: number?, -- โดนทุกตัวในระยะนี้ (ช่อง) รอบเป้า
	HeatUp: number?, -- ยิงตัวเดิมซ้ำ แรงขึ้นนัดละกี่ % (ถึง Simulation.MAX_HEAT)
	Push: number?, -- ผลักตัวที่โดนถอยไปกี่ช่อง (ใช้กับ Targets = "Air" เท่านั้น: ตัวเดินจะไปตกกลางกำแพง)
	Targets: ("Ground" | "Air")?, -- ไม่ใส่ = ยิงได้ทั้งพื้นและอากาศ
	Damage: number?,
	Look: Look?,
	AttackCooldown: number?, -- กี่ tick ต่อการยิง 1 ครั้ง (10 tick = 1 วินาที)
	Description: string?,
	ProductionRate: number?, -- ต่อชั่วโมง
	Capacity: number?,
	ArmySpace: number?, -- จำนวนทหารที่อยู่ได้
	SpellSpace: number?, -- ที่ของเวทมนตร์ ไม่ปนกับที่ของทหาร
	GiftSpace: number?, -- รับทหารจากคลันได้เพิ่มอีกกี่ที่
	Faster: number?, -- อัปเกรดทหารใช้เวลาน้อยลงกี่ %
}

export type BuildingData = { [string]: { Width: number, Length: number, Category: Category?,ResourceType:string?,
    CollectorType:string?,
    UpgradeResourceType: number?,
    Growth: { [string]: number }?, -- ทับ GROWTH เฉพาะตึกนี้
    [number]: BuildingLevelData } }


local UpgradeResourceType = {
    Crystals = 1,
    Aethers = 2,
}

local ResourceNameByType: { [number]: ResourceType } = {
    [UpgradeResourceType.Crystals] = "Crystals",
    [UpgradeResourceType.Aethers] = "Aethers",
}

local Buildings: BuildingData = {
	["Nexus"] = {
		Category = "Resources",
		Width = 4,
		Length = 4,
		CollectorType = "NexusCollector",
		UpgradeResourceType = UpgradeResourceType.Crystals,
		[1] = {
			UpgradeCost = 150,
			UpgradeTime = 60,
			MaxHp = 500,

			Capacity = 2000,
			Description = "The heart of your base. Each level unlocks more buildings.",
		},
		-- ช่วงห่างของเกมทั้งเกมขึ้นกับสี่บรรทัดนี้
		[2] = { UpgradeCost = 1000, UpgradeTime = 120 } :: any,
		[3] = { UpgradeCost = 4000, UpgradeTime = 600 } :: any,
		[4] = { UpgradeCost = 15000, UpgradeTime = 2400 } :: any,
		[5] = { UpgradeCost = 40000, UpgradeTime = 7200 } :: any,
		Growth = { MaxHp = 1.5 },
	},

	["ArcaneTurret"] = {
		Category = "Defence",
		Width = 3,
		Length = 3,
		UpgradeResourceType = UpgradeResourceType.Crystals,
		[1]= {
            UpgradeCost = 150,
            UpgradeTime = 10,
            MaxHp = 500,

            FireRange = 5,
            Damage = 65,
            AttackCooldown = 10,
            Look = "Cannon",
            Targets = "Ground",
            Description = "Shoots the nearest enemy on the ground.",
        }
	},

	["ArcherTower"] = {
		Category = "Defence",
		Width = 3,
		Length = 3,
		UpgradeResourceType = UpgradeResourceType.Crystals,
		[1] = {
			UpgradeCost = 250,
			UpgradeTime = 20,
			MaxHp = 450,

			FireRange = 8,
			Damage = 32,
			AttackCooldown = 8,
			Look = "Arrow",
			Description = "Shoots far, at troops on the ground and in the air.",
		},
	},

	["Mortar"] = {
		Category = "Defence",
		Width = 3,
		Length = 3,
		UpgradeResourceType = UpgradeResourceType.Crystals,
		[1] = {
			UpgradeCost = 800,
			UpgradeTime = 60,
			MaxHp = 500,

			FireRange = 11,
			MinRange = 3,
			SplashRadius = 2,
			Damage = 40,
			AttackCooldown = 40,
			Look = "Mortar",
			Targets = "Ground",
			Description = "Slow, but hits a whole group on the ground. Cannot hit troops right next to it.",
		},
	},

	["SkyBallista"] = {
		Category = "Defence",
		Width = 3,
		Length = 3,
		UpgradeResourceType = UpgradeResourceType.Crystals,
		[1] = {
			UpgradeCost = 700,
			UpgradeTime = 60,
			MaxHp = 600,

			FireRange = 9,
			Damage = 140,
			AttackCooldown = 12,
			Look = "Arrow",
			Targets = "Air",
			Description = "Hits one flying troop very hard. Cannot hit anything on the ground.",
		},
	},

	["MageTower"] = {
		Category = "Defence",
		Width = 3,
		Length = 3,
		UpgradeResourceType = UpgradeResourceType.Crystals,
		[1] = {
			UpgradeCost = 1200,
			UpgradeTime = 90,
			MaxHp = 600,

			FireRange = 6,
			SplashRadius = 1,
			Damage = 28,
			AttackCooldown = 13,
			Look = "Magic",
			Description = "Magic that hits troops standing close together, on the ground and in the air.",
		},
	},

	["StormSpire"] = {
		Category = "Defence",
		Width = 3,
		Length = 3,
		UpgradeResourceType = UpgradeResourceType.Crystals,
		[1] = {
			UpgradeCost = 1500,
			UpgradeTime = 120,
			MaxHp = 650,

			FireRange = 7,
			SplashRadius = 2,
			Damage = 42,
			AttackCooldown = 15,
			Look = "Zap",
			Targets = "Air",
			Description = "Lightning that hits a whole group of flying troops. Cannot hit anything on the ground.",
		},
	},

	["EagleArtillery"] = {
		Category = "Defence",
		Width = 4,
		Length = 4,
		UpgradeResourceType = UpgradeResourceType.Crystals,
		[1] = {
			UpgradeCost = 5000,
			UpgradeTime = 240,
			MaxHp = 1000,

			FireRange = 50, -- ทั้งสนาม
			MinRange = 6,
			SplashRadius = 2,
			Damage = 80,
			AttackCooldown = 80,
			Look = "Mortar",
			Description = "Hits groups anywhere, on the ground and in the air. Cannot hit troops close to it.",
		},
	},

	["EmberSpire"] = {
		Category = "Defence",
		Width = 2,
		Length = 2,
		UpgradeResourceType = UpgradeResourceType.Crystals,
		[1] = {
			UpgradeCost = 2000,
			UpgradeTime = 150,
			MaxHp = 600,

			FireRange = 6,
			Damage = 12,
			HeatUp = 8,
			AttackCooldown = 2,
			Look = "Beam",
			Description = "Burns one enemy on the ground or in the air. The longer it burns, the more it hurts.",
		},
	},

	["WindHorn"] = {
		Category = "Defence",
		Width = 2,
		Length = 2,
		UpgradeResourceType = UpgradeResourceType.Crystals,
		[1] = {
			UpgradeCost = 900,
			UpgradeTime = 80,
			MaxHp = 600,

			FireRange = 9,
			SplashRadius = 2,
			Push = 3,
			AttackCooldown = 30,
			Look = "Gust",
			Targets = "Air",
			Description = "Blows flying troops back. It does no damage, but it gives your towers time.",
		},
		[3] = { Push = 4 } :: any,
		[5] = { Push = 5 } :: any,
	},

	["Wall"] = {
		Category = "Wall",
		Width = 1,
		Length = 1,
		UpgradeResourceType = UpgradeResourceType.Crystals,
		Growth = { UpgradeCost = 3, MaxHp = 1.5 },
		[1] = {
			UpgradeCost = 10,
			UpgradeTime = 0, -- เสร็จทันที ไม่ใช้ช่าง
			MaxHp = 300,

			Description = "Troops have to walk around it or break it.",
		},
	},

	["BombTrap"] = {
		Category = "Trap",
		Width = 1,
		Length = 1,
		UpgradeResourceType = UpgradeResourceType.Crystals,
		[1] = {
			UpgradeCost = 60,
			UpgradeTime = 5,
			MaxHp = 100, -- ไม่มีใครตีได้ แค่ต้องมากกว่า 0

			FireRange = 1,
			SplashRadius = 2,
			Damage = 60,
			AttackCooldown = 10,
			Look = "Bomb",
			Targets = "Ground",
			Description = "Attackers can't see it. Explodes under troops, and is ready again for the next raid.",
		},
	},

	["SkyMine"] = {
		Category = "Trap",
		Width = 1,
		Length = 1,
		UpgradeResourceType = UpgradeResourceType.Crystals,
		[1] = {
			UpgradeCost = 120,
			UpgradeTime = 10,
			MaxHp = 100,

			FireRange = 1,
			SplashRadius = 2,
			Damage = 200,
			AttackCooldown = 10,
			Look = "Bomb",
			Targets = "Air",
			Description = "Attackers can't see it. Explodes between flying troops, once in every raid.",
		},
	},

	["SpringTrap"] = {
		Category = "Trap",
		Width = 1,
		Length = 1,
		UpgradeResourceType = UpgradeResourceType.Crystals,
		[1] = {
			UpgradeCost = 200,
			UpgradeTime = 10,
			MaxHp = 100,

			FireRange = 1,
			Damage = 1500,
			AttackCooldown = 10,
			Look = "Gust",
			Targets = "Ground",
			Description = "Attackers can't see it. Throws one enemy high into the air, once in every raid.",
		},
	},

	["AetherSiphon"] = {
		Category = "Resources",
		Width = 3,
		Length = 3,
		UpgradeResourceType = UpgradeResourceType.Crystals,
		CollectorType = "AetherCollector",
		Growth = { Capacity = 3 }, -- เต็มใน 30 นาทีที่ level 1 จนถึง 8 ชั่วโมงที่ level 5: นอนทั้งคืนแล้วตื่นมาเก็บได้คุ้ม
		[1] = {
			UpgradeCost = 150,
			UpgradeTime = 10,
			MaxHp = 500,

			ProductionRate = 600,
			Capacity = 300,
			Description = "Makes Aethers. Click it to collect them.",
		},
	},

	["CrystalMine"] = {
		Category = "Resources",
		Width = 3,
		Length = 3,
		UpgradeResourceType = UpgradeResourceType.Aethers,
		CollectorType = "CrystalCollector",
		Growth = { Capacity = 3 },
		[1] = {
			UpgradeCost = 150,
			UpgradeTime = 10,
			MaxHp = 500,

			ProductionRate = 600,
			Capacity = 300,
			Description = "Makes Crystals. Click it to collect them.",
		},
	},

	["AetherWell"] = {
		Category = "Resources",
		Width = 3,
		Length = 3,
		UpgradeResourceType = UpgradeResourceType.Crystals,
		CollectorType = "AetherStorage",
		[1] = {
            UpgradeCost = 150,
            UpgradeTime = 10,
            MaxHp = 500,

            Capacity = 2000,
            Description = "Lets you keep more Aethers.",
        }
	},

	["CrystalVault"] = {
		Category = "Resources",
		Width = 3,
		Length = 3,
		UpgradeResourceType = UpgradeResourceType.Aethers,
		CollectorType = "CrystalStorage",
		[1] ={
		    UpgradeCost = 150,
            UpgradeTime = 10,
            MaxHp = 500,

            Capacity = 2000,
            Description = "Lets you keep more Crystals.",
		}
	},

	["Tree"] = {
		Category = "Obstacle",
		UpgradeResourceType = UpgradeResourceType.Aethers,
		Width = 2,
		Length = 2,

		[1] = {
		    UpgradeCost = 75,
            UpgradeTime = 0,
            MaxHp = 100,

            Description = "A tree that can be cut down for resources.",
		}
	},
	["SummonAltar"] = {
		Category = "Army",
		Width = 3,
		Length = 3,
		UpgradeResourceType = UpgradeResourceType.Aethers,

		[1] = {
            UpgradeCost = 150,
            UpgradeTime = 10,
            MaxHp = 500,

            Description = "Calls your troops. Each level unlocks new ones.",
        }

	},
	["HeroCamp"] = {
		Category = "Army",
		Width = 4,
		Length = 4,
		UpgradeResourceType = UpgradeResourceType.Aethers,
		[1] = {
            UpgradeCost = 150,
            UpgradeTime = 10,
            MaxHp = 500,

            ArmySpace = 20,
            Description = "Home of your heroes and your first troops. Each level has room for more.",
        },
		[2] = { ArmySpace = 25 } :: any,
		[3] = { ArmySpace = 30 } :: any,
		[4] = { ArmySpace = 45 } :: any,
		[5] = { ArmySpace = 70 } :: any,
	},
	["ArmyCamp"] = {
		Category = "Army",
		Width = 4,
		Length = 4,
		UpgradeResourceType = UpgradeResourceType.Aethers,
		[1] = {
			UpgradeCost = 200,
			UpgradeTime = 15,
			MaxHp = 300,

			ArmySpace = 5,
			Description = "Your troops wait around its fire. Every camp has room for more of them.",
		},
	},
	["ArtificerHut"] = {
		Category = "Army",
		Width = 2,
		Length = 2,
		UpgradeResourceType = UpgradeResourceType.Crystals,
		[1] = {
            UpgradeCost = 150,
            UpgradeTime = 10,
            MaxHp = 500,

            Description = "Home of one builder. More builders work on more buildings at once.",
        }
	},
	["SpellForge"] = {
		Category = "Army",
		Width = 3,
		Length = 3,
		UpgradeResourceType = UpgradeResourceType.Aethers,
		[1] = {
			UpgradeCost = 500,
			UpgradeTime = 40,
			MaxHp = 500,

			SpellSpace = 5,
			Description = "Holds your spells, so they take no space in your army.",
		},
		[2] = { SpellSpace = 10 } :: any,
		[3] = { SpellSpace = 15 } :: any,
		[4] = { SpellSpace = 20 } :: any,
		[5] = { SpellSpace = 25 } :: any,
	},
	["RuneLab"] = {
		Category = "Army",
		Width = 3,
		Length = 3,
		UpgradeResourceType = UpgradeResourceType.Aethers,
		[1] = {
			UpgradeCost = 400,
			UpgradeTime = 40,
			MaxHp = 500,

			Faster = 10,
			Description = "Makes your troops and spells stronger. Each level goes one further.",
		},
		[2] = { Faster = 20 } :: any,
		[3] = { Faster = 30 } :: any,
		[4] = { Faster = 40 } :: any,
		[5] = { Faster = 50 } :: any,
	},
	["SkillShrine"] = {
		Category = "Army",
		Width = 3,
		Length = 3,
		UpgradeResourceType = UpgradeResourceType.Aethers,
		[1] = {
			UpgradeCost = 600,
			UpgradeTime = 40,
			MaxHp = 500,

			RareChance = 50, -- % ที่จะสุ่มได้สกิลที่ไม่ใช่ Common ดู SkillConfig.Odds
			Description = "Finds skills for your Commander. Each level finds better ones.",
		},
		[2] = { RareChance = 55 } :: any,
		[3] = { RareChance = 60 } :: any,
		[4] = { RareChance = 65 } :: any,
		[5] = { RareChance = 70 } :: any,
	},
	["AllianceHall"] = {
		Category = "Army",
		Width = 3,
		Length = 3,
		UpgradeResourceType = UpgradeResourceType.Aethers,
		[1] = {
			UpgradeCost = 1000,
			UpgradeTime = 80,
			MaxHp = 600,

			GiftSpace = 3,
			Description = "Makes room for more troops from your clan.",
		},
		[2] = { GiftSpace = 6 } :: any,
		[3] = { GiftSpace = 9 } :: any,
		[4] = { GiftSpace = 12 } :: any,
		[5] = { GiftSpace = 15 } :: any,
	},
	["RewardChest"] = {
		Category = "Resources",
		Width = 2,
		Length = 2,
		UpgradeResourceType = UpgradeResourceType.Crystals,
		CollectorType = "GemCollector",
		[1] = {
			UpgradeCost = 1000,
			UpgradeTime = 60,
			MaxHp = 400,

			ProductionRate = 10 / 24, -- วันละ 10
			Capacity = 20,
			Description = "Makes 10 Gems a day. Click it to collect them. Raiders can't take them.",
		},
	},
	["Stump"] = {
	    Category = "Obstacle",
		UpgradeResourceType = UpgradeResourceType.Aethers,
	    Width = 2,
        Length = 2,

        [1] = {
            UpgradeCost = 50,
            UpgradeTime = 0,
            MaxHp = 100,

            Description = "A tree stump that can be removed to clear space.",
        }
	},
	["Crystal"] = {
	    Category = "Obstacle",
		UpgradeResourceType = UpgradeResourceType.Crystals,
	    Width = 2,
        Length = 2,

        [1] = {
            UpgradeCost = 100,
            UpgradeTime = 0,
            MaxHp = 100,

            Description = "A crystal that can be harvested for resources.",
        }
	},
	["RockStone"] = {
	    Category = "Obstacle",
		UpgradeResourceType = UpgradeResourceType.Crystals,
	    Width = 2,
        Length = 2,

        [1] = {
            UpgradeCost = 75,
            UpgradeTime = 0,
            MaxHp = 100,

            Description = "A rock stone that can be mined for resources.",
        }
	},
	["Mushroom"] ={
	    Category = "Obstacle",
		UpgradeResourceType = UpgradeResourceType.Aethers,
	    Width = 1,
        Length = 1,

        [1] = {
            UpgradeCost = 25,
            UpgradeTime = 0,
            MaxHp = 100,

            Description = "A mushroom that can be harvested for resources.",
        }
    },
    ["Log"] = {
        Category = "Obstacle",
		UpgradeResourceType = UpgradeResourceType.Aethers,
        Width = 3,
        Length = 3,

        [1] = {
            UpgradeCost = 100,
            UpgradeTime = 0,
            MaxHp = 100,

            Description = "A log that can be harvested for resources.",
        }
	}
,
	-- ขุดฟรีเสมอ: Moonstones ห้ามซื้อได้ไม่ว่าทางไหน ดู SkillConfig.ROLL_PRICE
	["MoonRock"] = {
		Category = "Obstacle",
		Width = 2,
		Length = 2,

		[1] = { UpgradeCost = 0, UpgradeTime = 0, MaxHp = 100, Moonstones = 3 } :: any,
	},
}

-- ต้นไม้กับหินสี่ขนาด: กว้าง 1 ถึง 4 ช่อง ยิ่งใหญ่ยิ่งแพง
local GROWS_FOR: { [string]: number } = { Tree = UpgradeResourceType.Aethers, Stone = UpgradeResourceType.Crystals }
for kind, resourceType in GROWS_FOR do
	for cells, size in { "Small", "Medium", "Large", "SuperLarge" } do
		Buildings[kind .. size] = {
			Category = "Obstacle",
			UpgradeResourceType = resourceType,
			Width = cells,
			Length = cells,
			[1] = { UpgradeCost = ({ 25, 75, 150, 300 })[cells], UpgradeTime = 0, MaxHp = 100 },
		}
	end
end

local DECORATIONS: { [string]: string } = {
	ChristmasGlobe = "A snow globe for Christmas.",
	NewYearClock = "Counts down to the new year.",
	LunarDragon = "Brings luck in the Lunar New Year.",
	SongkranElephant = "Ready for the water fights of Songkran.",
	HalloweenPumpkin = "It watches you at Halloween.",
	KrathongPond = "Little lights on the water for Loy Krathong.",
}
for name, description in DECORATIONS do
	Buildings[name] = {
		Category = "Decoration",
		UpgradeResourceType = UpgradeResourceType.Crystals,
		Width = 2,
		Length = 2,
		[1] = { UpgradeCost = 500, UpgradeTime = 0, MaxHp = 100, Description = description .. " Only for looking at." },
	}
end

local MAX_LEVEL = 5
local GROWTH: { [string]: number } = {
	UpgradeCost = 2.5,
	UpgradeTime = 4,
	MaxHp = 1.25,
	Damage = 1.2,
	ProductionRate = 1.5,
	Capacity = 2.2,
	ArmySpace = 1.2,
}

for _, building: any in Buildings do
	if building.Category ~= "Obstacle" and building.Category ~= "Decoration" then
		local growth = table.clone(GROWTH)
		for key, factor in building.Growth or {} do
			growth[key] = factor
		end
		growLevels(building, growth, MAX_LEVEL)
	end
end

function BuildingConfig:GetBuildingDimensions(buildingType: string): Dimensions?
	local building = Buildings[buildingType]
	if not building then
		return nil
	end

	return {
		Width = building.Width,
		Length = building.Length,
	}
end

function BuildingConfig:GetBuildingDimensionByEnum(buildingEnum: number): Dimensions?
    local buildingType = GameEnum:GetBuildingTypeById(buildingEnum)
    if not buildingType then
        return nil
    end
    return BuildingConfig:GetBuildingDimensions(buildingType)
end


function BuildingConfig:GetBuildingData(buildingType: string, level: number): BuildingLevelData?
	local building = Buildings[buildingType]
	if not building then
		return nil
	end
	return building[level] or nil
end

function BuildingConfig:GetCollectorType(buildingType: string): string?
    local building = Buildings[buildingType]
    if not building then
        return nil
    end
    return building.CollectorType or nil
end

function BuildingConfig:GetCategoryByEnum(buildingEnum: number): Category?
    local building = Buildings[GameEnum:GetBuildingTypeById(buildingEnum)]
    return if building then building.Category else nil
end

function BuildingConfig:GetBuildingDataByEnum(buildingEnum:number,level:number):any
    local buildingType = GameEnum:GetBuildingTypeById(buildingEnum)
    if not buildingType then
        return nil
    end
    return BuildingConfig:GetBuildingData(buildingType,level)
end

-- ราคาของการขึ้นไป level นี้ (สร้างใหม่ = level 1); nil = ไม่มี config
function BuildingConfig:GetUpgradeCost(buildingEnum: number, level: number): { Resource: ResourceType, Amount: number }?
    local building = Buildings[GameEnum:GetBuildingTypeById(buildingEnum)]
    local levelData = building and building[level]
    if not levelData then
        return nil
    end
    return {
        Resource = ResourceNameByType[building.UpgradeResourceType or UpgradeResourceType.Crystals],
        Amount = levelData.UpgradeCost,
    }
end

return BuildingConfig
