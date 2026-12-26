--!strict
-- หน้าต่างกองทัพ: ดูว่ามีใครบ้าง ฝึก และอัปเกรด แตะใครก็เปิดหน้าของคนนั้น (UnitPage)
-- แสดงตามข้อมูลที่ server ส่งมาเท่านั้น ไม่หักเงินหรือเพิ่มทหารเอง
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Army = require(ReplicatedStorage.Shared.Army)
local BaseStats = require(ReplicatedStorage.Shared.BaseStats)
local GameEnum = require(ReplicatedStorage.Shared.GameEnum)
local ItemConfig = require(ReplicatedStorage.Shared.ItemConfig)
local UnitConfig = require(ReplicatedStorage.Shared.UnitConfig)
local Events = require(ReplicatedStorage.Shared.Events)
local EventBus = require(ReplicatedStorage.SystemsShared.EventBus)
local Ui = require(ReplicatedStorage.Utils.Ui)
local UnitPage = require(ReplicatedStorage.Utils.UnitPage)

local TAB = { ARMY = "My army", TRAIN = "Train", SAVED = "Saved", UPGRADE = "Upgrade" }
local STILL_TRAINING = "Your troops are still training"
local MANY = 5 -- ปุ่มฝึกทีละหลายตัว
local HEROES_WIDTH = 404 -- การ์ดใหญ่สามใบ
local TROOPS_WIDTH = Ui.rowWidth(UnitPage.WIDTH) - HEROES_WIDTH - 10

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
	local buildings = self:_buildings()
	local used, space, spellSpace =
		Army.Space(troops, buildings), BaseStats.ArmySpace(buildings), Army.SpellSpace(buildings)
	local nextReady = self:_nextReady()
	local text = `Army space: {used.Camp}/{space}`
		.. (if spellSpace > 0 then `, spells: {used.Spells}/{spellSpace}` else "")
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

-- แตะการ์ด = ฝึกหนึ่งตัว
function TroopTrainingVisualize:_trainCard(unitEnum: number, ready: number, training: number): Ui.Card
	local level, space = UnitPage.LevelOf(self:_save(), unitEnum), UnitConfig.SpaceOf(unitEnum)
	local cost = (UnitConfig:GetUnitLevelDataByEnum(unitEnum, level) :: any).TrainCost
	local freeSpace = Army.FreeSpace(self:_troops(), self:_buildings(), unitEnum)
	local train = UnitPage.Ask(unitEnum, "Train")
	local card: Ui.Card = {
		Name = GameEnum:GetUnitTypeById(unitEnum),
		Title = nameOf(unitEnum),
		Picture = self:_picture(unitEnum),
		Color = Ui.unitColor(unitEnum),
		Level = level,
		Count = if ready > 0 then `x{ready}` else nil,
		Badge = if training > 0 then `+{training}` else nil,
		Info = describe(unitEnum) .. (if space > 1 then ` Takes {space} spaces.` else ""),
		OnClick = train,
	}
	local missing = UnitPage.Missing(self:_save(), unitEnum, level)
	if missing then
		local _, needed = Army.Needs(unitEnum, level)
		card.Amounts = { { Icon = "Lock", Text = `Altar {needed}` } }
		card.WhyNot = `You need {missing} first`
		card.IsOff = true
		return card
	end

	local isFull = freeSpace < space
	local one = Ui.buy(nil, Army.RESOURCE, cost, train)
	local many = Ui.buy(`x{MANY}`, Army.RESOURCE, cost * MANY, function()
		for _ = 1, MANY do
			train()
		end
	end)
	many.Amounts = nil
	many.WhyNot = if freeSpace < space * MANY then `No room for {MANY} more` else many.WhyNot
	card.Amounts = one.Amounts
	card.WhyNot = if isFull then "Your army is full" else one.WhyNot
	card.IsOff = isFull
	card.Button = many
	return card
end

function TroopTrainingVisualize:_trainRows(): { Ui.Row }
	local now = workspace:GetServerTimeNow()
	local ready, all = Army.CountReady(self:_troops(), now), Army.CountReady(self:_troops(), math.huge)
	local troops: { Ui.Card }, spells: { Ui.Card } = {}, {}
	for _, unitEnum in UnitConfig.ALL do
		if not UnitConfig.IsHero(unitEnum) then -- ฮีโร่มีอยู่แล้วตัวเดียว
			local count = ready[unitEnum] or 0
			local card = self:_trainCard(unitEnum, count, (all[unitEnum] or 0) - count)
			table.insert(if UnitConfig.SpellOf(unitEnum) then spells else troops, card)
		end
	end
	return { self:_spaceRow(), { Cards = troops }, { Title = "Spells", IsTitle = true }, { Cards = spells } }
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

