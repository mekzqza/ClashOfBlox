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
local Kit = require(ReplicatedStorage.Shared.Kit)
local Simulation = require(ReplicatedStorage.Shared.Simulation)
local SkillConfig = require(ReplicatedStorage.Shared.SkillConfig)
local UnitConfig = require(ReplicatedStorage.Shared.UnitConfig)
local Events = require(ReplicatedStorage.Shared.Events)
local EventBus = require(ReplicatedStorage.SystemsShared.EventBus)
local Sounds = require(ReplicatedStorage.Utils.Sounds)
local Ui = require(ReplicatedStorage.Utils.Ui)
local upgradeRow = require(ReplicatedStorage.Utils.UpgradeRow)

local UnitPage = { WIDTH = 940 } -- ของหน้าต่าง
local TAB = { SKILLS = "Skills", INFO = "Info" } -- ปุ่มในหน้านี้ชื่อ "Upgrade" แล้ว แท็บจึงต้องใช้ชื่ออื่น
local CARD_WIDTH, STATS_WIDTH, GAP = 128, 190, 10
local SIDE = Ui.rowWidth(UnitPage.WIDTH) - CARD_WIDTH - GAP -- ที่ที่เหลือข้างการ์ดใหญ่
local BETTER = Ui.COLORS.Green:Lerp(Ui.COLORS.Ink, 0.3) -- ตัวเลขที่ไอเทมทำให้ดีขึ้น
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
local openTab = ""
local pickedSkill = COMMANDER_SKILLS[1]

local function tabsOf(unitEnum: number): { string }
	return if UnitConfig.IsHero(unitEnum) then { TAB.SKILLS, TAB.INFO } else { TAB.INFO }
end

function UnitPage.Open(unitEnum: number, tab: string?)
	open = unitEnum
	openTab = tab or tabsOf(unitEnum)[1]
	Ui.refresh()
end

function UnitPage.Close()
	open = nil
end

function UnitPage.Title(): string?
	return if open then GameEnum.Display(GameEnum:GetUnitTypeById(open)) else nil
end

function UnitPage.LevelOf(save: any, unitEnum: number): number
	return Army.LevelOf(save.TroopLevels or {}, unitEnum, workspace:GetServerTimeNow())
end
local levelOf = UnitPage.LevelOf

-- ตึกที่ต้องสร้างหรืออัปเกรดก่อน เช่น "Hero Camp level 3"; nil = ไม่ขาดอะไร
function UnitPage.Missing(save: any, unitEnum: number, level: number): string?
	local buildingType, needed = Army.Needs(unitEnum, level)
	local has = BaseStats.LevelOf(save.PlayerBuildings or {}, buildingType)
	return if needed > has then `{GameEnum.Display(buildingType)} level {needed}` else nil
end
local missing = UnitPage.Missing

local function dataOf(unitEnum: number): UnitConfig.UnitData
	return UnitConfig:GetUnitData(GameEnum:GetUnitTypeById(unitEnum)) :: UnitConfig.UnitData
end

function UnitPage.Ask(unitEnum: number, action: string): () -> ()
	return function()
		EventBus:Emit(Events.C2S_TROOP_ACTION, { UnitEnum = unitEnum, Action = action })
	end
end

-- ── ตัวเลข และ level ─────────────────────────────────────────────

-- ตัวเลขตอนรบจริง: คิดด้วยฟังก์ชันเดียวกับสนามรบ รวมไอเทมที่ใส่อยู่แล้ว
local function statRows(save: any, unitEnum: number): { Ui.Row }
	local rows: { Ui.Row } = {}
	local function add(name: string, icon: string, value: number, unit: string?, plain: number?)
		local rounded = math.round(value * 10) / 10
		table.insert(rows, {
			IsSmall = true,
			Title = name,
			Amounts = {
				{
					Icon = icon,
					Text = (if rounded % 1 == 0 then Ui.number(rounded) else tostring(rounded)) .. (unit or ""),
					Color = if plain and value > plain then BETTER else nil,
				},
			},
		})
	end

	local level = levelOf(save, unitEnum)
	local data = UnitConfig:GetUnitLevelDataByEnum(unitEnum, level) :: UnitConfig.UnitLevelData
	local spell = UnitConfig.SpellOf(unitEnum)
	if spell then
		if data.Damage then
			add("Damage", "Damage", data.Damage)
		elseif data.Heal then
			add("Heals", "Heal", data.Heal, "/s")
		elseif data.Boost then
			add("Stronger", "Haste", data.Boost, "%")
		end
		if spell.Duration > 1 then
			add("Lasts", "Time", spell.Duration / 10, "s")
		end
		add("Reach", "Spells", spell.Radius, " cells")
	else
		local function unit(bonus: any): Simulation.UnitState
			return Simulation.RegisterUnit("", unitEnum, level, { GridX = 1, GridZ = 1 }, bonus) :: Simulation.UnitState
		end
		local now, plain = unit(Kit.Of(save, GameEnum:GetUnitTypeById(unitEnum)).Bonus), unit(nil)
		add("HP", "HP", now.MaxHp, nil, plain.MaxHp)
		add("Damage", "Damage", now.Damage, nil, plain.Damage)
		add("Attacks", "Haste", 10 / now.AttackCooldown, "/s", 10 / plain.AttackCooldown)
		add("Speed", "Speed", Simulation.Pace(now) / 100, nil, Simulation.Pace(plain) / 100)
		add("Reach", "Raid", now.Range, if now.Range == 1 then " cell" else " cells")
	end
	if not UnitConfig.IsHero(unitEnum) then
		add("Space", "Space", UnitConfig.SpaceOf(unitEnum))
	end
	return rows
