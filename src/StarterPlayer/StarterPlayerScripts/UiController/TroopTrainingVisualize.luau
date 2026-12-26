--!strict
-- หน้าต่างกองทัพ: ดูว่ามีใครบ้าง ฝึก และอัปเกรด แตะใครก็เปิดหน้าของคนนั้น (UnitPage)
-- แสดงตามข้อมูลที่ server ส่งมาเท่านั้น ไม่หักเงินหรือเพิ่มทหารเอง
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Army = require(ReplicatedStorage.Shared.Army)
local BaseStats = require(ReplicatedStorage.Shared.BaseStats)
local ClanConfig = require(ReplicatedStorage.Shared.ClanConfig)
local GameEnum = require(ReplicatedStorage.Shared.GameEnum)
local ItemConfig = require(ReplicatedStorage.Shared.ItemConfig)
local UnitConfig = require(ReplicatedStorage.Shared.UnitConfig)
local Events = require(ReplicatedStorage.Shared.Events)
local EventBus = require(ReplicatedStorage.SystemsShared.EventBus)
local Ui = require(ReplicatedStorage.Utils.Ui)
local UnitPage = require(ReplicatedStorage.Utils.UnitPage)

local TAB = { ARMY = "My army", TRAIN = "Train", SAVED = "Saved", UPGRADE = "Upgrade" }
local GAP = 10
local HEROES_WIDTH = 404 -- การ์ดใหญ่สามใบ
local TROOPS_WIDTH = Ui.rowWidth(UnitPage.WIDTH) - HEROES_WIDTH - GAP
local HALF_WIDTH = (TROOPS_WIDTH - GAP) / 2 -- การ์ดเล็กสามใบ: เวทมนตร์มีสามชนิด
local ONE_LINE, WITH_HEADER = 102, 128 -- ความสูงของกรอบการ์ดเล็กหนึ่งบรรทัด; ล้น = เลื่อนดูได้

local TroopTrainingVisualize = {}
TroopTrainingVisualize.__index = TroopTrainingVisualize
function TroopTrainingVisualize.new()
	local self = setmetatable({}, TroopTrainingVisualize)
	self._PlayerDataController = nil
	self._tab = TAB.ARMY
	return self
end

function TroopTrainingVisualize:SetDependencies(locator)
	self._PlayerDataController = locator:Get("PlayerDataController")
end

function TroopTrainingVisualize:_save(): any
	return self._PlayerDataController:GetAll() or {}
end

function TroopTrainingVisualize:_troops(): { Army.Troop }
	return self:_save().Troops or {}
end

function TroopTrainingVisualize:_buildings(): BaseStats.Buildings
	return self:_save().PlayerBuildings or {}
end

function TroopTrainingVisualize:_picture(unitEnum: number): Ui.Picture
	return Ui.picture("Units", GameEnum:GetUnitTypeById(unitEnum), UnitPage.LevelOf(self:_save(), unitEnum))
end

local function nameOf(unitEnum: number): string
	return GameEnum.Display(GameEnum:GetUnitTypeById(unitEnum))
end

local function describe(unitEnum: number): string
	return (UnitConfig:GetUnitData(GameEnum:GetUnitTypeById(unitEnum)) :: any).Description
end

-- เวลาที่ตัวถัดไปจะฝึกเสร็จ; nil = ไม่ได้ฝึกใครอยู่
function TroopTrainingVisualize:_nextReady(): string?
	for _, troop: Army.Troop in self:_troops() do -- เรียงตามคิวอยู่แล้ว ตัวแรกที่ยังไม่เสร็จ = เสร็จก่อน
		local left = troop.DoneAt - workspace:GetServerTimeNow()
		if left > 0 then
			return Ui.time(left)
		end
	end
	return nil
end

-- ── ฝึก ──────────────────────────────────────────────────────────

function TroopTrainingVisualize:_spaceRow(): Ui.Row
	local troops: { Army.Troop } = self:_troops()
	local used, space = Army.Space(troops), BaseStats.ArmySpace(self:_buildings())
	local nextReady = self:_nextReady()
	local text = `Army space: {used.Camp}/{space}`
		.. (if used.Gifts > 0 then `, +{used.Gifts} from your clan` else "")
		.. (if nextReady then `, next ready in {nextReady}` else "")
	return {
		IsFixed = true,
		Bar = {
			Part = used.Camp / math.max(space, 1),
			Text = if #troops == 0 then "You need troops to raid. Tap one to train it." else text,
			Color = Ui.COLORS.Aethers,
		},
	}
end

