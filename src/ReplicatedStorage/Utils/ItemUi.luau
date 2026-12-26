--!strict
-- ไอเทมบนหน้าจอ (ฝั่ง client เท่านั้น): การ์ด แถวรายละเอียด และคำขอใส่ ใช้ทั้งในหน้าของทหารและในกระเป๋า
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local GameEnum = require(ReplicatedStorage.Shared.GameEnum)
local ItemConfig = require(ReplicatedStorage.Shared.ItemConfig)
local UnitConfig = require(ReplicatedStorage.Shared.UnitConfig)
local Events = require(ReplicatedStorage.Shared.Events)
local EventBus = require(ReplicatedStorage.SystemsShared.EventBus)
local Ui = require(ReplicatedStorage.Utils.Ui)

local STATS = {
	{ Key = "Damage", Name = "damage", Icon = "Damage" },
	{ Key = "Hp", Name = "HP", Icon = "HP" },
	{ Key = "Haste", Name = "attack speed", Icon = "Haste" },
	{ Key = "Speed", Name = "walking speed", Icon = "Speed" },
}

local ItemUi = {}
ItemUi.HOW = "Win a star in a raid to find one."

-- unitEnum = 0: ถอดเก็บ
function ItemUi.Wear(name: string, unitEnum: number)
	EventBus:Emit(Events.C2S_WEAR_ITEM, { Item = name, UnitEnum = unitEnum })
end

-- ฮีโร่มีตัวเดียว ทหารใส่แล้วได้ทุกตัว
local function usedBy(unitType: string): string
	local isHero = UnitConfig.IsHero(GameEnum:GetUnitTypeIdByName(unitType))
	return `Your {GameEnum.Display(unitType)}{if isHero then " uses" else "s use"} it.`
end

-- here = ชนิดทหารที่กำลังดูอยู่: ชิ้นที่ตัวอื่นใส่อยู่จะบอกว่า Used; nil = ดูในกระเป๋า
function ItemUi.Card(save: any, name: string, here: string?, isPicked: boolean, onClick: () -> ()): Ui.Card
	local item = (save.Items or {})[name]
	local on: string? = item and item.On
	local isHere = on ~= nil and (not here or on == here)
	return {
		Name = name,
		Shape = "Small",
		Title = ItemConfig.Display(name),
		Picture = { Icon = name },
		Color = if isHere then Ui.COLORS.Green else Ui.COLORS.Blue,
		Level = item and item.Level,
		Badge = if isHere then "On" elseif on then "Used" else nil,
		IsOff = not item,
		IsPicked = isPicked,
		OnClick = onClick,
	}
end

function ItemUi.Row(save: any, name: string, buttons: { Ui.Button }): Ui.Row
	local item = (save.Items or {})[name]
	local level = if item then item.Level else 0
	local bonus: any = ItemConfig.BonusOf(name, math.max(level, 1))
	local amounts: { Ui.Amount } = {}
	for _, stat in STATS do
		if bonus[stat.Key] then
			table.insert(amounts, { Icon = stat.Icon, Text = `+{bonus[stat.Key]}% {stat.Name}` })
		end
	end
	local isHighest = level >= ItemConfig.MAX_LEVEL
	local status = if not item
		then ItemUi.HOW
		else (if item.On then usedBy(item.On) else "Nobody uses it.") .. (if isHighest
			then ""
			else " Find it again for the next level.")
	return {
		Picture = { Icon = name },
		Title = ItemConfig.Display(name) .. (if not item
			then ", not found yet"
			elseif isHighest then `, level {level} (highest)`
			else `, level {level}`),
		Text = `{(ItemConfig.Get(name) :: ItemConfig.Item).Kind}. {status}`,
		Amounts = amounts,
		Buttons = buttons,
	}
end

return ItemUi
