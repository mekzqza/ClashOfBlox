--!strict
-- หน้าต่างฝึกทหาร แสดงตามข้อมูลที่ server ส่งมาเท่านั้น ไม่หักเงินหรือเพิ่มทหารเอง
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Army = require(ReplicatedStorage.Shared.Army)
local BaseStats = require(ReplicatedStorage.Shared.BaseStats)
local GameEnum = require(ReplicatedStorage.Shared.GameEnum)
local UnitConfig = require(ReplicatedStorage.Shared.UnitConfig)
local Events = require(ReplicatedStorage.Shared.Events)
local EventBus = require(ReplicatedStorage.SystemsShared.EventBus)
local Ui = require(ReplicatedStorage.Utils.Ui)

local TroopTrainingVisualize = {}
TroopTrainingVisualize.__index = TroopTrainingVisualize
function TroopTrainingVisualize.new()
	local self = setmetatable({}, TroopTrainingVisualize)
	self._PlayerDataController = nil
	self._window = nil :: Ui.Window?
	return self
end

function TroopTrainingVisualize:SetDependencies(locator)
	self._PlayerDataController = locator:Get("PlayerDataController")
end

function TroopTrainingVisualize:_troops(): { Army.Troop }
	return self._PlayerDataController:Get("Troops") or {}
end

function TroopTrainingVisualize:_space(): number
	return BaseStats.ArmySpace(self._PlayerDataController:Get("PlayerBuildings") or {})
end

function TroopTrainingVisualize:_status(): string
	local troops: { Army.Troop } = self:_troops()
	local text = `{#troops}/{self:_space()} troops`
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

function TroopTrainingVisualize:_rows(): { Ui.Row }
	local troops = self:_troops()
	local balance = self._PlayerDataController:Get(Army.RESOURCE) or 0
	local ready = Army.CountReady(troops, workspace:GetServerTimeNow())
	local all = Army.CountReady(troops, math.huge)

	local rows: { Ui.Row } = { { Text = self:_status(), IsTitle = true } }
	local unitEnum = 1
	local unitData = UnitConfig:GetUnitLevelDataByEnum(unitEnum, Army.TROOP_LEVEL)
	while unitData do
		local readyCount = ready[unitEnum] or 0
		local training = (all[unitEnum] or 0) - readyCount
		local id = unitEnum
		table.insert(rows, {
			Text = `{GameEnum:GetUnitTypeById(unitEnum)}: {readyCount} ready`
				.. (if training > 0 then `, {training} training` else ""),
			Buttons = {
				{
					Text = `{unitData.TrainCost} {Army.RESOURCE}`,
					Enabled = balance >= unitData.TrainCost and #troops < self:_space(),
					OnClick = function()
						EventBus:Emit(Events.C2S_TRAIN_TROOP, { UnitEnum = id })
					end,
				},
			},
		})
		unitEnum += 1
		unitData = UnitConfig:GetUnitLevelDataByEnum(unitEnum, Army.TROOP_LEVEL)
	end
	return rows
end

function TroopTrainingVisualize:_readyTotal(): number
	local total = 0
	for _, count in Army.CountReady(self:_troops(), workspace:GetServerTimeNow()) do
		total += count
	end
	return total
end

function TroopTrainingVisualize:Start()
	local window = Ui.window("Train Troops", function()
		return self:_rows()
	end)
	self._window = window
	Ui.menuButton(1, function()
		return `Army {self:_readyTotal()}/{self:_space()}`
	end, window.Toggle)

	-- กด raid ทั้งที่ไม่มีทหาร BattleController จะไม่เริ่ม raid ให้ เปิดหน้าฝึกแทน
	EventBus:On(Events.LOCAL_TOGGLE_UI, function(targetWindow)
		if targetWindow == "Test_Raid" and self:_readyTotal() == 0 then
			window.Open()
		end
	end)
end

return TroopTrainingVisualize.new()
