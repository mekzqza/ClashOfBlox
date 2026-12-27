--!strict
--[[
    หน้าของทหารหนึ่งชนิดในหน้าต่างกองทัพ (ฝั่ง client เท่านั้น): ตัวมันอยู่ทางซ้าย สิ่งที่จัดการได้อยู่ทางขวา
    ทุกอย่างอ่านจากเซฟ กดปุ่มแล้วขอ server เสมอ (KitService)
]]
local GuiService = game:GetService("GuiService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Army = require(ReplicatedStorage.Shared.Army)
local BaseStats = require(ReplicatedStorage.Shared.BaseStats)
local BuildingConfig = require(ReplicatedStorage.Shared.BuildingConfig)
local GameEnum = require(ReplicatedStorage.Shared.GameEnum)
local ItemConfig = require(ReplicatedStorage.Shared.ItemConfig)
local Kit = require(ReplicatedStorage.Shared.Kit)
local Simulation = require(ReplicatedStorage.Shared.Simulation)
local SkillConfig = require(ReplicatedStorage.Shared.SkillConfig)
local UnitConfig = require(ReplicatedStorage.Shared.UnitConfig)
local Events = require(ReplicatedStorage.Shared.Events)
local EventBus = require(ReplicatedStorage.SystemsShared.EventBus)
local ItemUi = require(ReplicatedStorage.Utils.ItemUi)
local Sounds = require(ReplicatedStorage.Utils.Sounds)
local Ui = require(ReplicatedStorage.Utils.Ui)
local upgradeRow = require(ReplicatedStorage.Utils.UpgradeRow)

local UnitPage = { WIDTH = 952 } -- ของหน้าต่าง
local TAB = { SKILLS = "Skills", SKILL = "Skill", ITEMS = "Items", INFO = "Info" } -- ปุ่มในหน้านี้ชื่อ "Upgrade" แล้ว แท็บจึงต้องใช้ชื่ออื่น
local CARD_WIDTH, STATS_WIDTH, GAP = 128, 190, 10
local SIDE = Ui.rowWidth(UnitPage.WIDTH) - CARD_WIDTH - GAP -- ที่ที่เหลือข้างการ์ดใหญ่
local BETTER = Ui.COLORS.Green:Lerp(Ui.COLORS.Ink, 0.5) -- ตัวเลขที่ไอเทมทำให้ดีขึ้น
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

-- ทุกชนิด: แม่ทัพก่อน แล้วฮีโร่ แล้วทหารกับเวทมนตร์
UnitPage.UNITS = table.clone(UnitConfig.ALL)
local function rank(unitEnum: number): number
	return unitEnum + (if unitEnum == COMMANDER then 0 elseif UnitConfig.IsHero(unitEnum) then 1000 else 2000)
end
table.sort(UnitPage.UNITS, function(a, b)
	return rank(a) < rank(b)
end)

local open: number? = nil -- UnitEnum ที่เปิดอยู่; nil = ไม่ได้เปิดหน้านี้
local openTab = ""
local rolled: any = nil -- ผลสุ่มที่กรอบทองยังวิ่งอยู่ ห้ามเฉลยก่อน
local pickedSkill = COMMANDER_SKILLS[1]
local pickedTroop = GameEnum:GetUnitTypeIdByName("Goblin") -- ใน Rune Lab
local pickedItem: string? = nil -- ตัวที่เปิดอยู่ใส่ชิ้นนี้ไม่ได้ = เลือกให้เอง ดู itemRows

local function tabsOf(unitEnum: number): { string }
	if UnitConfig.IsHero(unitEnum) then
		return { if unitEnum == COMMANDER then TAB.SKILLS else TAB.SKILL, TAB.ITEMS, TAB.INFO }
	end
	local hasSlots = #ItemConfig.Slots(GameEnum:GetUnitTypeById(unitEnum)) > 0 -- เวทมนตร์ใส่ของไม่ได้
	return if hasSlots then { TAB.INFO, TAB.ITEMS } else { TAB.INFO }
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

-- ตึกที่ต้องสร้างหรืออัปเกรดก่อน เช่น "Hero Camp level 3"; nil = ไม่ขาดอะไร ดู Army.Lacks
function UnitPage.Missing(save: any, unitEnum: number, level: number): string?
	local buildingType, needed = Army.Lacks(save.PlayerBuildings or {}, unitEnum, level)
	return if buildingType then `{GameEnum.Display(buildingType)} level {needed}` else nil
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

-- ── หน้าต่างของตึก ───────────────────────────────────────────────

-- ปุ่มไปหน้าต่างของตึกที่ทำงานนี้; target = ชื่อที่หน้าต่างนั้นฟังอยู่ (LOCAL_TOGGLE_UI)
local function goTo(save: any, buildingType: string, target: string): Ui.Button
	local name = GameEnum.Display(buildingType)
	return {
		Text = name,
		WhyNot = if BaseStats.LevelOf(save.PlayerBuildings or {}, buildingType) == 0
			then `Build a {name} first. It's in the shop, under Army`
			else nil,
		OnClick = function()
			EventBus:Emit(Events.LOCAL_TOGGLE_UI, target)
		end,
	}
end

-- รูปใหญ่ของตึกกับสถานะอยู่ทางซ้าย งานของมันอยู่ทางขวา
local function buildingPage(
	save: any,
	name: string,
	status: Ui.Amount,
	button: Ui.Button?,
	rows: { Ui.Row }
): { Ui.Row }
	local level = BaseStats.LevelOf(save.PlayerBuildings or {}, name)
	local data: any = BuildingConfig:GetBuildingData(name, math.max(level, 1))
	local card: Ui.Card = {
		Name = `Big {name}`,
		Shape = "Tall",
		Title = GameEnum.Display(name),
		Picture = Ui.picture("Structure", name, level),
		Color = Ui.COLORS.Roof,
		Level = level,
		Amounts = { status },
		OnClick = function()
			Ui.toast(data.Description)
		end,
	}
	local left: { Ui.Row } = { { Cards = { card } } }
	if button then
		table.insert(left, { Buttons = { button } })
	end
	return { { Columns = { { Width = CARD_WIDTH, Rows = left }, { Width = SIDE, Rows = rows } } } }
end

-- ── ตัวเลข และ level ─────────────────────────────────────────────

local function show(value: number): string
	local rounded = math.round(value * 10) / 10
	return if rounded % 1 == 0 then Ui.number(rounded) else tostring(rounded)
end

-- ตัวเลขตอนรบจริง: คิดด้วยฟังก์ชันเดียวกับสนามรบ รวมไอเทมที่ใส่อยู่แล้ว
-- trial = เซฟที่ใส่ของอีกแบบ: บอกด้วยว่าตัวเลขจะเปลี่ยนเป็นเท่าไหร่
local function statRows(save: any, unitEnum: number, trial: any): { Ui.Row }
	local rows: { Ui.Row } = {}
	local function add(name: string, icon: string, value: number, unit: string?, plain: number?, after: number?)
		local color: Color3? = if plain and value > plain then BETTER else nil
		local text = show(value)
		if after and after ~= value then
			color = if after > value then BETTER else Ui.COLORS.Red
			text ..= ` > {show(after)}`
		end
		table.insert(rows, {
			IsSmall = true,
			Title = name,
			Amounts = { { Icon = icon, Text = text .. (unit or ""), Color = color } },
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
		-- พลังชีวิต ดาเมจ ตีต่อวินาที และความเร็วเดิน
		local function numbersWith(kitSave: any): { number }
			local bonus = Kit.Of(kitSave, GameEnum:GetUnitTypeById(unitEnum)).Bonus
			local unit: any = Simulation.RegisterUnit("", unitEnum, level, { GridX = 1, GridZ = 1 }, bonus)
			local hits = (100 + unit.HasteBonus) / unit.AttackCooldown / 10
			return { unit.MaxHp, unit.Damage, hits, Simulation.Pace(unit) / 100 }
		end
		local now, plain, after = numbersWith(save), numbersWith({}), numbersWith(trial or save)
		add("HP", "HP", now[1], nil, plain[1], after[1])
		add("Damage", "Damage", now[2], nil, plain[2], after[2])
		add("Attacks", "Haste", now[3], "/s", plain[3], after[3])
		add("Speed", "Speed", now[4], nil, plain[4], after[4])
		local summons = dataOf(unitEnum).Summons
		if summons then
			add("Calls", "Summons", summons.Count, ` / {summons.Every / Simulation.TICKS_PER_SECOND}s`)
		end
		add("Reach", "Raid", (data :: any).Range, if (data :: any).Range == 1 then " cell" else " cells")
	end
	if UnitConfig.IsHero(unitEnum) then
		add("Rests", "Time", (data :: any).RecoverTime / 60, " min")
	else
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

local function upgradeOf(save: any, unitEnum: number): Ui.Row
	local level = levelOf(save, unitEnum)
	local unitType = GameEnum:GetUnitTypeById(unitEnum)
	return upgradeRow({
		Name = GameEnum.Display(unitType),
		Picture = Ui.picture("Units", unitType, level),
		Text = dataOf(unitEnum).Description,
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

function UnitPage.IsHeroReady(save: any, unitEnum: number): boolean
	return restOf(save, unitEnum) == 0 and not missing(save, unitEnum, 1)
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

-- ฮีโร่อัปเกรดตรงนี้ ทหารกับเวทมนตร์อัปเกรดที่ Rune Lab
local function upgradeRows(save: any, unitEnum: number): { Ui.Row }
	local row = upgradeOf(save, unitEnum)
	if UnitConfig.IsHero(unitEnum) then
		return { heroRow(save, unitEnum), row }
	elseif row.Buttons then
		local toLab = goTo(save, "RuneLab", "Research")
		row.Buttons = { toLab }
		local open = toLab.OnClick
		toLab.OnClick = function()
			pickedTroop = unitEnum
			open()
		end
	end
	return { troopRow(save, unitEnum), row }
end

-- หน้าต่างของ Rune Lab
function UnitPage.LabRows(save: any): { Ui.Row }
	local now = workspace:GetServerTimeNow()
	local cards: { Ui.Card } = {}
	local busy: number?, left = nil, 0
	for _, unitEnum in UnitConfig.ALL do
		if UnitConfig.IsHero(unitEnum) then
			continue
		end
		local unitType, level = GameEnum:GetUnitTypeById(unitEnum), levelOf(save, unitEnum)
		local doneAt = Army.UpgradeDoneAt(save.TroopLevels or {}, unitEnum, now)
		if doneAt ~= 0 then
			busy, left = unitEnum, doneAt - now
		end
		table.insert(cards, {
			Name = `Lab {unitType}`,
			Shape = "Small",
			Title = GameEnum.Display(unitType),
			Picture = Ui.picture("Units", unitType, level),
			Color = Ui.unitColor(unitEnum),
			Level = level,
			Icon = if doneAt ~= 0 then "Time" else nil,
			IsOff = level < UnitConfig.MAX_LEVEL and missing(save, unitEnum, level + 1) ~= nil,
			IsPicked = unitEnum == pickedTroop,
			OnClick = function()
				pickedTroop = unitEnum
				Ui.refresh()
			end,
		})
	end
	local picked = upgradeOf(save, pickedTroop)
	if busy and busy ~= pickedTroop and picked.Buttons then
		local upgrade = picked.Buttons[1]
		upgrade.WhyNot = upgrade.WhyNot or "Your Rune Lab is busy"
	end
	local lab = BaseStats.LevelOf(save.PlayerBuildings or {}, "RuneLab")
	return buildingPage(
		save,
		"RuneLab",
		if busy then { Icon = "Time", Text = Ui.time(left) } else { Icon = "Research", Text = "Ready" },
		nil,
		{
			{
				Title = "Make your army stronger",
				Text = (
					if lab == 0
						then "Your Rune Lab is not ready yet."
						else `A level {lab} Rune Lab takes them to level {math.min(lab + 1, UnitConfig.MAX_LEVEL)}.`
				) .. " It works on one at a time, and they can still fight.",
			},
			{ Cards = cards, Well = "" },
			picked,
		}
	)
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
	if rolled and rolled.Skill == name then
		level = rolled.Level - 1
	end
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

-- 0 = ยังไม่มี Skill Shrine
local function rareChance(save: any): number
	return BaseStats.Sum(save.PlayerBuildings or {}, "SkillShrine", "RareChance")
end

-- การ์ดสกิลทุกใบของแม่ทัพ และแถวของใบที่เลือกอยู่; odds = โอกาสที่เขียนบนการ์ด
local function skillRows(save: any, top: Ui.Row, odds: { [string]: number }): { Ui.Row }
	local owned: SkillConfig.Owned = save.Skills or {}
	local cards: { Ui.Card } = {}
	for _, name in COMMANDER_SKILLS do
		table.insert(cards, skillCard(save, name, odds[name]))
	end
	local picked = skillRow(save, pickedSkill)
	if rolled then
		picked.Buttons = nil -- กรอบยังวิ่ง: ปุ่มจะเป็นของสกิลที่ไม่ได้เลือก
	end
	return {
		top,
		{ Cards = cards, Well = "" },
		picked,
		{
			IsTitle = true,
			Text = `Equipped: {SkillConfig.CountOn(owned)} of {SkillConfig.Slots(levelOf(save, COMMANDER))}. `
				.. "In a raid, drop your Commander, then tap a skill card. Each one works once.",
		},
	}
end

-- หน้าต่างของ Skill Shrine
function UnitPage.RollRows(save: any): { Ui.Row }
	local odds = SkillConfig.Odds(save.Skills or {}, rareChance(save))
	local roll = Ui.buy("Roll", "Moonstones", SkillConfig.ROLL_PRICE, askSkill("Roll", ""))
	if rareChance(save) == 0 then
		roll.WhyNot = "Your Skill Shrine is not ready yet"
	elseif not next(odds) then
		roll.WhyNot = "You have every skill at the highest level"
	end
	roll.Color = Ui.COLORS.Gold
	local rows = skillRows(save, {
		Title = "What will you find?",
		Text = "The number on a card is its chance. A skill you find again goes up one level. Moonstones come from raids, one for every star, and from the Moon Rock in your village.",
	}, odds)
	return buildingPage(save, "SkillShrine", { Icon = "Moonstones", Text = Ui.number(Ui.money.Moonstones) }, roll, rows)
end

-- สุ่มที่ Skill Shrine เท่านั้น; หน้านี้เลือกว่าจะพกสกิลไหน และอัปเกรด
local function commanderSkillRows(save: any): { Ui.Row }
	return skillRows(save, {
		Picture = { Icon = "Skills" },
		Title = "Find new skills",
		Text = "Your Skill Shrine rolls them for Moonstones.",
		Buttons = { goTo(save, "SkillShrine", "Skills") },
	}, {})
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

-- ป้ายเหนือ Skill Shrine
function UnitPage.CanRoll(save: any): boolean
	local chance = rareChance(save)
	return chance > 0
		and save.Moonstones >= SkillConfig.ROLL_PRICE
		and next(SkillConfig.Odds(save.Skills, chance)) ~= nil
end

-- server สุ่มเสร็จแล้ว กรอบทองที่วิ่งเป็นแค่ภาพ; สุ่มซ้อนกัน = ภาพเก่าหยุด
local spin = 0
EventBus:On(Events.S2C_SKILL_ROLLED, function(data)
	spin += 1
	local mine = spin
	if not GuiService.ReducedMotionEnabled then
		rolled = data
		for step = 1, SPINS do
			pickedSkill = COMMANDER_SKILLS[math.random(#COMMANDER_SKILLS)]
			Sounds.play("RollTick")
			Ui.refresh()
			task.wait(0.05 + step * 0.008) -- ช้าลงเรื่อยๆ
			if mine ~= spin then
				return
			end
		end
	end
	rolled = nil
	pickedSkill = data.Skill
	Ui.refresh()
	local name = SkillConfig.Display(data.Skill)
	Ui.toast(if data.Level == 1 then `New skill: {name}!` else `{name} is now level {data.Level}!`)
	Sounds.play("RollWin")
end)

-- ── ไอเทม ────────────────────────────────────────────────────────

-- ไอเทมที่มีและตัวนี้ใส่ได้; slot = เอาเฉพาะช่องนี้
local function itemsFor(save: any, unitType: string, slot: string?): { string }
	local names: { string } = {}
	for _, name in ItemConfig.ALL do
		local fits = ItemConfig.SlotOf(unitType, name)
		if (save.Items or {})[name] and fits and (not slot or fits == slot) then
			table.insert(names, name)
		end
	end
	return names
end

-- ชิ้นแรกที่ยังไม่มีใครใส่ ไม่มีก็ชิ้นแรกที่ใส่ได้
local function suggest(save: any, unitType: string, slot: string?): string?
	local names = itemsFor(save, unitType, slot)
	for _, name in names do
		if not save.Items[name].On then
			return name
		end
	end
	return names[1]
end

local function itemSlots(save: any, unitEnum: number): { Ui.Slot }
	local unitType = GameEnum:GetUnitTypeById(unitEnum)
	local worn = ItemConfig.WornBy(save.Items or {}, unitType)
	local slots: { Ui.Slot } = {}
	if missing(save, unitEnum, 1) then
		return slots
	end
	for _, slot in ItemConfig.Slots(unitType) do
		table.insert(slots, {
			Name = `{unitType} {slot}`,
			Picture = if worn[slot] then { Icon = worn[slot] } else nil,
			OnClick = function()
				local name = worn[slot] or suggest(save, unitType, slot)
				if not name then
					Ui.toast(`{if slot == "Any" then "No items" else `No {slot:lower()}`} yet. {ItemUi.HOW}`)
				end
				pickedItem = name
				UnitPage.Open(unitEnum, TAB.ITEMS)
			end,
		})
	end
	return slots
end

-- เซฟแบบที่ตัวนี้ใส่ชิ้นนี้แล้ว
local function tryOn(save: any, unitType: string, name: string): any
	local items = table.clone(save.Items)
	local before = ItemConfig.WornBy(items, unitType)[ItemConfig.SlotOf(unitType, name) :: string]
	if before then
		items[before] = { Level = items[before].Level }
	end
	items[name] = { Level = items[name].Level, On = unitType }
	return { Items = items }
end

-- คืนเซฟที่ลองใส่ชิ้นที่กำลังดูอยู่ด้วย ให้ช่องตัวเลขเทียบให้เห็น
local function itemRows(save: any, unitEnum: number): ({ Ui.Row }, any)
	local unitType = GameEnum:GetUnitTypeById(unitEnum)
	local names = itemsFor(save, unitType)
	local picked = if table.find(names, pickedItem or "") then pickedItem else suggest(save, unitType)
	local cards: { Ui.Card } = {}
	for _, name in names do
		table.insert(
			cards,
			ItemUi.Card(save, name, unitType, name == picked, function()
				pickedItem = name
				Ui.refresh()
			end)
		)
	end
	local rows: { Ui.Row } = { { Cards = cards, Well = `No items yet. {ItemUi.HOW}` } }
	if not picked then
		return rows, nil
	end
	local isOn = save.Items[picked].On == unitType
	local needed = missing(save, unitEnum, 1)
	local wear: Ui.Button = {
		Text = if isOn then "Unequip" else "Equip",
		Color = if isOn then Ui.COLORS.Red else nil,
		WhyNot = if needed and not isOn then `You need {needed} first` else nil,
		OnClick = function()
			pickedItem = picked -- ใส่แล้วยังดูชิ้นเดิมต่อ
			ItemUi.Wear(picked, if isOn then 0 else unitEnum)
		end,
	}
	table.insert(rows, ItemUi.Row(save, picked, { wear }))
	local slots = ItemConfig.Slots(unitType)
	table.insert(rows, {
		IsTitle = true,
		Text = if slots[1] == "Any"
			then `One item for all of them: every {GameEnum.Display(unitType)} gets the bonus.`
			else `Room for: {table.concat(slots, ", ")}.`,
	})
	return rows, if isOn then nil else tryOn(save, unitType, picked)
end

-- ── ทั้งหน้า ─────────────────────────────────────────────────────

local function bigCard(save: any, unitEnum: number): Ui.Card
	local unitType = GameEnum:GetUnitTypeById(unitEnum)
	local level = levelOf(save, unitEnum)
	-- เวทมนตร์และทหารมีหลายตัว ไม่มีสถานะ
	local status: Ui.Amount? = nil
	if UnitConfig.IsHero(unitEnum) then
		local locked, camp = Army.Lacks(save.PlayerBuildings or {}, unitEnum, 1)
		local left = restOf(save, unitEnum)
		status = if locked
			then { Icon = "Lock", Text = `Camp {camp}` }
			elseif left > 0 then { Icon = "Time", Text = Ui.time(left) }
			else { Icon = "Raid", Text = "Ready" }
	end
	return {
		Name = `Big {unitType}`,
		Shape = "Tall",
		Title = GameEnum.Display(unitType),
		Picture = Ui.picture("Units", unitType, level),
		Color = Ui.COLORS.Roof,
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
	card.Shape = "Taller"
	card.Slots = itemSlots(save, unitEnum)
	card.OnClick = function()
		UnitPage.Open(unitEnum, if UnitPage.IsHeroReady(save, unitEnum) then nil else TAB.INFO)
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
	local back: Ui.Button = {
		Text = "Back",
		Color = Ui.COLORS.Blue,
		OnClick = function()
			UnitPage.Close()
			Ui.refresh()
		end,
	}
	local card = bigCard(save, unitEnum)
	card.Slots = if isCommander and openTab == TAB.SKILLS then skillSlots(save) else itemSlots(save, unitEnum)
	local left: { Ui.Row } = { { Cards = { card } }, { Buttons = { back } } }
	local columns: { Ui.Column } = { { Width = CARD_WIDTH, Rows = left } }
	if openTab == TAB.SKILLS or openTab == TAB.SKILL then
		local rows = if isCommander then commanderSkillRows(save) else heroSkillRows(save, unitEnum)
		table.insert(columns, { Width = SIDE, Rows = rows })
	else
		local rows: { Ui.Row }, trial: any = {}, nil
		if openTab == TAB.ITEMS then
			rows, trial = itemRows(save, unitEnum)
		else
			rows = upgradeRows(save, unitEnum)
		end
		table.insert(columns, { Width = STATS_WIDTH, Rows = statRows(save, unitEnum, trial) })
		table.insert(columns, { Width = SIDE - STATS_WIDTH - GAP, Rows = rows })
	end
	return { tabs, { Columns = columns } }
end

return UnitPage
