--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local GameEnum = require(ReplicatedStorage.Shared.GameEnum)

--[[
    @ Building Config Eack Level
    - UpgradeCost: ราคาของการขึ้นมา level นี้ (level 1 = สร้างใหม่)
    - UpgradeTime: วินาทีที่ใช้สร้างหรืออัปเกรดมา level นี้
    - MaxHp: Maximum health points of the building at this level

    เขียนแค่ level 1 พอ: level 2-5 คิดจาก level ก่อนหน้า × GROWTH (ดูท้ายตาราง)
    อยากกำหนดเองก็เขียน [2] = { UpgradeCost = 1000 } ทับเฉพาะค่าที่ต้องการได้
]]

local BuildingConfig = {}
export type Category = |"Army" |"Resources"| "Defrens"| "Trap"| "Obstacle"
export type ResourceType = "Crystals" | "Aethers"
export type Dimensions = { Width: number, Length: number }

export type BuildingLevelData = {
	UpgradeCost: number,
	UpgradeTime: number,
	UpgradeResourceType: number?,
	MaxHp: number,

	FireRange: number?, -- ระยะยิง (ช่อง) นับจากขอบตึก
	Damage: number?,
	AttackCooldown: number?, -- กี่ tick ต่อการยิง 1 ครั้ง (10 tick = 1 วินาที)
	Description: string?,
	ProductionRate: number?,
	Capacity: number?,
	ArmySpace: number?, -- จำนวนทหารที่อยู่ได้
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
		Width = 4,
		Length = 4,
		CollectorType = "NexusCollector",
		UpgradeResourceType = UpgradeResourceType.Crystals,
		[1] = {
			UpgradeCost = 150,
			UpgradeTime = 60,
			MaxHp = 400,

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
		Width = 3,
		Length = 3,
		UpgradeResourceType = UpgradeResourceType.Crystals,
		[1]= {
            UpgradeCost = 150,
            UpgradeTime = 10,
            MaxHp = 400,

            FireRange = 5,
            Damage = 50,
            AttackCooldown = 10,
            Description = "Shoots the nearest enemy.",
        }
	},

	["AetherSiphon"] = {
		Width = 3,
		Length = 3,
		UpgradeResourceType = UpgradeResourceType.Crystals,
		CollectorType = "AetherCollector",
		Growth = { Capacity = 3 },
		[1] = {
			UpgradeCost = 150,
			UpgradeTime = 10,
			MaxHp = 400,

			ProductionRate = 1,
			Capacity = 100,
			Description = "Makes Aethers. Click it to collect them.",
		},
	},

	["CrystalMine"] = {
		Width = 3,
		Length = 3,
		UpgradeResourceType = UpgradeResourceType.Aethers,
		CollectorType = "CrystalCollector",
		Growth = { Capacity = 3 },
		[1] = {
			UpgradeCost = 150,
			UpgradeTime = 10,
			MaxHp = 400,

			ProductionRate = 1,
			Capacity = 100,
			Description = "Makes Crystals. Click it to collect them.",
		},
	},

	["AetherWell"] = {
		Width = 3,
		Length = 3,
		UpgradeResourceType = UpgradeResourceType.Crystals,
		CollectorType = "AetherStorage",
		[1] = {
            UpgradeCost = 150,
            UpgradeTime = 10,
            MaxHp = 400,

            Capacity = 2000,
            Description = "Lets you keep more Aethers.",
        }
	},

	["CrystalVault"] = {
		Width = 3,
		Length = 3,
		UpgradeResourceType = UpgradeResourceType.Aethers,
		CollectorType = "CrystalStorage",
		[1] ={
		    UpgradeCost = 150,
            UpgradeTime = 10,
            MaxHp = 400,

            Capacity = 2000,
            Description = "Lets you keep more Crystals.",
		}
	},

	["Tree"] = {
		Category = "Obstacle",
		Width = 2,
		Length = 2,

		[1] = {
		    UpgradeCost = 0,
            UpgradeTime = 0,
            MaxHp = 100,

            Description = "A tree that can be cut down for resources.",
		}
	},
	["SummonAltar"] = {
		Width = 3,
		Length = 3,
		UpgradeResourceType = UpgradeResourceType.Aethers,

		[1] = {
            UpgradeCost = 150,
            UpgradeTime = 10,
            MaxHp = 400,

            Description = "Unlocks new troops, and lets them reach higher levels.",
        }

	},
	["HeroCamp"] = {
		Width = 4,
		Length = 4,
		UpgradeResourceType = UpgradeResourceType.Aethers,
		[1] = {
            UpgradeCost = 150,
            UpgradeTime = 10,
            MaxHp = 400,

            ArmySpace = 35,
            Description = "Where your army lives. Each level has room for more troops.",
        }

	},
	["ArtificerHut"] = {
		Width = 2,
		Length = 2,
		UpgradeResourceType = UpgradeResourceType.Crystals,
		[1] = {
            UpgradeCost = 150,
            UpgradeTime = 10,
            MaxHp = 400,

            Description = "Home of one builder. More builders work on more buildings at once.",
        }
	},
	["Stump"] = {
	    Category = "Obstacle",
	    Width = 2,
        Length = 2,

        [1] = {
            UpgradeCost = 0,
            UpgradeTime = 0,
            MaxHp = 100,

            Description = "A tree stump that can be removed to clear space.",
        }
	},
	["Crystal"] = {
	    Category = "Obstacle",
	    Width = 2,
        Length = 2,

        [1] = {
            UpgradeCost = 0,
            UpgradeTime = 0,
            MaxHp = 100,

            Description = "A crystal that can be harvested for resources.",
        }
	},
	["RockStone"] = {
	    Category = "Obstacle",
	    Width = 2,
        Length = 2,

        [1] = {
            UpgradeCost = 0,
            UpgradeTime = 0,
            MaxHp = 100,

            Description = "A rock stone that can be mined for resources.",
        }
	},
	["Mushroom"] ={
	    Category = "Obstacle",
	    Width = 1,
        Length = 1,

        [1] = {
            UpgradeCost = 0,
            UpgradeTime = 0,
            MaxHp = 100,

            Description = "A mushroom that can be harvested for resources.",
        }
    },
    ["Log"] = {
        Category = "Obstacle",
        Width = 3,
        Length = 3,

        [1] = {
            UpgradeCost = 0,
            UpgradeTime = 0,
            MaxHp = 100,

            Description = "A log that can be harvested for resources.",
        }
	}


}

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

-- ปัดให้เหลือเลขนำสองหลัก: 938 → 940, 2345 → 2300
-- ไม่ใช้ math.log10: ผลอาจต่างกันในแต่ละเครื่อง แล้ว HP ของ client กับ server จะไม่เท่ากัน
local function roundNicely(value: number): number
	local unit = 1
	while value >= unit * 100 do
		unit *= 10
	end
	return math.round(value / unit) * unit
end

for _, building: any in Buildings do
	if building.Category ~= "Obstacle" then
		for level = 2, MAX_LEVEL do
			local data: any = table.clone(building[level - 1])
			for key, factor in GROWTH do
				if data[key] then
					data[key] = roundNicely(data[key] * (building.Growth and building.Growth[key] or factor))
				end
			end
			for key, value in building[level] or {} do
				data[key] = value
			end
			building[level] = data
		end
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
        -- สิ่งกีดขวางไม่ระบุชนิดเพราะฟรี
        Resource = ResourceNameByType[building.UpgradeResourceType or UpgradeResourceType.Crystals],
        Amount = levelData.UpgradeCost,
    }
end

return BuildingConfig