end

-- แม่ทัพ level สูงขึ้น = พกสกิลได้มากขึ้นด้วย
local function withSkills(unitEnum: number, level: number, data: any): any
	if unitEnum ~= COMMANDER or not data then
		return data
	end
	local copy = table.clone(data)
	copy.Skills = SkillConfig.Slots(level)
	return copy
end

function UnitPage.UpgradeRow(save: any, unitEnum: number, text: string?): Ui.Row
	local level = levelOf(save, unitEnum)
	local unitType = GameEnum:GetUnitTypeById(unitEnum)
	return upgradeRow({
		Name = GameEnum.Display(unitType),
		Picture = Ui.picture("Units", unitType, level),
		Text = text,
		Level = level,
		Now = withSkills(unitEnum, level, UnitConfig:GetUnitLevelDataByEnum(unitEnum, level)),
		Next = withSkills(unitEnum, level + 1, Army.LevelData(unitEnum, level + 1, save.PlayerBuildings or {})),
		DoneAt = Army.UpgradeDoneAt(save.TroopLevels or {}, unitEnum, workspace:GetServerTimeNow()),
		Resource = Army.RESOURCE,
		Needs = missing(save, unitEnum, level + 1),
		OnUpgrade = UnitPage.Ask(unitEnum, "Upgrade"),
		OnFinishNow = UnitPage.Ask(unitEnum, "FinishNow"),
	})
end

-- กี่ตัวในกองทัพ และเอาออกได้ทีละตัว
local function troopRow(save: any, unitEnum: number): Ui.Row
	local counts = Army.Count(save.Troops or {}, workspace:GetServerTimeNow())
	local ready, training, gifts = counts.Ready[unitEnum], counts.Training[unitEnum], counts.Gifts[unitEnum]
	local amounts: { Ui.Amount }, buttons: { Ui.Button } = {}, {}
	if ready then
		table.insert(amounts, { Icon = "Raid", Text = `{ready} ready` })
		table.insert(
			buttons,
			{ Text = "Dismiss 1", Color = Ui.COLORS.Red, OnClick = UnitPage.Ask(unitEnum, "Dismiss") }
		)
	end
	if gifts then
		table.insert(amounts, { Icon = "Clan", Text = `{gifts} from your clan` })
	end
	if training then
		table.insert(amounts, { Icon = "Time", Text = `{training} training` })
		table.insert(buttons, { Text = "Cancel 1", Color = Ui.COLORS.Blue, OnClick = UnitPage.Ask(unitEnum, "Cancel") })
	end
	return {
		Title = if #amounts > 0 then "In your army" else "None in your army",
		Amounts = if #amounts > 0 then amounts else nil,
		Buttons = buttons,
	}
end

-- วินาทีที่ฮีโร่ต้องพักต่อ; 0 = พร้อม
local function restOf(save: any, unitEnum: number): number
	local readyAt = (save.HeroReadyAt or {})[GameEnum:GetUnitTypeById(unitEnum)] or 0
	return math.max(0, readyAt - workspace:GetServerTimeNow())
end

-- ฮีโร่พร้อมไหม; กำลังพัก = จ่าย Gems ให้พร้อมเลยได้
local function heroRow(save: any, unitEnum: number): Ui.Row
	local needed, left = missing(save, unitEnum, 1), restOf(save, unitEnum)
	if needed then
		return { Title = "Not here yet", Amounts = { { Icon = "Lock", Text = needed } } }
	elseif left > 0 then
		return {
			Title = "Rests after the raid",
			Amounts = { { Icon = "Time", Text = Ui.time(left) } },
			Buttons = {
				Ui.buy("Ready now", "Gems", BaseStats.FinishPrice(left), UnitPage.Ask(unitEnum, "Recover")),
			},
		}
	end
	return { Title = "Ready for your next raid" }
end

