--!strict
-- หน้าต่างฝึกและอัปเกรดทหาร แสดงตามข้อมูลที่ server ส่งมาเท่านั้น ไม่หักเงินหรือเพิ่มทหารเอง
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
	Lightning = "⚡",
	Healing = "💚",
	Rage = "🔥",
	Knight = "🛡️",
}

local TroopTrainingVisualize = {}
TroopTrainingVisualize.__index = TroopTrainingVisualize
function TroopTrainingVisualize.new()
	local self = setmetatable({}, TroopTrainingVisualize)
	self._PlayerDataController = nil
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
	local own, gifts = Army.Space(troops)
	local text = `Army space: {own}/{BaseStats.ArmySpace(self:_buildings())}`
		.. (if gifts > 0 then ` +{gifts} from your clan` else "")
	if #troops == 0 then
		return "You need troops to raid"
	end
	for _, troop in troops do -- เรียงตามคิวอยู่แล้ว ตัวแรกที่ยังไม่เสร็จ = เสร็จก่อน
		local left = troop.DoneAt - workspace:GetServerTimeNow()
		if left > 0 then
			return `{text}, next ready in {Ui.time(left)}`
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
		Text = (if missing
			then unitType
			elseif left > 0 then `{unitType}: rests for {Ui.time(left)}`
			else `{unitType}: ready`) .. `\n{(UnitConfig:GetUnitData(unitType) :: any).Description}`,
		Buttons = if button then { button } else nil,
	}
end

function TroopTrainingVisualize:_trainRows(): { Ui.Row }
	local now = workspace:GetServerTimeNow()
	local troops = self:_troops()
	local balance = self._PlayerDataController:Get(Army.RESOURCE) or 0
	local used = Army.Space(troops)
	local freeSpace = BaseStats.ArmySpace(self:_buildings()) - used
	local ready = Army.CountReady(troops, now)
	local all = Army.CountReady(troops, math.huge)

	local rows: { Ui.Row } = { { Text = self:_status(), IsTitle = true } }
	for _, unitEnum in UnitConfig.ALL do
		if UnitConfig.IsHero(unitEnum) then
			table.insert(rows, self:_heroRow(unitEnum))
			continue
		end
		local level = Army.LevelOf(self:_troopLevels(), unitEnum, now)
		local cost = (UnitConfig:GetUnitLevelDataByEnum(unitEnum, level) :: any).TrainCost
		local readyCount = ready[unitEnum] or 0
		local training = (all[unitEnum] or 0) - readyCount
		local missing = self:_missing(unitEnum, level)
		local unitType = GameEnum:GetUnitTypeById(unitEnum)
		local space = UnitConfig.SpaceOf(unitEnum)
		table.insert(rows, {
			Picture = pictureOf(unitType, level),
			Text = `{unitType}: {readyCount} ready`
				.. (if training > 0 then `, {training} training` else "")
				.. `\n{(UnitConfig:GetUnitData(unitType) :: any).Description}`
				.. (if space > 1 then ` Takes {space} spaces.` else ""),
			Buttons = {
				{
					Text = if missing then `Needs {missing}` else `{cost} {Army.RESOURCE}`,
					Enabled = not missing and freeSpace >= space and balance >= cost,
					OnClick = ask(unitEnum, "Train"),
				},
			},
		})
	end
	return rows
end

function TroopTrainingVisualize:_levelRows(): { Ui.Row }
	local now = workspace:GetServerTimeNow()
	local rows: { Ui.Row } = { { Text = "One troop at a time", IsTitle = true } }
	for _, unitEnum in UnitConfig.ALL do
		local level = Army.LevelOf(self:_troopLevels(), unitEnum, now)
		table.insert(
			rows,
			upgradeRow({
				Name = GameEnum:GetUnitTypeById(unitEnum),
				Picture = pictureOf(GameEnum:GetUnitTypeById(unitEnum), level),
				Level = level,
				Now = UnitConfig:GetUnitLevelDataByEnum(unitEnum, level),
				Next = UnitConfig:GetUnitLevelDataByEnum(unitEnum, level + 1),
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

-- ที่ที่ทหารพร้อมรบใช้อยู่; 0 = ไม่มีทหารพร้อมรบ
function TroopTrainingVisualize:_readySpace(): number
	local space = 0
	for unitEnum, count in Army.CountReady(self:_troops(), workspace:GetServerTimeNow()) do
		space += count * UnitConfig.SpaceOf(unitEnum)
	end
	return space
end

function TroopTrainingVisualize:Start()
	local training = Ui.window("Train Troops", function()
		return self:_trainRows()
	end)
	local button = Ui.menuButton(1, "🛡️", function()
		return `Army {self:_readySpace()}/{BaseStats.ArmySpace(self:_buildings())}`
	end, training.Toggle)
	button.Name = "Army"

	local levels = Ui.window("Troop Levels", function()
		return self:_levelRows()
	end)
	Ui.menuButton(2, "⭐", "Troop levels", levels.Toggle)

	-- กด raid ทั้งที่ไม่มีทหาร BattleController จะไม่เริ่ม raid ให้ เปิดหน้าฝึกแทน
	EventBus:On(Events.LOCAL_TOGGLE_UI, function(targetWindow)
		if targetWindow == "Test_Raid" and self:_readySpace() == 0 then
			training.Open()
		end
	end)
end

return TroopTrainingVisualize.new()
