--!strict
--[[
    สกิล: เวทมนตร์ที่ฮีโร่ปล่อยตรงที่ตัวเองยืนอยู่ ใช้ได้ครั้งเดียวต่อ raid (Simulation.UseSkill)
    - มี Hero   = สกิลประจำตัวของฮีโร่ตัวนั้น มีมาแต่แรก
    - มี Rarity = ของแม่ทัพ (Commander) ต้องสุ่มได้มาก่อน แล้วเลือกว่าจะพกอันไหน
    เพิ่มสกิล = เพิ่มหนึ่งช่องในตาราง Skills และไอคอนชื่อเดียวกันใน Icons.luau (ตัวที่เรียกทหารใช้รูปทหาร)
]]
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local GameEnum = require(ReplicatedStorage.Shared.GameEnum)
local growLevels = require(ReplicatedStorage.Shared.LevelGrowth)

local SkillConfig = {}

export type Level = {
	UpgradeCost: number, -- ราคาของการขึ้นมา level นี้ จ่ายเป็น Army.RESOURCE
	Duration: number, -- tick ที่วงอยู่ (10 = 1 วินาที)
	Damage: number?, -- ต่อ tick ใส่ตึกทุกหลังในวง
	Heal: number?, -- HP ต่อวินาทีของทหารในวง
	Boost: number?, -- % ดาเมจและความเร็วของทหารในวง
	Count: number?, -- เรียกทหารมากี่ตัว
}
export type Skill = {
	Hero: string?,
	Rarity: string?,
	Description: string,
	Look: ("Lightning" | "Meteor" | "Healing" | "Rage" | "Frost" | "Shield")?, -- ภาพของวง; nil = มีแต่ทหารที่โผล่มา
	Radius: number, -- ช่อง
	Shield: boolean?, -- ทหารในวงไม่เจ็บ
	Freeze: boolean?, -- ป้อมในวงไม่ยิง
	Summon: string?, -- ชนิดทหารที่เรียกมา level เท่าสกิล
	[number]: Level, -- เขียนแค่ level 1 ที่เหลือคิดจาก GROWTH
}

-- ในเซฟ: key = ชื่อสกิล; IsOn = แม่ทัพพกไปรบ
export type Owned = { [string]: { Level: number, IsOn: boolean? } }

local COST = 300
local Skills: { [string]: Skill } = {
	-- ── ฮีโร่ ──
	CallToArms = {
		Hero = "Knight",
		Description = "Calls Barbarians to fight at his side.",
		Summon = "Barbarian",
		Radius = 0,
		[1] = { UpgradeCost = COST, Duration = 1, Count = 6 },
	},
	CrystalShield = {
		Hero = "CrystalWarden",
		Description = "Nobody near the Warden can be hurt for a few seconds.",
		Look = "Shield",
		Radius = 4,
		Shield = true,
		[1] = { UpgradeCost = COST, Duration = 40 },
	},

	-- ── แม่ทัพ ──
	ThunderFist = {
		Rarity = "Common",
		Description = "Lightning hits every building around you.",
		Look = "Lightning",
		Radius = 3,
		[1] = { UpgradeCost = COST, Duration = 1, Damage = 250 },
	},
	FirstAid = {
		Rarity = "Common",
		Description = "Heals the troops around you, and yourself.",
		Look = "Healing",
		Radius = 4,
		[1] = { UpgradeCost = COST, Duration = 60, Heal = 40 },
	},
	WarDrums = {
		Rarity = "Common",
		Description = "Troops around you run faster and hit harder.",
		Look = "Rage",
		Radius = 4,
		[1] = { UpgradeCost = COST, Duration = 80, Boost = 40 },
	},
	GoblinGang = {
		Rarity = "Rare",
		Description = "Calls Goblins, who run to mines and storages.",
		Summon = "Goblin",
		Radius = 0,
		[1] = { UpgradeCost = COST, Duration = 1, Count = 6 },
	},
	FrostRing = {
		Rarity = "Rare",
		Description = "Freezes the defences around you. They can't shoot.",
		Look = "Frost",
		Radius = 6,
		Freeze = true,
		[1] = { UpgradeCost = COST, Duration = 40 },
	},
	SkyStrike = {
		Rarity = "Epic",
		Description = "Calls Gargoyles, who fly over walls.",
		Summon = "Gargoyle",
		Radius = 0,
		[1] = { UpgradeCost = COST, Duration = 1, Count = 3 },
	},
	WallBreakers = {
		Rarity = "Epic",
		Description = "Calls Bombers, who blow a hole in the nearest wall.",
		Summon = "Bomber",
		Radius = 0,
		[1] = { UpgradeCost = COST, Duration = 1, Count = 4 },
	},
	Meteor = {
		Rarity = "Legendary",
		Description = "A burning rock falls on everything around you.",
		Look = "Meteor",
		Radius = 5,
		[1] = { UpgradeCost = COST, Duration = 1, Damage = 650 },
	},
	DragonCall = {
		Rarity = "Legendary",
		Description = "Calls a Wyvern. Its fire burns buildings that stand close together.",
		Summon = "Wyvern",
		Radius = 0,
		[1] = { UpgradeCost = COST, Duration = 1, Count = 1 },
	},
}
local GROWTH = { UpgradeCost = 2.5, Duration = 1.1, Damage = 1.25, Heal = 1.2, Boost = 1.15, Count = 1.25 }
SkillConfig.MAX_LEVEL = 5