-- แตะการ์ด = ฝึกหนึ่งตัว กดค้าง = ฝึกไปเรื่อยๆ; doneAt = เวลาที่ตัวถัดไปของชนิดนี้ฝึกเสร็จ
function TroopTrainingVisualize:_trainCard(unitEnum: number, ready: number, training: number, doneAt: number): Ui.Card
	local level = UnitPage.LevelOf(self:_save(), unitEnum)
	local data = UnitConfig:GetUnitLevelDataByEnum(unitEnum, level) :: any
	local noRoom = Army.NoRoom(self:_troops(), self:_buildings(), unitEnum)
	local card: Ui.Card = {
		Name = GameEnum:GetUnitTypeById(unitEnum),
		Title = nameOf(unitEnum),
		Picture = self:_picture(unitEnum),
		Color = Ui.unitColor(unitEnum),
		Level = level,
		Count = if ready > 0 then `x{ready}` else nil,
		Info = describe(unitEnum),
		Repeats = true,
		OnClick = UnitPage.Ask(unitEnum, "Train"),
	}
	if training > 0 then
		local left = doneAt - workspace:GetServerTimeNow()
		card.Bar = {
			Part = 1 - left / data.TrainTime, -- ยังไม่ถึงคิว = ว่างอยู่
			Text = `+{training}   {Ui.time(left)}`,
			Color = Ui.COLORS.Green,
		}
	end
	if ready + training > 0 then
		-- ที่กำลังฝึกออกก่อน ได้เงินคืน; ที่ฝึกเสร็จแล้วไม่ได้คืน จึงต้องแตะทีละตัว
		card.Button = {
			Text = "–",
			Color = Ui.COLORS.Red,
			Repeats = training > 0,
			OnClick = UnitPage.Ask(unitEnum, if training > 0 then "Cancel" else "Dismiss"),
		}
	end
	local missing = UnitPage.Missing(self:_save(), unitEnum, level)
	if missing then
		local _, needed = Army.Needs(unitEnum, level)
		card.Amounts = { { Icon = "Lock", Text = `Altar {needed}` } }
		card.WhyNot = `You need {missing} first`
		card.IsOff = true
		return card
	end

	local price = Ui.buy(nil, Army.RESOURCE, data.TrainCost, card.OnClick)
	local amounts = price.Amounts :: { Ui.Amount }
	table.insert(amounts, {
		Icon = if UnitConfig.SpellOf(unitEnum) then "Spells" else "Space",
		Text = tostring(UnitConfig.SpaceOf(unitEnum)),
	})
	card.Amounts = amounts
	card.WhyNot = noRoom or price.WhyNot
	card.IsOff = noRoom ~= nil
	return card
end

function TroopTrainingVisualize:_trainRows(): { Ui.Row }
	local now = workspace:GetServerTimeNow()
	local counts = Army.Count(self:_troops(), now)
	local doneAt: { [number]: number } = {}
	for _, troop: Army.Troop in self:_troops() do -- เรียงตามคิวอยู่แล้ว
		if troop.DoneAt > now and not doneAt[troop.UnitEnum] then
			doneAt[troop.UnitEnum] = troop.DoneAt
		end
	end
	local troops: { Ui.Card }, spells: { Ui.Card } = {}, {}
	for _, unitEnum in UnitConfig.ALL do
		if not UnitConfig.IsHero(unitEnum) then -- ฮีโร่มีอยู่แล้วตัวเดียว
			local ready, training = counts.Ready[unitEnum] or 0, counts.Training[unitEnum] or 0
			local card = self:_trainCard(unitEnum, ready, training, doneAt[unitEnum] or 0)
			table.insert(if UnitConfig.SpellOf(unitEnum) then spells else troops, card)
		end
	end
	return { self:_spaceRow(), { Cards = troops }, self:_spellsHeader(), { Cards = spells } }
end

-- ── ทุกอย่างที่มีอยู่ตอนนี้ ──────────────────────────────────────

-- การ์ดเล็กของที่มีอยู่ (count) และกำลังฝึก (more); isSpell = เอาแต่เวทมนตร์ หรือเอาแต่ทหาร
-- owner = คำนำหน้าชื่อการ์ด (การ์ดฝึกใช้ชื่อทหารเฉยๆ)
local function smallCards(
	save: any,
	count: Army.Counts,
	more: Army.Counts,
	isSpell: boolean?,
	owner: string?
): { Ui.Card }
	local cards: { Ui.Card } = {}
	for _, unitEnum in UnitConfig.ALL do
		local has, training = count[unitEnum] or 0, more[unitEnum] or 0
		local isWanted = isSpell == nil or (UnitConfig.SpellOf(unitEnum) ~= nil) == isSpell
		if isWanted and has + training > 0 then
			local unitType, level = GameEnum:GetUnitTypeById(unitEnum), UnitPage.LevelOf(save, unitEnum)
			table.insert(cards, {
				Name = `{owner or "My"} {unitType}`,
				Shape = "Small",
				Title = GameEnum.Display(unitType),
				Picture = Ui.picture("Units", unitType, level),
				Color = Ui.unitColor(unitEnum),
				Level = level,
				Count = if has > 0 then `x{has}` else nil,
				Badge = if training > 0 then `+{training}` else nil,
				Icon = ItemConfig.WornBy(save.Items or {}, unitType).Any,
				IsOff = has == 0,
				OnClick = function()
					UnitPage.Open(unitEnum)
				end,
			})
		end
	end
	return cards
