--!strict
--[[
    หน้าของทหารหนึ่งชนิดในหน้าต่างกองทัพ (ฝั่ง client เท่านั้น): ตัวมันอยู่ทางซ้าย สิ่งที่จัดการได้อยู่ทางขวา
    ทุกอย่างอ่านจากเซฟ กดปุ่มแล้วขอ server เสมอ (KitService)
]]
local GuiService = game:GetService("GuiService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Army = require(ReplicatedStorage.Shared.Army)
local BaseStats = require(ReplicatedStorage.Shared.BaseStats)
local GameEnum = require(ReplicatedStorage.Shared.GameEnum)
local SkillConfig = require(ReplicatedStorage.Shared.SkillConfig)
local UnitConfig = require(ReplicatedStorage.Shared.UnitConfig)
local Events = require(ReplicatedStorage.Shared.Events)
local EventBus = require(ReplicatedStorage.SystemsShared.EventBus)
local Sounds = require(ReplicatedStorage.Utils.Sounds)
local Ui = require(ReplicatedStorage.Utils.Ui)
local upgradeRow = require(ReplicatedStorage.Utils.UpgradeRow)

local UnitPage = { WIDTH = 940 } -- ของหน้าต่าง
local CARD_WIDTH, GAP = 128, 10
local SIDE = Ui.rowWidth(UnitPage.WIDTH) - CARD_WIDTH - GAP -- ที่ที่เหลือข้างการ์ดใหญ่
local SPINS = 14 -- สุ่มสกิล: กรอบทองวิ่งผ่านกี่ใบก่อนหยุด

local RARITY_COLORS: { [string]: Color3 } = {
	Common = Ui.COLORS.Green,
	Rare = Ui.COLORS.Blue,
	Epic = Ui.COLORS.Aethers,
	Legendary = Ui.COLORS.Gold,
}
local COMMANDER = GameEnum:GetUnitTypeIdByName("Commander")
local COMMANDER_SKILLS: { string } = {}
for _, name in SkillConfig.ALL do
	if SkillConfig.CasterOf(name) == "Commander" then
		table.insert(COMMANDER_SKILLS, name)
	end
end

local open: number? = nil -- UnitEnum ที่เปิดอยู่; nil = ไม่ได้เปิดหน้านี้
local pickedSkill = COMMANDER_SKILLS[1]

function UnitPage.Open(unitEnum: number)
	open = unitEnum
	Ui.refresh()
end

function UnitPage.Close()
	open = nil
end

function UnitPage.Title(): string?
	return if open then GameEnum.Display(GameEnum:GetUnitTypeById(open)) else nil
end

local function levelOf(save: any, unitEnum: number): number
	return Army.LevelOf(save.TroopLevels or {}, unitEnum, workspace:GetServerTimeNow())
end

-- เช่น "Hero Camp level 3"; nil = ไม่ขาดอะไร
local function missing(save: any, unitEnum: number, level: number): string?
	local buildingType, needed = Army.Needs(unitEnum, level)
	local has = BaseStats.LevelOf(save.PlayerBuildings or {}, buildingType)
	return if needed > has then `{GameEnum.Display(buildingType)} level {needed}` else nil
end

-- ── สกิล ─────────────────────────────────────────────────────────

local function askSkill(action: string, name: string): () -> ()
	return function()
		EventBus:Emit(Events.C2S_SKILL_ACTION, { Action = action, Skill = name })
	end
end

-- ชื่อช่องเดียวกับ STATS ใน UpgradeRow
local function numbers(name: string, level: number): any
	local data = SkillConfig.LevelData(name, level)
	return data
		and {
			Damage = data.Damage,
			Heal = data.Heal,
			Boost = data.Boost,
			Count = data.Count,
			Seconds = if data.Duration > 1 then data.Duration / 10 else nil,
			UpgradeCost = data.UpgradeCost,
		}
end

local function skillRow(save: any, name: string): Ui.Row
	local skill = SkillConfig.Get(name) :: SkillConfig.Skill
	local owned: SkillConfig.Owned = save.Skills or {}
	local level = SkillConfig.LevelOf(owned, name)
	local row = upgradeRow({
		Name = SkillConfig.Display(name),
		Picture = Ui.skill(name, level),
		Text = skill.Description,
		Level = level,
		Now = if level > 0 then numbers(name, level) else nil,
		Next = numbers(name, level + 1),
		DoneAt = 0,
		Resource = Army.RESOURCE,
		Needs = missing(save, GameEnum:GetUnitTypeIdByName(SkillConfig.CasterOf(name) :: string), level + 1),
		OnUpgrade = askSkill("Upgrade", name),
		OnFinishNow = function() end, -- สกิลเสร็จทันที ไม่มีอะไรให้เร่ง
	})
	if level == 0 then
		row.Title = `{SkillConfig.Display(name)}, not found yet`
		row.Buttons = nil
	elseif skill.Rarity then
		local isOn = owned[name].IsOn
		local free = SkillConfig.Slots(levelOf(save, COMMANDER)) - SkillConfig.CountOn(owned)
		local buttons: { Ui.Button } = row.Buttons or {} -- ไม่มี = level สูงสุดแล้ว
		table.insert(buttons, 1, {
			Text = if isOn then "Unequip" else "Equip",
			Color = if isOn then Ui.COLORS.Red else Ui.COLORS.Blue,
			WhyNot = if isOn or free > 0 then nil else "Unequip another skill first",
			OnClick = askSkill("Carry", name),
		})
		row.Buttons = buttons
	end
	return row
end

-- 17%, 7.5%
local function percent(chance: number): string
	return `{if chance >= 0.1 then math.round(chance * 100) else math.round(chance * 1000) / 10}%`
end

local function skillCard(save: any, name: string, chance: number?): Ui.Card
	local skill = SkillConfig.Get(name) :: SkillConfig.Skill
	local owned: SkillConfig.Owned = save.Skills or {}
	local level = SkillConfig.LevelOf(owned, name)
	return {
		Name = name,
		Shape = "Small",
		Title = SkillConfig.Display(name),
		Picture = Ui.skill(name, level),
		Color = RARITY_COLORS[skill.Rarity :: string],
		Level = if level > 0 then level else nil,
		Count = if chance then percent(chance) else nil,
		Badge = if owned[name] and owned[name].IsOn then "On" else nil,
		IsOff = level == 0,
		IsPicked = name == pickedSkill,
		OnClick = function()
			pickedSkill = name
			Ui.refresh()
		end,
	}
end

local function rollRow(save: any, odds: { [string]: number }): Ui.Row
	local roll = Ui.buy("Roll", "Orbs", SkillConfig.ROLL_PRICE, askSkill("Roll", ""))
	local needed = missing(save, COMMANDER, 1)
	if needed then
		roll.WhyNot = `You need {needed} first`
	elseif not next(odds) then
		roll.WhyNot = "You have every skill at the highest level"
	end
	return {
		Picture = { Icon = "Skills" },
		Title = "Roll a skill",
		Text = "The number on a card is its chance. Find a skill again and it goes up one level.",
		Amounts = { { Icon = "Orbs", Text = `{Ui.money.Orbs} Orbs. Every star in a raid gives one.` } },
		Buttons = { roll },
	}
end

local function commanderSkillRows(save: any): { Ui.Row }
	local owned: SkillConfig.Owned = save.Skills or {}
	local odds = SkillConfig.Odds(owned)
	local cards: { Ui.Card } = {}
	for _, name in COMMANDER_SKILLS do
		table.insert(cards, skillCard(save, name, odds[name]))
	end
	return {
		rollRow(save, odds),
		{ Cards = cards, Well = "" },
		skillRow(save, pickedSkill),
		{
			IsTitle = true,
			Text = `Equipped: {SkillConfig.CountOn(owned)} of {SkillConfig.Slots(levelOf(save, COMMANDER))}. `
				.. "In a raid, drop your Commander, then tap a skill card. Each one works once.",
		},
	}
end

-- ฮีโร่มีสกิลเดียว ติดตัวมาแต่แรก ไม่ต้องสุ่มและไม่ต้องใส่
local function heroSkillRows(save: any, hero: number): { Ui.Row }
	local unitType = GameEnum:GetUnitTypeById(hero)
	local rows: { Ui.Row } = {}
	for _, name in SkillConfig.ALL do
		if (SkillConfig.Get(name) :: SkillConfig.Skill).Hero == unitType then
			table.insert(rows, skillRow(save, name))
		end
	end
	table.insert(rows, {
		IsTitle = true,
		Text = `In a raid, drop the {GameEnum.Display(unitType)}, then tap the card again to use the skill. It works once.`,
	})
	return rows
end

-- จำนวนครั้งที่สุ่มได้ตอนนี้: จุดแดงบนแท็บและบนปุ่มกองทัพ
function UnitPage.Rolls(save: any): number
	local canRoll = save and not missing(save, COMMANDER, 1) and next(SkillConfig.Odds(save.Skills or {})) ~= nil
	return if canRoll then (save.Orbs or 0) // SkillConfig.ROLL_PRICE else 0
end

-- server สุ่มเสร็จแล้ว กรอบทองที่วิ่งเป็นแค่ภาพ; สุ่มซ้อนกัน = ภาพเก่าหยุด
local spin = 0
EventBus:On(Events.S2C_SKILL_ROLLED, function(data)
	spin += 1
	local mine = spin
	if not GuiService.ReducedMotionEnabled then
		for step = 1, SPINS do
			pickedSkill = COMMANDER_SKILLS[math.random(#COMMANDER_SKILLS)]
			Sounds.play("Click")
			Ui.refresh()
			task.wait(0.05 + step * 0.008) -- ช้าลงเรื่อยๆ
			if mine ~= spin then
				return
			end
		end
	end
	pickedSkill = data.Skill
	Ui.refresh()
	local name = SkillConfig.Display(data.Skill)
	Ui.toast(if data.Level == 1 then `New skill: {name}!` else `{name} is now level {data.Level}!`)
	Sounds.play("Win")
end)

-- ── ทั้งหน้า ─────────────────────────────────────────────────────

local function bigCard(save: any, unitEnum: number): Ui.Card
	local unitType = GameEnum:GetUnitTypeById(unitEnum)
	local level = levelOf(save, unitEnum)
	local description = (UnitConfig:GetUnitData(unitType) :: UnitConfig.UnitData).Description
	return {
		Name = `Big {unitType}`,
		Shape = "Tall",
		Title = GameEnum.Display(unitType),
		Picture = Ui.picture("Units", unitType, level),
		Color = Ui.COLORS.Aethers,
		Level = level,
		OnClick = function()
			Ui.toast(description)
		end,
	}
end

-- nil = ไม่ได้เปิดหน้านี้
function UnitPage.Rows(save: any): { Ui.Row }?
	local unitEnum = open
	if not unitEnum then
		return nil
	end
	local isCommander = unitEnum == COMMANDER
	local tabs = Ui.tabs({ "Skills" }, "Skills", function() end)
	for _, tab in tabs.Tabs :: { Ui.Tab } do
		tab.Badge = if isCommander then UnitPage.Rolls(save) else nil
	end
	local back: Ui.Button = {
		Text = "Back",
		Color = Ui.COLORS.Blue,
		OnClick = function()
			UnitPage.Close()
			Ui.refresh()
		end,
	}
	local left: { Ui.Row } = { { Cards = { bigCard(save, unitEnum) } }, { Buttons = { back } } }
	return {
		tabs,
		{
			Columns = {
				{ Width = CARD_WIDTH, Rows = left },
				{
					Width = SIDE,
					Rows = if isCommander then commanderSkillRows(save) else heroSkillRows(save, unitEnum),
				},
			},
		},
	}
end

return UnitPage
