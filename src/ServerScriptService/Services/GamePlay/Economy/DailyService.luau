--!strict
-- ของขวัญรายวัน (กติกาอยู่ใน Shared/DailyConfig ซึ่งหน้าจอใช้ชุดเดียวกัน)
local ServerScriptService = game:GetService("ServerScriptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local DailyConfig = require(ReplicatedStorage.Shared.DailyConfig)
local Events = require(ReplicatedStorage.Shared.Events)
local EventBus = require(ReplicatedStorage.SystemsShared.EventBus)
local IdempotentGuard = require(ServerScriptService.Utils.IdempotentGuard)
local ServiceLocator = require(ServerScriptService.Utils.ServiceLocator)
local guard = IdempotentGuard.new("DailyService")

local DailyService = {}
DailyService.__index = DailyService
function DailyService.new()
	local self = setmetatable({}, DailyService)
	self._PlayerDataService = nil
	return self
end

function DailyService:Collect(player: Player)
	local now = os.time()
	local daily: DailyConfig.Daily? = self._PlayerDataService:Get(player, "Daily")
	if not daily then
		return -- เซฟยังไม่มา
	elseif not DailyConfig.IsReady(daily, now) then
		EventBus:Emit(Events.S2C_NOTICE, { Player = player, Text = "You already have today's reward" })
		return
	end
	local reward = DailyConfig.WEEK[DailyConfig.Next(daily)]
	local after: DailyConfig.Daily = { Claimed = daily.Claimed + 1, Day = DailyConfig.Today(now) }
	if self._PlayerDataService:Set(player, "Daily", after) then
		self._PlayerDataService:Increment(player, reward.Resource, reward.Amount)
	end
end

function DailyService:Init()
	if not guard:MarkInitialized() then
		return
	end
	self._PlayerDataService = ServiceLocator:Get("PlayerDataService")
end

function DailyService:Start()
	if not guard:MarkStarted() then
		return
	end
	EventBus:On(Events.C2S_COLLECT_DAILY, function(data)
		self:Collect(data.Player)
	end)
end

return DailyService
