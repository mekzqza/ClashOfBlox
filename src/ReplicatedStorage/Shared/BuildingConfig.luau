--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local GameEnum = require(ReplicatedStorage.Shared.GameEnum)

--[[
    @ Building Config Eack Level
    - UpgradeCost: Cost to upgrade to the next level
    - UpgradeTime: Time in seconds to upgrade to the next level
    - MaxHp: Maximum health points of the building at this level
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
}

export type BuildingData = { [string]: { Width: number, Length: number, Category: Category?,ResourceType:string?,
    CollectorType:string?,
    UpgradeResourceType: number?,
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
		}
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
        }
	},

	["AetherSiphon"] = {
		Width = 3,
		Length = 3,
		UpgradeResourceType = UpgradeResourceType.Crystals,
		CollectorType = "AetherCollector",
		[1] = {
			UpgradeCost = 150,
			UpgradeTime = 10,
			MaxHp = 400,

			ProductionRate = 1,
			Capacity = 100,

		},
	},

	["CrystalMine"] = {
		Width = 3,
		Length = 3,
		UpgradeResourceType = UpgradeResourceType.Aethers,
		CollectorType = "CrystalCollector",
		[1] = {
			UpgradeCost = 150,
			UpgradeTime = 10,
			MaxHp = 400,

			ProductionRate = 1,
			Capacity = 100,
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

            Description = "A barrack that can be used to train troops.",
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

            Description = "A campfire that can be used to train troops.",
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

            Description = "A building hall that serves as the main hub for the base.",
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

function BuildingConfig:GetBuildingMaxDataByEnum(buildingEnum:number)
    local buildingType = GameEnum:GetBuildingTypeById(buildingEnum)
    if not buildingType then
        return nil
    end
    local building = Buildings[buildingType]
    if not building then
        return nil
    end
    local maxLevel = 0
    for level in building do
        maxLevel = math.max(maxLevel, level)
    end
    return BuildingConfig:GetBuildingData(buildingType, maxLevel)
end

return BuildingConfig
