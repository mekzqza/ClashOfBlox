--!strict
--[[
    ไอเทม: ได้จากการ raid ที่มีดาว แล้วใส่ให้ทหารหนึ่งชนิด ทุกตัวของชนิดนั้นเก่งขึ้นตาม Bonus
    มีอย่างละชิ้น ใส่ได้ทีละที่ เจอชิ้นเดิมอีก = ชิ้นนั้นขึ้น level
    เพิ่มไอเทม = เพิ่มหนึ่งช่องในตาราง Items และไอคอนชื่อเดียวกันใน Icons.luau
]]
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local GameEnum = require(ReplicatedStorage.Shared.GameEnum)
local UnitConfig = require(ReplicatedStorage.Shared.UnitConfig)

local ItemConfig = {}

export type Kind = "Weapon" | "Armor" | "Boots" | "Charm"
-- % ที่เพิ่ม: พลังชีวิต ดาเมจ ความเร็วเดิน ความเร็วตี
export type Bonus = { Hp: number?, Damage: number?, Speed: number?, Haste: number? }
export type Item = { Kind: Kind, Bonus: Bonus } -- Bonus ของ level 1

-- ในเซฟ: key = ชื่อไอเทม; On = ชื่อทหารที่ใส่อยู่
export type Owned = { [string]: { Level: number, On: string? } }

local Items: { [string]: Item } = {
	IronSword = { Kind = "Weapon", Bonus = { Damage = 10 } },
	Trident = { Kind = "Weapon", Bonus = { Damage = 6, Haste = 6 } },
	FireStaff = { Kind = "Weapon", Bonus = { Haste = 12 } },
	IronShield = { Kind = "Armor", Bonus = { Hp = 12 } },
	RoyalCrown = { Kind = "Armor", Bonus = { Hp = 7, Damage = 6 } },
	DragonScale = { Kind = "Armor", Bonus = { Hp = 7, Haste = 6 } },
	LeatherBoots = { Kind = "Boots", Bonus = { Speed = 18 } },
	SwiftShoes = { Kind = "Boots", Bonus = { Speed = 10, Haste = 6 } },
	IceSkates = { Kind = "Boots", Bonus = { Speed = 10, Damage = 6 } },
	LuckyClover = { Kind = "Charm", Bonus = { Haste = 10 } },
	RubyRing = { Kind = "Charm", Bonus = { Damage = 7, Hp = 4 } },
	GoldenBell = { Kind = "Charm", Bonus = { Hp = 7, Speed = 8 } },
}
ItemConfig.MAX_LEVEL = 5

ItemConfig.ALL = {} :: { string } -- เรียงตามชนิดแล้วตามชื่อ
for name in Items do
	table.insert(ItemConfig.ALL, name)
end
ItemConfig.KINDS = { "Weapon", "Armor", "Boots", "Charm" } :: { string }
table.sort(ItemConfig.ALL, function(a, b)
	local kindA, kindB = table.find(ItemConfig.KINDS, Items[a].Kind), table.find(ItemConfig.KINDS, Items[b].Kind)
	return if kindA == kindB then a < b else (kindA :: number) < (kindB :: number)
end)

function ItemConfig.Get(name: string): Item?
	return Items[name]
end

-- level 5 = สามเท่าของ level 1
function ItemConfig.BonusOf(name: string, level: number): Bonus
	local bonus: any = {}
	for stat, percent in Items[name].Bonus :: any do
		bonus[stat] = percent * (level + 1) // 2
	end
	return bonus
end

-- ช่องใส่ของของทหารชนิดนี้; "Any" = ใส่ชนิดไหนก็ได้
function ItemConfig.Slots(unitType: string): { string }
	local unitData = UnitConfig:GetUnitData(unitType)
	if not unitData or unitData.Spell or unitData.UnlockLevel == math.huge then
		return {}
	elseif unitData.IsPlayer then
		return ItemConfig.KINDS
	end
	return if unitData.IsHero then { "Weapon", "Armor" } else { "Any" }
end

-- ช่องที่ชิ้นนี้ลงได้; nil = ใส่ไม่ได้
function ItemConfig.SlotOf(unitType: string, name: string): string?
	local item = Items[name]
	for _, slot in ItemConfig.Slots(unitType) do
		if item and (slot == "Any" or slot == item.Kind) then
			return slot
		end
	end
	return nil
end

-- ของที่ทหารชนิดนี้ใส่อยู่: ช่อง → ชื่อไอเทม
function ItemConfig.WornBy(owned: Owned, unitType: string): { [string]: string }
	local worn = {}
	for name, item in owned do
		local slot = if item.On == unitType then ItemConfig.SlotOf(unitType, name) else nil
		if slot then
			worn[slot] = name
		end
	end
	return worn
end

-- ของที่ raid นี้จะเจอ: โอกาสเท่ากันทุกชิ้นที่ยังขึ้น level ได้; nil = สูงสุดครบทุกชิ้นแล้ว
function ItemConfig.Find(owned: Owned): string?
	local open: { string } = {}
	for _, name in ItemConfig.ALL do
		if not owned[name] or owned[name].Level < ItemConfig.MAX_LEVEL then
			table.insert(open, name)
		end
	end
	return if #open > 0 then open[math.random(#open)] else nil
end

-- "Iron Sword"
ItemConfig.Display = GameEnum.Display

return ItemConfig
