--!strict
-- หน้าต่างกองทัพ: ฝึก ดูว่ามีใครบ้าง และอัปเกรด แสดงตามข้อมูลที่ server ส่งมาเท่านั้น ไม่หักเงินหรือเพิ่มทหารเอง
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Army = require(ReplicatedStorage.Shared.Army)
local BaseStats = require(ReplicatedStorage.Shared.BaseStats)
local GameEnum = require(ReplicatedStorage.Shared.GameEnum)
local UnitConfig = require(ReplicatedStorage.Shared.UnitConfig)
local Events = require(ReplicatedStorage.Shared.Events)
local EventBus = require(ReplicatedStorage.SystemsShared.EventBus)
local Ui = require(ReplicatedStorage.Utils.Ui)
local UnitPage = require(ReplicatedStorage.Utils.UnitPage)
local upgradeRow = require(ReplicatedStorage.Utils.UpgradeRow)

local TAB = { TRAIN = "Train", TROOPS = "Troops", LEVELS = "Levels" }
local MANY = 5 -- ปุ่มฝึกทีละหลายตัว

local TroopTrainingVisualize = {}
TroopTrainingVisualize.__index = TroopTrainingVisualize
function TroopTrainingVisualize.new()
	local self = setmetatable({}, TroopTrainingVisualize)
	self._PlayerDataController = nil
	self._tab = TAB.TRAIN
	return self
end

function TroopTrainingVisualize:SetDependencies(locator)
	self._PlayerDataController = locator:Get("PlayerDataController")
end

function TroopTrainingVisualize:_troops(): { Army.Troop }
	return self._PlayerDataController:Get("Troops") or {}
end

function TroopTrainingVisualize:_buildings(): BaseStats.Buildings
	return self._PlayerDataController:Get("PlayerBuildings") or {}
end

function TroopTrainingVisualize:_levelOf(unitEnum: number): number
	return Army.LevelOf(self._PlayerDataController:Get("TroopLevels") or {}, unitEnum, workspace:GetServerTimeNow())
end

function TroopTrainingVisualize:_picture(unitEnum: number): Ui.Picture
	return Ui.picture("Units", GameEnum:GetUnitTypeById(unitEnum), self:_levelOf(unitEnum))
end

local function nameOf(unitEnum: number): string
	return GameEnum.Display(GameEnum:GetUnitTypeById(unitEnum))
end

local function describe(unitEnum: number): string
	return (UnitConfig:GetUnitData(GameEnum:GetUnitTypeById(unitEnum)) :: any).Description
end

local function ask(unitEnum: number, action: string): () -> ()
	return function()
		EventBus:Emit(Events.C2S_TROOP_ACTION, { UnitEnum = unitEnum, Action = action })
	end
end

-- ตึกและ level ที่ยังขาด; nil = ครบแล้ว
function TroopTrainingVisualize:_missing(unitEnum: number, level: number): (string?, number)
	local buildingType, needed = Army.Needs(unitEnum, level)
	return if needed > BaseStats.LevelOf(self:_buildings(), buildingType) then GameEnum.Display(buildingType) else nil,
		needed
end

function TroopTrainingVisualize:_spaceRow(): Ui.Row
	local troops: { Army.Troop } = self:_troops()
	local buildings = self:_buildings()
	local used, space, spellSpace =
		Army.Space(troops, buildings), BaseStats.ArmySpace(buildings), Army.SpellSpace(buildings)
	local text = `Army space: {used.Camp}/{space}`
		.. (if spellSpace > 0 then `, spells: {used.Spells}/{spellSpace}` else "")
		.. (if used.Gifts > 0 then `, +{used.Gifts} from your clan` else "")
	for _, troop in troops do -- เรียงตามคิวอยู่แล้ว ตัวแรกที่ยังไม่เสร็จ = เสร็จก่อน
		local left = troop.DoneAt - workspace:GetServerTimeNow()
		if left > 0 then
			text ..= `, next ready in {Ui.time(left)}`
			break
		end
	end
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
	local level, space = self:_levelOf(unitEnum), UnitConfig.SpaceOf(unitEnum)
	local cost = (UnitConfig:GetUnitLevelDataByEnum(unitEnum, level) :: any).TrainCost
	local freeSpace = Army.FreeSpace(self:_troops(), self:_buildings(), unitEnum)
	local missing, needed = self:_missing(unitEnum, level)
	local train = ask(unitEnum, "Train")
	local card: Ui.Card = {
		Name = GameEnum:GetUnitTypeById(unitEnum),
		Title = nameOf(unitEnum),
		Picture = self:_picture(unitEnum),
		Color = if UnitConfig.SpellOf(unitEnum) then Ui.COLORS.Orange else Ui.COLORS.Aethers,
		Level = level,
		Count = if ready > 0 then `x{ready}` else nil,
		Badge = if training > 0 then `+{training}` else nil,
		Info = describe(unitEnum) .. (if space > 1 then ` Takes {space} spaces.` else ""),
		OnClick = train,
	}
	if missing then
		card.Amounts = { { Icon = "Lock", Text = `Altar {needed}` } }
		card.WhyNot = `You need a level {needed} {missing} first`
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

