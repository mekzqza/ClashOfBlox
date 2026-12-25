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
local upgradeRow = require(ReplicatedStorage.Utils.UpgradeRow)

-- ใช้จนกว่าจะมีโมเดลชื่อเดียวกันใน Assets.Units
local ICONS: { [string]: string } = {
	Goblin = "👺",
	Barbarian = "🪓",
	Zombie = "🧟",
	Archer = "🏹",
	Bomber = "💣",
	Wizard = "🔮",
	Gargoyle = "🦇",
	Ogre = "👹",
	Airship = "🎈",
	Wyvern = "🐉",
	Lightning = "⚡",
	Healing = "💚",
	Rage = "🔥",
	Knight = "🛡️",
	Golem = "🗿",
	CrystalWarden = "🔷",
}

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

function TroopTrainingVisualize:_troopLevels(): Army.TroopLevels
	return self._PlayerDataController:Get("TroopLevels") or {}
end

function TroopTrainingVisualize:_buildings(): BaseStats.Buildings
	return self._PlayerDataController:Get("PlayerBuildings") or {}
end

local function pictureOf(unitType: string, level: number): Ui.Picture
	local units = ReplicatedStorage:WaitForChild("Assets"):WaitForChild("Units")
	return { Folder = units:FindFirstChild(unitType), Level = level, Icon = ICONS[unitType] or "❔" }
end

local function ask(unitEnum: number, action: string): () -> ()
	return function()
		EventBus:Emit(Events.C2S_TROOP_ACTION, { UnitEnum = unitEnum, Action = action })
	end
end

function TroopTrainingVisualize:_status(): string
	local troops: { Army.Troop } = self:_troops()
	local buildings = self:_buildings()
	local used, spellSpace = Army.Space(troops, buildings), Army.SpellSpace(buildings)
	local text = `Army space: {used.Camp}/{BaseStats.ArmySpace(buildings)}`
		.. (if spellSpace > 0 then `, spells: {used.Spells}/{spellSpace}` else "")
		.. (if used.Gifts > 0 then ` +{used.Gifts} from your clan` else "")
	if #troops == 0 then
		return "You need troops to raid"
	end
	for _, troop in troops do -- เรียงตามคิวอยู่แล้ว ตัวแรกที่ยังไม่เสร็จ = เสร็จก่อน
		local left = troop.DoneAt - workspace:GetServerTimeNow()
		if left > 0 then
			return `{text}\nnext ready in {Ui.time(left)}`
		end
	end
	return text
end

-- "Summon Altar level 2" ถ้ายังไม่ถึง; nil = ถึงแล้ว
function TroopTrainingVisualize:_missing(unitEnum: number, level: number): string?
	local buildingType, needed = Army.Needs(unitEnum, level)
	return if needed > BaseStats.LevelOf(self:_buildings(), buildingType)
		then `{GameEnum.Display(buildingType)} level {needed}`
		else nil
end

function TroopTrainingVisualize:_heroRow(unitEnum: number): Ui.Row
	local unitType = GameEnum:GetUnitTypeById(unitEnum)
	local readyAt = (self._PlayerDataController:Get("HeroReadyAt") or {} :: any)[unitType] or 0
	local left: number = readyAt - workspace:GetServerTimeNow()
	local missing = self:_missing(unitEnum, 1)
	local name = GameEnum.Display(unitType)

	local button: Ui.Button? = nil
	if missing then
		button = { Text = `Needs {missing}`, Enabled = false, OnClick = ask(unitEnum, "Recover") }
	elseif left > 0 then
		local price = BaseStats.FinishPrice(left)
		button = {
			Text = `Ready now: {price} Gems`,
			Enabled = (self._PlayerDataController:Get("Gems") or 0) >= price,
			OnClick = ask(unitEnum, "Recover"),
		}
	end
	return {
		Picture = pictureOf(unitType, Army.LevelOf(self:_troopLevels(), unitEnum, workspace:GetServerTimeNow())),
		Text = (if missing then name elseif left > 0 then `{name}: rests for {Ui.time(left)}` else `{name}: ready`)
			.. `\n{(UnitConfig:GetUnitData(unitType) :: any).Description}`,
		Buttons = if button then { button } else nil,
	}
end

function TroopTrainingVisualize:_trainRows(): { Ui.Row }
	local now = workspace:GetServerTimeNow()
	local troops = self:_troops()
	local balance = self._PlayerDataController:Get(Army.RESOURCE) or 0
	local ready = Army.CountReady(troops, now)
	local all = Army.CountReady(troops, math.huge)

	local rows: { Ui.Row } = {}
	for _, unitEnum in UnitConfig.ALL do
		if UnitConfig.IsHero(unitEnum) then
			continue -- มีอยู่แล้วตัวเดียว
		end
		local level = Army.LevelOf(self:_troopLevels(), unitEnum, now)
		local cost = (UnitConfig:GetUnitLevelDataByEnum(unitEnum, level) :: any).TrainCost
		local readyCount = ready[unitEnum] or 0
		local training = (all[unitEnum] or 0) - readyCount
		local missing = self:_missing(unitEnum, level)
		local unitType = GameEnum:GetUnitTypeById(unitEnum)
		local space = UnitConfig.SpaceOf(unitEnum)
		local freeSpace = Army.FreeSpace(troops, self:_buildings(), unitEnum)
		local train = ask(unitEnum, "Train")
		local buttons: { Ui.Button } = {
			{
				Text = if missing then `Needs {missing}` else `{cost} {Army.RESOURCE}`,
				Enabled = not missing and freeSpace >= space and balance >= cost,
				OnClick = train,
			},
		}
		if not missing then
			table.insert(buttons, {
				Text = `x{MANY}`,
				Enabled = freeSpace >= space * MANY and balance >= cost * MANY,
				OnClick = function()
					for _ = 1, MANY do
						train()
					end
				end,
			})
		end
		table.insert(rows, {
			Picture = pictureOf(unitType, level),
			Text = `{GameEnum.Display(unitType)}: {readyCount} ready`
				.. (if training > 0 then `, {training} training` else "")
				.. `\n{(UnitConfig:GetUnitData(unitType) :: any).Description}`
				.. (if space > 1 then ` Takes {space} spaces.` else ""),
			Buttons = buttons,
		})
	end
	return rows
