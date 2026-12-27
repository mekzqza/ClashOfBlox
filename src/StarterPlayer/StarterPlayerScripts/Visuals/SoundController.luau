--!strict
-- เพลง และเสียงของหน้าจอ (เสียงของตึกและการรบอยู่ตรงที่วาดภาพของมัน)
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

	Sounds.scene("Home")
	EventBus:On(Events.LOCAL_MODE_CHANGED, function(mode)
		Sounds.scene(if mode == "OwnHome" then "Home" else nil) -- ยังหาคู่ต่อสู้อยู่: เงียบ
	end)
	EventBus:On(Events.LOCAL_RAID_FOUND, function(raid)
		Sounds.scene("Battle")
		if not raid.Replay then
			Sounds.play("RaidFound")
		end
	end)

	EventBus:On(Events.S2C_NOTICE, function()
		Sounds.play("Notice")
	end)
	local gems = math.huge
	EventBus:On(Events.LOCAL_DATA_CHANGED, function(change)
		if change.Key == "Gems" then
			if change.Value < gems and gems < math.huge then -- Gems หายไปทางเดียวคือซื้อของ
				Sounds.play("Buy")
			end
			gems = change.Value
		end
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
