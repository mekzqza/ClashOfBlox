--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local GameEnum = require(ReplicatedStorage.Shared.GameEnum)

local UnitConfig = {}

export type UnitLevelData = {
	TrainCost: number, -- ต่อตัว จ่ายเป็น Army.RESOURCE
	TrainTime: number, -- วินาทีต่อตัว
	UpgradeCost: number,
	UpgradeTime: number,
	MaxHp: number,

	Damage: number,
	WalkSpeed: number, -- ช่องต่อวินาที
	Range: number,
	AttackCooldown: number, -- tick ต่อการตี 1 ครั้ง (10 tick = 1 วินาที)
}

-- 1 = Idle, 2 = Moving, 3 = Attacking, 4 = Dead
export type AnimationId = { [number]: string }

export type UnitData = { [string]: { UnitLevelData }, AnimationId: AnimationId }

local Units = {
	["Goblin"] = {
		-- @TODO [ANIM] ยังมีแค่ Moving — ขาด [1] Idle, [3] Attacking, [4] Dead
		AnimationId = {},
		[1] = {
			TrainCost = 5,
			TrainTime = 2,
			UpgradeCost = 50,
			UpgradeTime = 5,
			MaxHp = 100,

			Damage = 10,
			WalkSpeed = 5,
			Range = 1,
			AttackCooldown = 10,
		},
	},
	["Barbarian"] = {
		-- @TODO [ANIM] ยังมีแค่ Moving — ขาด [1] Idle, [3] Attacking, [4] Dead
		--   ตอนนี้ใช้ id เดียวกับ Goblin ไปก่อน
		AnimationId = {},
		[1] = {
			TrainCost = 10,
			TrainTime = 4,
			UpgradeCost = 100,
			UpgradeTime = 10,
			MaxHp = 200,

			Damage = 20,
			WalkSpeed = 2,
			Range = 1,
			AttackCooldown = 15,
		},
	},
	["Zombie"] = {
		AnimationId = {
			[2] = "rbxassetid://125749145", -- Moving
		},
		[1] = {
			TrainCost = 15,
			TrainTime = 6,
			UpgradeCost = 150,
			UpgradeTime = 15,
			MaxHp = 300,

			Damage = 30,
			WalkSpeed = 1,
			Range = 1,
			AttackCooldown = 20,
		},
	},
}

function UnitConfig:GetUnitLevelData(unitType: string, level: number): UnitLevelData?
	local unitData = Units[unitType]
	if unitData then
		return unitData[level]
	end
	return nil
end

function UnitConfig:GetUnitLevelDataByEnum(unitId: number, level: number): UnitLevelData?
	local unitType = GameEnum:GetUnitTypeById(unitId)
	if unitType then
		return self:GetUnitLevelData(unitType, level)
	end
	return nil
end

function UnitConfig:GetAnimationId(unitType: string): AnimationId?
	local unitData = Units[unitType]
	if unitData and unitData.AnimationId then
		return unitData.AnimationId
	end
	return nil
end

function UnitConfig:GetUnitData(unitType: string): UnitData?
	return Units[unitType]
end

return UnitConfig