end

-- ทุกอย่างที่มีอยู่ตอนนี้ รวมฮีโร่
function TroopTrainingVisualize:_troopRows(): { Ui.Row }
	local now = workspace:GetServerTimeNow()
	local ready: { [number]: number }, training: { [number]: number }, gifts: { [number]: number } = {}, {}, {}
	for _, troop: Army.Troop in self:_troops() do
		local count = if troop.DoneAt > now then training elseif troop.IsGift then gifts else ready
		count[troop.UnitEnum] = (count[troop.UnitEnum] or 0) + 1
	end

	local rows: { Ui.Row } = {}
	for _, unitEnum in UnitConfig.ALL do
		if UnitConfig.IsHero(unitEnum) then
			table.insert(rows, self:_heroRow(unitEnum))
			continue
		end
		local texts: { string }, buttons: { Ui.Button } = {}, {}
		if ready[unitEnum] then
			table.insert(texts, `{ready[unitEnum]} ready`)
			table.insert(buttons, { Text = "Dismiss 1", OnClick = ask(unitEnum, "Dismiss") })
		end
		if gifts[unitEnum] then
			table.insert(texts, `{gifts[unitEnum]} from your clan`)
		end
		if training[unitEnum] then
			table.insert(texts, `{training[unitEnum]} training`)
			table.insert(buttons, { Text = "Cancel 1", OnClick = ask(unitEnum, "Cancel") })
		end
		if #texts > 0 then
			local unitType = GameEnum:GetUnitTypeById(unitEnum)
			table.insert(rows, {
				Picture = pictureOf(unitType, Army.LevelOf(self:_troopLevels(), unitEnum, now)),
				Text = `{GameEnum.Display(unitType)}: {table.concat(texts, ", ")}`,
				Buttons = buttons,
			})
		end
	end
	return rows
end

function TroopTrainingVisualize:_levelRows(): { Ui.Row }
	local now = workspace:GetServerTimeNow()
	local rows: { Ui.Row } = {}
	for _, unitEnum in UnitConfig.ALL do
		local level = Army.LevelOf(self:_troopLevels(), unitEnum, now)
		table.insert(
			rows,
			upgradeRow({
				Name = GameEnum.Display(GameEnum:GetUnitTypeById(unitEnum)),
				Picture = pictureOf(GameEnum:GetUnitTypeById(unitEnum), level),
				Level = level,
				Now = UnitConfig:GetUnitLevelDataByEnum(unitEnum, level),
				Next = Army.LevelData(unitEnum, level + 1, self:_buildings()),
				DoneAt = Army.UpgradeDoneAt(self:_troopLevels(), unitEnum, now),
				Resource = Army.RESOURCE,
				Needs = self:_missing(unitEnum, level + 1),
				OnUpgrade = ask(unitEnum, "Upgrade"),
				OnFinishNow = ask(unitEnum, "FinishNow"),
			}, self._PlayerDataController)
		)
	end
	return rows
end

function TroopTrainingVisualize:_rows(): { Ui.Row }
	local isLevels = self._tab == TAB.LEVELS
	local content: { Ui.Row } = if isLevels
		then self:_levelRows()
		elseif self._tab == TAB.TROOPS then self:_troopRows()
		else self:_trainRows()
	table.insert(content, 1, {
		Text = if isLevels then "Upgrade one troop at a time" else self:_status(),
		IsTitle = true,
		Buttons = Ui.tabs({ TAB.TRAIN, TAB.TROOPS, TAB.LEVELS }, self._tab, function(tab)
			self._tab = tab
		end),
	})
	return content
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
		return self:_rows()
	end)
	local button = Ui.menuButton(1, "🛡️", function()
		local buildings = self:_buildings()
		-- ที่ว่างใน Spell Forge ไม่นับ: ทหารเข้าไปอยู่ไม่ได้
		return `Army {self:_readySpace()}/{BaseStats.ArmySpace(buildings) + Army.Space(self:_troops(), buildings).Spells}`
	end, window.Toggle)
	button.Name = "Army"

	-- กด raid ทั้งที่ไม่มีทหาร BattleController จะไม่เริ่ม raid ให้ เปิดหน้าฝึกแทน
	EventBus:On(Events.LOCAL_TOGGLE_UI, function(targetWindow)
		if targetWindow == "Test_Raid" and self:_readySpace() == 0 then
			self._tab = TAB.TRAIN
			window.Open()
		end
	end)
end

return TroopTrainingVisualize.new()
