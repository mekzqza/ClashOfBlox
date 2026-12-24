--!strict
-- ส่งเซฟทั้งก้อนให้ผู้เล่นครั้งเดียวตอนเข้าเกม หลังจากนั้น PlayerDataService ส่งเฉพาะ field ที่เปลี่ยน
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local ServiceLocator = require(ServerScriptService.Utils.ServiceLocator)
local Events = require(ReplicatedStorage.Shared.Events)
local EventBus = require(ReplicatedStorage.SystemsShared.EventBus)
local IdempotentGuard = require(ServerScriptService.Utils.IdempotentGuard)
local guard = IdempotentGuard.new("FirstLoadService")

local NOTICE_AFTER = 5 -- วินาที

local FirstLoadService = {}
FirstLoadService.__index = FirstLoadService
function FirstLoadService.new()
	local self = setmetatable({}, FirstLoadService)
	self._PlayerDataService = nil
	self._BuildingService = nil
	return self
end

function FirstLoadService:Init()
	if not guard:MarkInitialized() then
		return
	end
	self._PlayerDataService = ServiceLocator:Get("PlayerDataService")
	self._BuildingService = ServiceLocator:Get("BuildingService")
end

function FirstLoadService:Start()
	if not guard:MarkStarted() then
		return
	end

	EventBus:On(Events.C2S_CLIENT_READY, function(data)
		local player: Player = data.Player
		task.delay(NOTICE_AFTER, function()
			if player.Parent and not self._PlayerDataService:IsDataLoaded(player) then
				EventBus:Emit(Events.S2C_NOTICE, {
					Player = player,
					Text = "Still loading your save, this can take a minute",
				})
			end
		end)
		self._PlayerDataService
			:WaitForData(player)
			:andThen(function()
				self._BuildingService:FinishDue(player)
				local save = self._PlayerDataService:GetPublic(player)
				if save then -- nil = ออกไประหว่างรอ
					EventBus:Emit(Events.S2C_PLAYER_DATA_FIRST_LOAD, { Player = player, Data = save })
				end
			end)
			:catch(function(err)
				warn(`[FirstLoadService] could not send the save to {player.Name}: {err}`)
			end)
	end)
end

return FirstLoadService
