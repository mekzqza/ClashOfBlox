--!strict
-- ปุ่ม Raid: เปิดหน้ากองทัพก่อน (TroopTrainingVisualize); ปุ่มอื่นบนจอสร้างโดยหน้าต่างที่มันเปิด
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Events = require(ReplicatedStorage.Shared.Events)
local EventBus = require(ReplicatedStorage.SystemsShared.EventBus)
local Ui = require(ReplicatedStorage.Utils.Ui)

local MainInputUiController = {}

function MainInputUiController:Start()
	Ui.menuButton("RaidButton", "Raid", function()
		EventBus:Emit(Events.LOCAL_TOGGLE_UI, "Raid")
	end)
end

return MainInputUiController
