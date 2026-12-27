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

	Damage: number?, -- เวทมนตร์: ดาเมจต่อตึกทุกหลังในวง
	-- ทหารต้องมีครบ เวทมนตร์ไม่ใช้
	MaxHp: number?,
	WalkSpeed: number?, -- ช่องต่อวินาที
	Range: number?,
	AttackCooldown: number?, -- tick ต่อการตี 1 ครั้ง (10 tick = 1 วินาที)
	-- เวทมนตร์
	Heal: number?, -- HP ต่อวินาทีของทหารในวง
	Boost: number?, -- % ดาเมจและความเร็วที่เพิ่มให้ทหารในวง
	-- ฮีโร่
	RecoverTime: number?, -- วินาทีที่ต้องพักหลังถูกวาง
}

-- แอนิเมชันที่อัปโหลดแล้ว: 1 = Idle, 2 = Moving, 3 = Attacking, 4 = Dead
-- ไม่ใส่ = ใช้คลิปใน Assets.UnitsAnimations (ดู UnitController)
export type AnimationId = { [number]: string }

-- เรียก Unit มาครั้งละ Count ตัวทุก Every tick ตั้งแต่ลงสนาม แต่มีชีวิตอยู่พร้อมกันไม่เกิน Max; level เท่าคนเรียก
export type Summons = { Unit: string, Count: number, Every: number, Max: number }

export type UnitData = {
	UnlockLevel: number, -- ต้องมี SummonAltar level นี้ถึงฝึกได้ (ฮีโร่: HeroCamp); 0 = ฝึกได้เลย, math.huge = ฝึกไม่ได้ มีแต่คนเรียกมา
	AnimationId: AnimationId,
	Description: string,
	IsHero: boolean?, -- มีตัวเดียว ไม่ต้องฝึก ไม่กินที่ ไม่หมดไป แค่ต้องพักฟื้น
	IsPlayer: boolean?, -- ฮีโร่ที่เป็นตัวผู้เล่นเอง: หน้าตาคืออวตาร และเลือกสกิลเองได้
	Spell: { Radius: number, Duration: number }?, -- มี = เป็นเวทมนตร์: วงกว้างกี่ช่อง อยู่นานกี่ tick

	-- นิสัยของทหารชนิดนี้ เหมือนกันทุก level (ไม่ใส่ = ไม่มี)
	Prefers: BuildingConfig.Category?, -- ไปตีตึกหมวดนี้ก่อน หมดแล้วค่อยตีอย่างอื่น
	PreferredDamage: number?, -- คูณดาเมจกับตึกหมวดที่ชอบ
	SplashRadius: number?, -- โดนตึกทุกหลังในระยะนี้ (ช่อง) รอบจุดที่ตี
	DiesOnAttack: boolean?, -- ตีได้ครั้งเดียว
	Space: number?, -- ที่ในกองทัพ; ไม่ใส่ = 1
	IsFlying: boolean?, -- บินตรงไปหาเป้า ข้ามกำแพงและตึก
	Look: BuildingConfig.Look?, -- หน้าตาของการตี ไม่ใส่ = ชกหรือฟาดธรรมดา
	Summons: Summons?,

	[number]: UnitLevelData, -- เขียนแค่ level 1 ที่เหลือคิดจาก GROWTH
}