function TroopTrainingVisualize:_heroRow(unitEnum: number): Ui.Row
	local readyAt = (self._PlayerDataController:Get("HeroReadyAt") or {} :: any)[GameEnum:GetUnitTypeById(unitEnum)]
		or 0
	local left: number = readyAt - workspace:GetServerTimeNow()
	local missing, needed = self:_missing(unitEnum, 1)
	local status: Ui.Amount = { Icon = "Raid", Text = "ready" }
	local buttons: { Ui.Button } = {}
	if missing then
		status = { Icon = "Lock", Text = `Needs {missing} level {needed}` }
	elseif left > 0 then
		status = { Icon = "Time", Text = `rests for {Ui.time(left)}` }
		table.insert(buttons, Ui.buy("Ready now", "Gems", BaseStats.FinishPrice(left), ask(unitEnum, "Recover")))
	end
	if (UnitConfig:GetUnitData(GameEnum:GetUnitTypeById(unitEnum)) :: any).IsPlayer then
		table.insert(buttons, {
			Text = "Skills",
			OnClick = function()
				UnitPage.Open(unitEnum)
			end,
		})
	end
	return {
		Picture = self:_picture(unitEnum),
		Title = nameOf(unitEnum),
		Text = describe(unitEnum),
		Amounts = { status },
		Buttons = buttons,
	}
end

-- ทุกอย่างที่มีอยู่ตอนนี้ รวมฮีโร่
function TroopTrainingVisualize:_troopRows(): { Ui.Row }
	local now = workspace:GetServerTimeNow()
	local ready: { [number]: number }, training: { [number]: number }, gifts: { [number]: number } = {}, {}, {}
	for _, troop: Army.Troop in self:_troops() do
		local count = if troop.DoneAt > now then training elseif troop.IsGift then gifts else ready
		count[troop.UnitEnum] = (count[troop.UnitEnum] or 0) + 1
	end

	local rows: { Ui.Row } = { self:_spaceRow() }
	for _, unitEnum in UnitConfig.ALL do
		if UnitConfig.IsHero(unitEnum) then
			table.insert(rows, self:_heroRow(unitEnum))
			continue
		end
		local amounts: { Ui.Amount }, buttons: { Ui.Button } = {}, {}
		if ready[unitEnum] then
			table.insert(amounts, { Icon = "Raid", Text = `{ready[unitEnum]} ready` })
			table.insert(buttons, { Text = "Dismiss 1", Color = Ui.COLORS.Red, OnClick = ask(unitEnum, "Dismiss") })
		end
		if gifts[unitEnum] then
			table.insert(amounts, { Icon = "Clan", Text = `{gifts[unitEnum]} from your clan` })
		end
		if training[unitEnum] then
			table.insert(amounts, { Icon = "Time", Text = `{training[unitEnum]} training` })
			table.insert(buttons, { Text = "Cancel 1", Color = Ui.COLORS.Blue, OnClick = ask(unitEnum, "Cancel") })
		end
		if #amounts > 0 then
			table.insert(rows, {
				Picture = self:_picture(unitEnum),
				Title = nameOf(unitEnum),
				Amounts = amounts,
				Buttons = buttons,
			})
		end
	end
	return rows
end

function TroopTrainingVisualize:_levelRows(): { Ui.Row }
	local now = workspace:GetServerTimeNow()
	local rows: { Ui.Row } = { { Title = "Upgrade one troop at a time", IsTitle = true } }
	for _, unitEnum in UnitConfig.ALL do
		local level: number = self:_levelOf(unitEnum)
		local missing, needed = self:_missing(unitEnum, level + 1)
		table.insert(
			rows,
			upgradeRow({
				Name = nameOf(unitEnum),
				Picture = self:_picture(unitEnum),
				Level = level,
				Now = UnitConfig:GetUnitLevelDataByEnum(unitEnum, level),
				Next = Army.LevelData(unitEnum, level + 1, self:_buildings()),
				DoneAt = Army.UpgradeDoneAt(self._PlayerDataController:Get("TroopLevels") or {}, unitEnum, now),
				Resource = Army.RESOURCE,
				Needs = if missing then `{missing} level {needed}` else nil,
				OnUpgrade = ask(unitEnum, "Upgrade"),
				OnFinishNow = ask(unitEnum, "FinishNow"),
			})
		)
	end
	return rows
end

function TroopTrainingVisualize:_rows(): { Ui.Row }
	local rows: { Ui.Row } = if self._tab == TAB.LEVELS
		then self:_levelRows()
		elseif self._tab == TAB.TROOPS then self:_troopRows()
		else self:_trainRows()
	table.insert(
		rows,
		Ui.tabs({ TAB.TRAIN, TAB.TROOPS, TAB.LEVELS }, self._tab, function(tab)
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

function TroopTrainingVisualize:Start()
	-- ชื่อต้องไม่ซ้ำกับปุ่ม "Army" ข้างล่าง: บทเรียน (TutorialVisualize) หาปุ่มจากชื่อ
	local window = Ui.window("Your Army", function()
		return UnitPage.Rows(self._PlayerDataController:GetAll()) or self:_rows()
	end, function()
		return UnitPage.Title() or "Your Army"
	end, UnitPage.WIDTH)
	Ui.menuButton("Army", function()
		local buildings = self:_buildings()
		-- ที่ว่างใน Spell Forge ไม่นับ: ทหารเข้าไปอยู่ไม่ได้
		local space = BaseStats.ArmySpace(buildings) + Army.Space(self:_troops(), buildings).Spells
		return `Army {self:_readySpace()}/{space}`, UnitPage.Rolls(self._PlayerDataController:GetAll())
	end, function()
		UnitPage.Close()
		window.Toggle()
	end)

	-- กด raid ทั้งที่ไม่มีทหาร BattleController จะไม่เริ่ม raid ให้ เปิดหน้าฝึกแทน
	EventBus:On(Events.LOCAL_TOGGLE_UI, function(targetWindow)
		if targetWindow == "Test_Raid" and self:_readySpace() == 0 then
			self._tab = TAB.TRAIN
			UnitPage.Close()
			window.Open()
		end
	end)
end

return TroopTrainingVisualize.new()
