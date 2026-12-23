--!strict
-- แจก XP และขึ้น level ให้ผู้เล่น ทุก level ได้ Gems
local ServerScriptService = game:GetService("ServerScriptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local IdempotentGuard = require(ServerScriptService.Utils.IdempotentGuard)
local ServiceLocator = require(ServerScriptService.Utils.ServiceLocator)
local Events = require(ReplicatedStorage.Shared.Events)
local EventBus = require(ReplicatedStorage.SystemsShared.EventBus)
local PlayerLevel = require(ReplicatedStorage.Shared.PlayerLevel)
local guard = IdempotentGuard.new("ExperienceService")

local ExperienceService = {}
ExperienceService.__index = ExperienceService
function ExperienceService.new()
	local self = setmetatable({}, ExperienceService)
	self._PlayerDataService = nil
	return self
end

function ExperienceService:Add(player: Player, amount: number)
	local level: number = self._PlayerDataService:Get(player, "Level") or 0
	if level == 0 or amount <= 0 then
		return -- เซฟยังไม่มา
	end
	local experience: number = self._PlayerDataService:Get(player, "Experience") + amount
	local gems = 0
	while level < PlayerLevel.MAX and experience >= PlayerLevel.XpNeeded(level) do
		experience -= PlayerLevel.XpNeeded(level)
		level += 1
		gems += PlayerLevel.GEMS_PER_LEVEL
	end

	self._PlayerDataService:Set(player, "Experience", experience)
	if gems > 0 then
		self._PlayerDataService:Set(player, "Level", level)
		self._PlayerDataService:Increment(player, "Gems", gems)
		EventBus:Emit(Events.S2C_NOTICE, { Player = player, Text = `You reached level {level}! +{gems} Gems` })
	end
end

function ExperienceService:Init()
	if not guard:MarkInitialized() then
		return
	end
	self._PlayerDataService = ServiceLocator:Get("PlayerDataService")
end

function ExperienceService:Start() end

return ExperienceService