local function upgradeRows(save: any, unitEnum: number): { Ui.Row }
	return {
		if UnitConfig.IsHero(unitEnum) then heroRow(save, unitEnum) else troopRow(save, unitEnum),
		UnitPage.UpgradeRow(save, unitEnum, dataOf(unitEnum).Description),
	}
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

-- ช่องบนการ์ดของแม่ทัพ: สกิลที่จะพกไปรบ แตะแล้วดูตัวนั้น; ช่องที่ยังไม่มีบอก level ที่ต้องถึง
local function skillSlots(save: any): { Ui.Slot }
	local owned: SkillConfig.Owned = save.Skills or {}
	local carried: { string } = {}
	for _, name in COMMANDER_SKILLS do
		if owned[name] and owned[name].IsOn then
			table.insert(carried, name)
		end
	end
	local slots: { Ui.Slot } = {}
	for index = 1, SkillConfig.Slots(UnitConfig.MAX_LEVEL) do
		local name: string?, needed = carried[index], SkillConfig.LevelOfSlot(index)
		local isLocked = needed > levelOf(save, COMMANDER)
		table.insert(slots, {
			Name = `Skill{index}`,
			Picture = if name then Ui.skill(name, owned[name].Level) elseif isLocked then { Icon = "Lock" } else nil,
			IsOff = isLocked,
			OnClick = function()
				if name then
					pickedSkill = name
					Ui.refresh()
				else
					Ui.toast(
						if isLocked then `Your Commander needs level {needed} for this` else "Pick a skill and equip it"
					)
				end
			end,
		})
	end
	return slots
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
	-- เวทมนตร์และทหารมีหลายตัว ไม่มีสถานะ
	local status: Ui.Amount? = nil
	if UnitConfig.IsHero(unitEnum) then
		local _, camp = Army.Needs(unitEnum, 1)
		local left = restOf(save, unitEnum)
		status = if missing(save, unitEnum, 1)
			then { Icon = "Lock", Text = `Camp {camp}` }
			elseif left > 0 then { Icon = "Time", Text = Ui.time(left) }
			else { Icon = "Raid", Text = "Ready" }
	end
	return {
		Name = `Big {unitType}`,
		Shape = "Tall",
		Title = GameEnum.Display(unitType),
		Picture = Ui.picture("Units", unitType, level),
		Color = Ui.COLORS.Aethers,
		Level = level,
		Amounts = if status then { status } else nil,
		IsOff = missing(save, unitEnum, 1) ~= nil,
		OnClick = function()
			Ui.toast(dataOf(unitEnum).Description)
		end,
	}
end

-- การ์ดของฮีโร่ในหน้ากองทัพ: แตะแล้วเปิดหน้าของมัน; ยังไม่พร้อม = เปิดตรงที่บอกว่าต้องทำอะไร
function UnitPage.HeroCard(save: any, unitEnum: number): Ui.Card
	local card = bigCard(save, unitEnum)
	card.OnClick = function()
		local isReady = restOf(save, unitEnum) == 0 and not missing(save, unitEnum, 1)
		UnitPage.Open(unitEnum, if isReady then nil else TAB.INFO)
	end
	return card
end

-- nil = ไม่ได้เปิดหน้านี้
function UnitPage.Rows(save: any): { Ui.Row }?
	local unitEnum = open
	if not unitEnum then
		return nil
	end
	local isCommander = unitEnum == COMMANDER
	local tabs = Ui.tabs(tabsOf(unitEnum), openTab, function(tab)
		openTab = tab
	end)
	for _, tab in tabs.Tabs :: { Ui.Tab } do
		tab.Badge = if isCommander and tab.Text == TAB.SKILLS then UnitPage.Rolls(save) else nil
	end
	local back: Ui.Button = {
		Text = "Back",
		Color = Ui.COLORS.Blue,
		OnClick = function()
			UnitPage.Close()
			Ui.refresh()
		end,
	}
	local card = bigCard(save, unitEnum)
	if isCommander and openTab == TAB.SKILLS then
		card.Slots = skillSlots(save)
	end
	local left: { Ui.Row } = { { Cards = { card } }, { Buttons = { back } } }
	local columns: { Ui.Column } = { { Width = CARD_WIDTH, Rows = left } }
	if openTab == TAB.SKILLS then
		local rows = if isCommander then commanderSkillRows(save) else heroSkillRows(save, unitEnum)
		table.insert(columns, { Width = SIDE, Rows = rows })
	else
		table.insert(columns, { Width = STATS_WIDTH, Rows = statRows(save, unitEnum) })
		table.insert(columns, { Width = SIDE - STATS_WIDTH - GAP, Rows = upgradeRows(save, unitEnum) })
	end
	return { tabs, { Columns = columns } }
end

return UnitPage
