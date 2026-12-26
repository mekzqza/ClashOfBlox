--!strict
-- เสียงของหน้าจอ (เสียงของตึกและการรบอยู่ตรงที่วาดภาพของมัน)
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Events = require(ReplicatedStorage.Shared.Events)
local EventBus = require(ReplicatedStorage.SystemsShared.EventBus)
local Simulation = require(ReplicatedStorage.Shared.Simulation)
local Sounds = require(ReplicatedStorage.Utils.Sounds)

local SoundController = {}

local function listen(instance: Instance)
	if instance:IsA("GuiButton") then
		instance.Activated:Connect(function()
			Sounds.play("Click")
		end)
	end
end

function SoundController:Start()
	local gui = Players.LocalPlayer:WaitForChild("PlayerGui")
	for _, instance in gui:GetDescendants() do
		listen(instance)
	end
	gui.DescendantAdded:Connect(listen)

	EventBus:On(Events.S2C_NOTICE, function()
		Sounds.play("Notice")
	end)
	EventBus:On(Events.LOCAL_DATA_CHANGED, function(change)
		if string.find(change.Key, "^TroopLevels%.") then -- เซฟที่เพิ่งโหลดมาทั้งก้อน ไม่ใช่ทีละตัวแบบนี้
			Sounds.play(if change.Value.DoneAt > workspace:GetServerTimeNow() then "Research" else "Done")
		end
	end)
	EventBus:On(Events.LOCAL_RAID_ENDED, function(result: Simulation.Result?)
		if result then
			Sounds.play(if result.Stars > 0 then "Win" else "Lose")
		end
	end)
end

return SoundController