-- โอกาสของแต่ละระดับ แบ่งเท่ากันในระดับเดียวกัน; Common ได้ส่วนที่เหลือ
SkillConfig.RARITIES = { "Common", "Rare", "Epic", "Legendary" }
local SHARE: { [string]: number } = { Rare = 0.6, Epic = 0.3, Legendary = 0.1 } -- ของ RareChance

--[[
    Moonstones ได้จากดาวในการ raid และจาก Moon Rock ที่งอกในฐาน ห้ามขายด้วย Gems หรือเงินจริง:
    ของสุ่มที่ซื้อได้มีกฎของ Roblox (ต้องเช็ค PolicyService ของแต่ละประเทศก่อน) ของที่ได้จากการเล่นไม่มี
]]
SkillConfig.ROLL_PRICE = 3 -- Moonstones = raid สามดาวหนึ่งครั้ง หรือ Moon Rock หนึ่งก้อน

SkillConfig.ALL = {} :: { string } -- เรียงจากหาง่ายไปหายาก สกิลของฮีโร่อยู่หน้าสุด
for name, skill in Skills do
	growLevels(skill, GROWTH, SkillConfig.MAX_LEVEL)
	table.insert(SkillConfig.ALL, name)
end
table.sort(SkillConfig.ALL, function(a, b)
	local rankA = table.find(SkillConfig.RARITIES, Skills[a].Rarity or "") or 0
	local rankB = table.find(SkillConfig.RARITIES, Skills[b].Rarity or "") or 0
	return if rankA == rankB then a < b else rankA < rankB
end)

function SkillConfig.Get(name: string): Skill?
	return Skills[name]
end

-- ชื่อทหารที่ใช้สกิลนี้; nil = ไม่มีสกิลนี้
function SkillConfig.CasterOf(name: string): string?
	local skill = Skills[name]
	return if skill then skill.Hero or "Commander" else nil
end

-- nil = ไม่มีสกิลนี้ หรือเกิน level สูงสุด
function SkillConfig.LevelData(name: string, level: number): Level?
	local skill = Skills[name]
	return if skill then skill[level] else nil
end

-- level ที่มีอยู่; 0 = ยังไม่ได้มา
function SkillConfig.LevelOf(owned: Owned, name: string): number
	local skill = Skills[name]
	return if owned[name] then owned[name].Level elseif skill and skill.Hero then 1 else 0
end

-- แม่ทัพ level นี้พกสกิลได้กี่อัน: 1, 1, 2, 2, 3
function SkillConfig.Slots(commanderLevel: number): number
	return (commanderLevel + 1) // 2
end

-- level ของแม่ทัพที่เริ่มมีช่องที่ index
function SkillConfig.LevelOfSlot(index: number): number
	return index * 2 - 1
end

function SkillConfig.CountOn(owned: Owned): number
	local count = 0
	for _, skill in owned do
		count += if skill.IsOn then 1 else 0
	end
	return count
end

-- โอกาส (0-1) ที่สุ่มครั้งหน้าจะได้แต่ละสกิล: อันที่สูงสุดแล้วไม่ออกอีก; ว่าง = สูงสุดครบทุกอันแล้ว
-- rareChance = ของ Skill Shrine; หน้าจอโชว์จากตรงนี้ และ server สุ่มจากตรงนี้ จึงตรงกันเสมอ
function SkillConfig.Odds(owned: Owned, rareChance: number): { [string]: number }
	local function weight(rarity: string): number
		return if rarity == "Common" then 100 - rareChance else SHARE[rarity] * rareChance
	end
	local open: { [string]: { string } } = {}
	local total = 0
	for name, skill in Skills do
		local rarity = skill.Rarity
		if rarity and SkillConfig.LevelOf(owned, name) < SkillConfig.MAX_LEVEL then
			if not open[rarity] then
				open[rarity] = {}
				total += weight(rarity)
			end
			table.insert(open[rarity], name)
		end
	end
	local odds: { [string]: number } = {}
	for rarity, names in open do
		for _, name in names do
			odds[name] = weight(rarity) / total / #names
		end
	end
	return odds
end

-- luck = เลขสุ่มตั้งแต่ 0 ถึงไม่เกิน 1; nil = ไม่มีอะไรให้สุ่มแล้ว
function SkillConfig.Roll(owned: Owned, rareChance: number, luck: number): string?
	local odds = SkillConfig.Odds(owned, rareChance)
	local last: string? = nil
	for _, name in SkillConfig.ALL do
		if odds[name] then
			last = name
			luck -= odds[name]
			if luck < 0 then
				break
			end
		end
	end
	return last
end

-- "Thunder Fist"
SkillConfig.Display = GameEnum.Display

return SkillConfig