local Units: { [string]: UnitData } = {
	["Goblin"] = {
		UnlockLevel = 0,
		Description = "Runs to mines, storages and the Nexus. Double damage there.",
		Prefers = "Resources",
		PreferredDamage = 2,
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
		Description = "Attacks the nearest building.",
		Look = "Slash",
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
		Description = "Tough but slow. Goes for defences first.",
		Prefers = "Defence",
		AnimationId = {},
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
		Description = "Blows a hole in a wall, and dies.",
		Look = "Bomb",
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
		Description = "Shoots from far away, also over walls.",
		Look = "Arrow",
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
		Description = "Hits buildings that stand close together.",
		Look = "Magic",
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
		Description = "Flies over walls. Many defences can't hit it.",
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
	["Ogre"] = {
		UnlockLevel = 4,
		Description = "Huge and very tough. Its club also hits what stands next to the target.",
		SplashRadius = 1,
		Space = 6,
		AnimationId = {},
		[1] = {
			TrainCost = 110,
			TrainTime = 35,
			UpgradeCost = 600,
			UpgradeTime = 60,
			MaxHp = 1500,

			Damage = 100,
			WalkSpeed = 1,
			Range = 1,
			AttackCooldown = 20,
		},
	},
	["Airship"] = {
		UnlockLevel = 3,
		Description = "Flies to the defences first and drops bombs on them.",
		Look = "Cannon",
		Prefers = "Defence",
		SplashRadius = 1,
		IsFlying = true,
		Space = 5,
		AnimationId = {},
		[1] = {
			TrainCost = 70,
			TrainTime = 20,
			UpgradeCost = 400,
			UpgradeTime = 40,
			MaxHp = 350,

			Damage = 140,
			WalkSpeed = 2,
			Range = 0, -- ทิ้งระเบิดจากเหนือหัวเป้า
			AttackCooldown = 30,
		},
	},
	["Wyvern"] = {
		UnlockLevel = 5,
		Description = "Flies, and its fire burns buildings that stand close together.",
		Look = "Beam",
		SplashRadius = 1,
		IsFlying = true,
		Space = 10,
		AnimationId = {},
		[1] = {
			TrainCost = 250,
			TrainTime = 60,
			UpgradeCost = 800,
			UpgradeTime = 90,
			MaxHp = 1200,

			Damage = 110,
			WalkSpeed = 3,
			Range = 2,
			AttackCooldown = 15,
		},
	},
	["Golem"] = {
		UnlockLevel = 5,
		Description = "The toughest of all. Slowly walks to the defences and lets them shoot at it.",
		Prefers = "Defence",
		Space = 12,
		AnimationId = {},
		[1] = {
			TrainCost = 280,
			TrainTime = 80,
			UpgradeCost = 1000,
			UpgradeTime = 120,
			MaxHp = 4500,

			Damage = 60,
			WalkSpeed = 1,
			Range = 1,
			AttackCooldown = 20,
		},
	},
	["Witch"] = {
		UnlockLevel = 5,
		Description = "Calls Skeletons from the ground again and again. Keep her behind the others.",
		Look = "Magic",
		Summons = { Unit = "Skeleton", Count = 2, Every = 70, Max = 6 },
		Space = 12,
		AnimationId = {},
		[1] = {
			TrainCost = 270,
			TrainTime = 70,
			UpgradeCost = 1000,
			UpgradeTime = 120,
			MaxHp = 300,

			Damage = 50,
			WalkSpeed = 2,
			Range = 3,
			AttackCooldown = 10,
		},
	},
	["Skeleton"] = {
		UnlockLevel = math.huge,
		Description = "Called by the Witch. Weak alone, dangerous together.",
		Look = "Slash",
		AnimationId = {},
		[1] = {
			TrainCost = 0,
			TrainTime = 0,
			UpgradeCost = 0,
			UpgradeTime = 0,
			MaxHp = 50,

			Damage = 10,
			WalkSpeed = 4,
			Range = 1,
			AttackCooldown = 10,
		},
	},
	["Knight"] = {
		UnlockLevel = 2,
		IsHero = true,
		Description = "Hero: joins your raids, rests afterwards, and always guards your base.",
		Look = "Slash",
		AnimationId = {},
		[1] = {
			TrainCost = 0,
			TrainTime = 0,
			UpgradeCost = 500,
			UpgradeTime = 60,
			RecoverTime = 300,
			MaxHp = 800,

			Damage = 60,
			WalkSpeed = 3,
			Range = 1,
			AttackCooldown = 10,
		},
	},
	["CrystalWarden"] = {
		UnlockLevel = 4,
		IsHero = true,
		Description = "Hero: slower than the Knight, but tougher, and the sword also hits buildings next to the target.",
		Look = "Slash",
		SplashRadius = 1,
		AnimationId = {},
		[1] = {
			TrainCost = 0,
			TrainTime = 0,
			UpgradeCost = 900,
			UpgradeTime = 90,
			RecoverTime = 420,
			MaxHp = 1300,

			Damage = 75,
			WalkSpeed = 2,
			Range = 1,
			AttackCooldown = 12,
		},
	},

	["Commander"] = {
		UnlockLevel = 3,
		IsHero = true,
		IsPlayer = true,
		Description = "This is you! Stronger than any hero, with room for four items and the skills that you choose.",
		Look = "Slash",
		AnimationId = {},
		[1] = {
			TrainCost = 0,
			TrainTime = 0,
			UpgradeCost = 1000,
			UpgradeTime = 90,
			RecoverTime = 480,
			MaxHp = 1500,

			Damage = 90,
			WalkSpeed = 3,
			Range = 1,
			AttackCooldown = 10,
		},
	},

	-- เวทมนตร์: ฝึกในคิวเดียวกับทหาร อยู่ใน Spell Forge วางตรงไหนของสนามก็ได้ ใช้แล้วหมดไป
	["Lightning"] = {
		UnlockLevel = 2,
		Description = "Spell: damages every building in a small circle.",
		Spell = { Radius = 2, Duration = 1 },
		Space = 5,
		AnimationId = {},
		[1] = { TrainCost = 80, TrainTime = 30, UpgradeCost = 300, UpgradeTime = 30, Damage = 150 },
	},
	["Healing"] = {
		UnlockLevel = 3,
		Description = "Spell: heals troops in the circle for 10 seconds.",
		Spell = { Radius = 4, Duration = 100 },
		Space = 5,
		AnimationId = {},
		[1] = { TrainCost = 80, TrainTime = 30, UpgradeCost = 400, UpgradeTime = 40, Heal = 16 },
	},
	["Rage"] = {
		UnlockLevel = 4,
		Description = "Spell: troops in the circle run faster and hit harder for 8 seconds.",
		Spell = { Radius = 4, Duration = 80 },
		Space = 5,
		AnimationId = {},
		[1] = { TrainCost = 100, TrainTime = 30, UpgradeCost = 500, UpgradeTime = 60, Boost = 50 },
	},
}

local GROWTH = {
	TrainCost = 1.3,
	UpgradeCost = 3,
	UpgradeTime = 5,
	MaxHp = 1.2,
	Damage = 1.2,
	Heal = 1.2,
	Boost = 1.2,
	RecoverTime = 1.3,
}
UnitConfig.MAX_LEVEL = 5

UnitConfig.ALL = {} :: { number } -- UnitEnum ทุกชนิดที่ผู้เล่นมีได้ เรียงตามเลข (ไม่มีตัวที่มีแต่คนเรียกมา)
for unitType, unitData in Units do
	growLevels(unitData, GROWTH, UnitConfig.MAX_LEVEL)
	if unitData.UnlockLevel < math.huge then
		table.insert(UnitConfig.ALL, GameEnum:GetUnitTypeIdByName(unitType))
	end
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

-- nil = เป็นทหาร ไม่ใช่เวทมนตร์
function UnitConfig.SpellOf(unitEnum: number): { Radius: number, Duration: number }?
	local unitData = Units[GameEnum:GetUnitTypeById(unitEnum)]
	return if unitData then unitData.Spell else nil
end

function UnitConfig.IsHero(unitEnum: number): boolean
	local unitData = Units[GameEnum:GetUnitTypeById(unitEnum)]
	return unitData ~= nil and unitData.IsHero == true
end

function UnitConfig.SpaceOf(unitEnum: number): number
	local unitData = Units[GameEnum:GetUnitTypeById(unitEnum)]
	return if unitData then unitData.Space or 1 else 1
end

function UnitConfig:GetUnitData(unitType: string): UnitData?
	return Units[unitType]
end

return UnitConfig