local function header(title: string, amounts: { Ui.Amount }): Ui.Row
	return { IsTitle = true, IsSmall = true, Title = title, Amounts = amounts }
end

function TroopTrainingVisualize:_armyRows(): { Ui.Row }
	local save, buildings = self:_save(), self:_buildings()
	local heroes: { Ui.Card } = {}
	for _, unitEnum in UnitPage.UNITS do
		if UnitConfig.IsHero(unitEnum) then
			table.insert(heroes, UnitPage.HeroCard(save, unitEnum))
		end
	end
	local raid: Ui.Button = {
		Text = "Raid",
		Color = Ui.COLORS.Gold,
		WhyNot = if self:_isTraining() then STILL_TRAINING else nil,
		OnClick = function()
			Ui.closeWindow()
			EventBus:Emit(Events.LOCAL_TOGGLE_UI, "Test_Raid")
		end,
	}

	local used, spellSpace = Army.Space(self:_troops(), buildings), Army.SpellSpace(buildings)
	local counts = Army.Count(self:_troops(), workspace:GetServerTimeNow())
	local camp: { Ui.Amount } = { { Icon = "Space", Text = `{used.Camp}/{BaseStats.ArmySpace(buildings)}` } }
	local nextReady = self:_nextReady()
	if nextReady then
		table.insert(camp, 1, { Icon = "Time", Text = nextReady })
	end
	local troops: { Ui.Row } = {
		header("Troops", camp),
		{ Cards = smallCards(save, counts.Ready, counts.Training, false), Well = "Open Train and tap a troop" },
		header("Spells", { { Icon = "Spells", Text = `{used.Spells}/{spellSpace}` } }),
		{
			Cards = smallCards(save, counts.Ready, counts.Training, true),
			Well = if spellSpace > 0 then "Open Train and tap a spell" else "Build a Spell Forge to keep spells",
		},
	}
	if used.Gifts > 0 then
		table.insert(troops, header("From your clan", { { Icon = "Clan", Text = `{used.Gifts}` } }))
		table.insert(troops, { Cards = smallCards(save, counts.Gifts, {}), Well = "" })
	end
	local left: { Ui.Row } = { { Cards = heroes }, { Buttons = { raid } } }
	return { { Columns = { { Width = HEROES_WIDTH, Rows = left }, { Width = TROOPS_WIDTH, Rows = troops } } } }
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

-- ที่ที่ทหารพร้อมรบใช้อยู่; 0 = ไม่มีทหารพร้อมรบ
function TroopTrainingVisualize:_readySpace(): number
	local space = 0
	for unitEnum, count in Army.CountReady(self:_troops(), workspace:GetServerTimeNow()) do
		space += count * UnitConfig.SpaceOf(unitEnum)
	end
	return space
end

-- มีทหาร แต่ยังฝึกไม่เสร็จสักตัว
function TroopTrainingVisualize:_isTraining(): boolean
	return #self:_troops() > 0 and self:_readySpace() == 0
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

	Ui.menuButton("Army", function()
		local buildings = self:_buildings()
		-- ที่ว่างใน Spell Forge ไม่นับ: ทหารเข้าไปอยู่ไม่ได้
		local space = BaseStats.ArmySpace(buildings) + Army.Space(self:_troops(), buildings).Spells
		return `Army {self:_readySpace()}/{space}`, UnitPage.Rolls(self:_save())
	end, function()
		prepare()
		window.Toggle()
	end)

	-- ปุ่มบนแถบของตึก (BuildingPanelVisualize) → หน้าที่เปิด
	local tabs: { [any]: string } = { Heroes = TAB.ARMY, Train = TAB.TRAIN }
	EventBus:On(Events.LOCAL_TOGGLE_UI, function(target)
		-- กด raid ทั้งที่ไม่มีทหาร BattleController จะไม่เริ่ม raid ให้ เปิดหน้าต่างนี้แทน
		local isEmptyRaid = target == "Test_Raid" and self:_readySpace() == 0
		if isEmptyRaid or tabs[target] then
			prepare()
			self._tab = tabs[target] or self._tab
			window.Open()
		end
		if isEmptyRaid and self:_isTraining() then
			Ui.toast(STILL_TRAINING)
		end
	end)
end

return TroopTrainingVisualize.new()
