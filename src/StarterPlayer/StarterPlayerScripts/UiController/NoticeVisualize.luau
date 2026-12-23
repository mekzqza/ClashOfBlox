--!strict
-- ข้อความจาก server ถึงผู้เล่น เช่น "Not enough Crystals"
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Events = require(ReplicatedStorage.Shared.Events)
local EventBus = require(ReplicatedStorage.SystemsShared.EventBus)
local Ui = require(ReplicatedStorage.Utils.Ui)

local NoticeVisualize = {}

function NoticeVisualize:Start()
	EventBus:On(Events.S2C_NOTICE, function(data: { Text: string })
		Ui.toast(data.Text)
	end)
end

return NoticeVisualize
