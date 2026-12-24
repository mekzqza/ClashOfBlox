--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local GameEnum = require(ReplicatedStorage.Shared.GameEnum)
local BuildingConfig = require(ReplicatedStorage.Shared.BuildingConfig)
local growLevels = require(ReplicatedStorage.Shared.LevelGrowth)

local UnitConfig = {}

export type UnitLevelData = {
	TrainCost: number, -- ต่อตัว จ่ายเป็น Army.RESOURCE
	TrainTime: number, -- วินาทีต่อตัว
	-- ราคาและเวลาของการขึ้นมา level นี้; ของ level 1 ไม่มีใครจ่าย เป็นแค่ฐานให้ GROWTH คูณ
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

export type UnitData = {
	UnlockLevel: number, -- ต้องมี SummonAltar level นี้ถึงฝึกได้; 0 = ฝึกได้เลย
	AnimationId: AnimationId,

	-- นิสัยของทหารชนิดนี้ เหมือนกันทุก level (ไม่ใส่ = ไม่มี)
	Prefers: BuildingConfig.Category?, -- ไปตีตึกหมวดนี้ก่อน หมดแล้วค่อยตีอย่างอื่น
	PreferredDamage: number?, -- คูณดาเมจกับตึกหมวดที่ชอบ
	SplashRadius: number?, -- โดนตึกทุกหลังในระยะนี้ (ช่อง) รอบจุดที่ตี
	DiesOnAttack: boolean?, -- ตีได้ครั้งเดียว
	Space: number?, -- ที่ในกองทัพ; ไม่ใส่ = 1
	IsFlying: boolean?, -- บินตรงไปหาเป้า ข้ามกำแพงและตึก

	[number]: UnitLevelData, -- เขียนแค่ level 1 ที่เหลือคิดจาก GROWTH
}

local Units: { [string]: UnitData } = {
	["Goblin"] = {
		UnlockLevel = 0,
		Prefers = "Resources",
		PreferredDamage = 2,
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
		UnlockLevel = 0,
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
		UnlockLevel = 1,
		Prefers = "Defence",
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
	["Bomber"] = {
		UnlockLevel = 2,
		Prefers = "Wall",
		PreferredDamage = 40,
		SplashRadius = 1,
		DiesOnAttack = true,
		Space = 2,
		AnimationId = {},
		[1] = {
			TrainCost = 20,
			TrainTime = 6,
			UpgradeCost = 200,
			UpgradeTime = 20,
			MaxHp = 60,

			Damage = 15,
			WalkSpeed = 5,
			Range = 1,
			AttackCooldown = 5,
		},
	},
	["Archer"] = {
		UnlockLevel = 1,
		AnimationId = {},
		[1] = {
			TrainCost = 12,
			TrainTime = 4,
			UpgradeCost = 200,
			UpgradeTime = 20,
			MaxHp = 70,

			Damage = 12,
			WalkSpeed = 3,
			Range = 4,
			AttackCooldown = 10,
		},
	},
	["Wizard"] = {
		UnlockLevel = 3,
		SplashRadius = 1,
		Space = 4,
		AnimationId = {},
		[1] = {
			TrainCost = 60,
			TrainTime = 15,
			UpgradeCost = 400,
			UpgradeTime = 40,
			MaxHp = 130,

			Damage = 35,
			WalkSpeed = 2,
			Range = 3,
			AttackCooldown = 15,
		},
	},
	["Gargoyle"] = {
		UnlockLevel = 4,
		IsFlying = true,
		Space = 3,
		AnimationId = {},
		[1] = {
			TrainCost = 50,
			TrainTime = 12,
			UpgradeCost = 500,
			UpgradeTime = 60,
			MaxHp = 150,

			Damage = 30,
			WalkSpeed = 3,
			Range = 1,
			AttackCooldown = 10,
		},
	},
}

local GROWTH = { TrainCost = 1.3, UpgradeCost = 3, UpgradeTime = 5, MaxHp = 1.2, Damage = 1.2 }
local MAX_LEVEL = 5

UnitConfig.ALL = {} :: { number } -- UnitEnum ทุกชนิด เรียงตามเลข
for unitType, unitData in Units do
	growLevels(unitData, GROWTH, MAX_LEVEL)
	table.insert(UnitConfig.ALL, GameEnum:GetUnitTypeIdByName(unitType))
end
table.sort(UnitConfig.ALL)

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

function UnitConfig.SpaceOf(unitEnum: number): number
	local unitData = Units[GameEnum:GetUnitTypeById(unitEnum)]
	return if unitData then unitData.Space or 1 else 1
end

function UnitConfig:GetUnitData(unitType: string): UnitData?
	return Units[unitType]
end

return UnitConfig