end

-- used < space = เครื่องหมายตกใจ: ยังเอาไปได้อีก
local function header(title: string, icon: string, used: number, space: number, more: Ui.Amount?): Ui.Row
	local amounts: { Ui.Amount } = { { Icon = icon, Text = `{used}/{space}` } }
	if more then
		table.insert(amounts, 1, more)
	end
	if used < space then
		table.insert(amounts, { Icon = "NotFull", Text = "" })
	end
	return { IsTitle = true, IsSmall = true, Title = title, Amounts = amounts }
end

-- ที่ของเวทมนตร์ แยกจากที่ของทหาร
function TroopTrainingVisualize:_spellsHeader(): Ui.Row
	return header("Spells", "Spells", Army.Space(self:_troops()).Spells, Army.SpellSpace(self:_buildings()))
end

-- หน้าก่อนออกไปตี: ฮีโร่ทางซ้าย ทหาร เวทมนตร์ และทหารจากคลันทางขวา ปุ่มโจมตีอยู่ล่างขวาเสมอ
function TroopTrainingVisualize:_armyRows(): { Ui.Row }
	local save, buildings = self:_save(), self:_buildings()
	local heroes: { Ui.Card }, rested = {}, 0
	for _, unitEnum in UnitPage.UNITS do
		if UnitConfig.IsHero(unitEnum) then
			table.insert(heroes, UnitPage.HeroCard(save, unitEnum))
			rested += if UnitPage.IsHeroReady(save, unitEnum) then 1 else 0
		end
	end

	local used = Army.Space(self:_troops())
	local counts = Army.Count(self:_troops(), workspace:GetServerTimeNow())
	local nextReady = self:_nextReady()
	local spells: { Ui.Row } = {
		self:_spellsHeader(),
		{
			Cards = smallCards(save, counts.Ready, counts.Training, true),
			Well = if Army.SpellSpace(buildings) > 0
				then "Open Train and tap a spell"
				else "Your spells live in the Spell Forge",
		},
	}
	local gifts: { Ui.Row } = {
		header("Clan", "Clan", used.Gifts, ClanConfig.GiftSpace(buildings)),
		{ Cards = smallCards(save, counts.Gifts, {}, nil, "Clan"), Well = "Friends can give you troops" },
	}
	local buttons: { Ui.Button } = {
		{
			Text = "Ask my clan",
			Color = Ui.COLORS.Blue,
			OnClick = function()
				EventBus:Emit(Events.LOCAL_TOGGLE_UI, "Clan")
			end,
		},
		{
			Text = "Attack!",
			Icon = "Raid",
			IsBig = true,
			WhyNot = if #self:_ready() > 0
				then nil
				elseif #self:_troops() > 0 then "Your troops are still training"
				else "Train some troops first",
			OnClick = function()
				Ui.closeWindow()
				EventBus:Emit(Events.LOCAL_TOGGLE_UI, "Attack")
			end,
		},
	}
	local right: { Ui.Row } = {
		header(
			"Troops",
			"Space",
			used.Camp,
			BaseStats.ArmySpace(buildings),
			if nextReady then { Icon = "Time", Text = nextReady } else nil
		),
		{
			Height = ONE_LINE,
			Columns = {
				{
					Width = TROOPS_WIDTH,
					Rows = {
						{
							Cards = smallCards(save, counts.Ready, counts.Training, false),
							Well = "Open Train and tap a troop",
						},
					},
				},
			},
		},
		{
			Height = WITH_HEADER,
			Columns = { { Width = HALF_WIDTH, Rows = spells }, { Width = HALF_WIDTH, Rows = gifts } },
		},
		{ Buttons = buttons },
	}
	local left: { Ui.Row } = { header("Heroes", "Heroes", rested, #heroes), { Cards = heroes } }
	return { { Columns = { { Width = HEROES_WIDTH, Rows = left }, { Width = TROOPS_WIDTH, Rows = right } } } }
end

-- ── กองทัพที่บันทึกไว้ ───────────────────────────────────────────

function TroopTrainingVisualize:_savedRows(): { Ui.Row }
	local save, rows = self:_save(), {} :: { Ui.Row }
	for slot = 1, Army.SLOTS do
		local name, saved = `Army {slot}`, (save.Armies or {})[`a{slot}`] :: Army.SavedArmy?
		local function ask(action: string): () -> ()
			return function()
				EventBus:Emit(Events.C2S_ARMY_ACTION, { Slot = slot, Action = action })
			end
		end
		local buttons: { Ui.Button } = {
			{
				Text = "Save my army",
				Color = Ui.COLORS.Blue,
				WhyNot = if next(Army.ToSave(self:_troops())) == nil then "Train some troops first" else nil,
				Sure = if saved then `Replace {name}? Press again to do it.` else nil,
				OnClick = ask("Save"),
			},
		}
		local counts: Army.Counts = {}
		if saved then
			for _, unitEnum in UnitConfig.ALL do
				counts[unitEnum] = saved[GameEnum:GetUnitTypeById(unitEnum)]
			end
			local missing, cost = Army.Missing(saved, self:_troops()), 0
			for _, unitEnum in missing do
				local level = UnitPage.LevelOf(save, unitEnum)
				cost += (UnitConfig:GetUnitLevelDataByEnum(unitEnum, level) :: any).TrainCost
			end
			local train = Ui.buy("Train army", Army.RESOURCE, cost, ask("Train"))
			-- เงินหรือที่ไม่พอก็กดได้: server ฝึกเท่าที่ไหว แล้วบอกว่าขาดอะไร
			train.WhyNot = if #missing == 0 then "You have this army already" else nil
			table.insert(buttons, train)
		end
		table.insert(rows, { Title = name, IsTitle = true, Buttons = buttons })
		table.insert(rows, { Cards = smallCards(save, counts, {}, nil, name), Well = "Nothing saved here yet" })
	end
	return rows
end

-- ── หน้าต่าง ─────────────────────────────────────────────────────

function TroopTrainingVisualize:_upgradeRows(): { Ui.Row }
	local rows: { Ui.Row } = { { Title = "Upgrade one troop at a time", IsTitle = true } }
	for _, unitEnum in UnitConfig.ALL do
		table.insert(rows, UnitPage.UpgradeRow(self:_save(), unitEnum))
	end
	return rows
end

function TroopTrainingVisualize:_rows(): { Ui.Row }
	local rows: { Ui.Row } = if self._tab == TAB.UPGRADE
		then self:_upgradeRows()
		elseif self._tab == TAB.TRAIN then self:_trainRows()
		elseif self._tab == TAB.SAVED then self:_savedRows()
		else self:_armyRows()
	table.insert(
		rows,
		Ui.tabs({ TAB.ARMY, TAB.TRAIN, TAB.SAVED, TAB.UPGRADE }, self._tab, function(tab)
			self._tab = tab
		end)
	)
	return rows
end

-- ทหารและเวทมนตร์ที่พร้อมรบแล้ว
function TroopTrainingVisualize:_ready(): { Army.Troop }
	local ready: { Army.Troop } = {}
	for _, troop: Army.Troop in self:_troops() do
		if troop.DoneAt <= workspace:GetServerTimeNow() then
			table.insert(ready, troop)
		end
	end
	return ready
end

function TroopTrainingVisualize:Start()
	-- ชื่อต้องไม่ซ้ำกับปุ่ม "Army" ข้างล่าง: บทเรียน (TutorialVisualize) หาปุ่มจากชื่อ
	local window = Ui.window("Your Army", function()
		return UnitPage.Rows(self:_save()) or self:_rows()
	end, function()
		return UnitPage.Title() or "Your Army"
	end, UnitPage.WIDTH)
	-- ไม่มีทหารเลย = ไปหน้าฝึกให้เลย
	local function prepare()
		self._tab = if #self:_troops() == 0 then TAB.TRAIN else TAB.ARMY
		UnitPage.Close()
	end

	local shrine = Ui.window("Skill Shrine", function()
		return UnitPage.RollRows(self:_save())
	end, nil, UnitPage.WIDTH)

	Ui.menuButton("Army", function()
		return `Army {Army.Space(self:_ready()).Camp}/{BaseStats.ArmySpace(self:_buildings())}`
	end, function()
		prepare()
		window.Toggle()
	end)

	-- ปุ่ม Raid และปุ่มบนแถบของตึก (BuildingPanelVisualize) → หน้าที่เปิด
	local tabs: { [any]: string } = { Heroes = TAB.ARMY, Troops = TAB.ARMY, Train = TAB.TRAIN }
	EventBus:On(Events.LOCAL_TOGGLE_UI, function(target)
		if target == "Raid" or tabs[target] then
			prepare()
			self._tab = tabs[target] or self._tab
			window.Open()
		elseif target == "Skills" then
			shrine.Open()
		end
	end)
end

return TroopTrainingVisualize.new()
