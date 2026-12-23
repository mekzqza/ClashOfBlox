--!strict
--[[
    เก็บทรัพยากรจากเหมือง และเพิ่มทรัพยากรโดยไม่ให้เกินความจุคลัง
    ไม่มีข้อมูลของตัวเอง: คิดจากตึกในเซฟทุกครั้ง
]]
local ServerScriptService = game:GetService("ServerScriptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Events = require(ReplicatedStorage.Shared.Events)
local EventBus = require(ReplicatedStorage.SystemsShared.EventBus)
local BaseStats = require(ReplicatedStorage.Shared.BaseStats)
local ServiceLocator = require(ServerScriptService.Utils.ServiceLocator)
local IdempotentGuard = require(ServerScriptService.Utils.IdempotentGuard)
local guard = IdempotentGuard.new("ResourceService", true)

local FIELD = BaseStats.FIELD
local RESOURCE_OF: { [string]: string } = {
	CrystalCollector = "Crystals",
	AetherCollector = "Aethers",
}

local ResourceService = {}
ResourceService.__index = ResourceService
function ResourceService.new()
	local self = setmetatable({}, ResourceService)
	self._PlayerDataService = nil
	return self
end

function ResourceService:_space(player: Player, resource: string): number
	local buildings: any = self._PlayerDataService:Get(player, "PlayerBuildings") or {}
	local storage = BaseStats.Storage(buildings)[resource]
	local balance: any = self._PlayerDataService:Get(player, resource) or 0
	return math.max(storage - balance, 0)
end

-- คืนจำนวนที่เข้าคลังจริง ส่วนที่เกินความจุหายไป
function ResourceService:Add(player: Player, resource: string, amount: number): number
	local added = math.min(amount, self:_space(player, resource))
	if added > 0 and not self._PlayerDataService:Increment(player, resource, added) then
		return 0 -- เซฟปิดไปแล้ว
	end
	return added
end

-- เก็บจากเหมืองชนิดนี้ทุกหลังพร้อมกัน ส่วนที่คลังรับไม่ไหวค้างอยู่ในเหมือง
function ResourceService:Collect(player: Player, collectorType: string)
	local resource = RESOURCE_OF[collectorType]
	local buildings: BaseStats.Buildings? = self._PlayerDataService:Get(player, "PlayerBuildings")
	if not resource or not buildings then
		return
	end

	local now = os.time()
	local space: number = self:_space(player, resource)
	local total, left = 0, 0
	for buildingId, record in buildings do
		local mine = BaseStats.Mine(record, now)
		if not mine or mine.CollectorType ~= collectorType then
			continue
		end
		local taken = math.min(mine.Amount, space - total)
		left += mine.Amount - taken
		if taken > 0 then
			total += taken
			local collected = table.clone(record)
			collected[FIELD.LastCollectedTime] = now - (mine.Amount - taken) // mine.ProductionRate
			self._PlayerDataService:Set(player, `PlayerBuildings.{buildingId}`, collected)
		end
	end

	if total > 0 then
		self._PlayerDataService:Increment(player, resource, total)
	end
	if left > 0 then
		EventBus:Emit(Events.S2C_NOTICE, { Player = player, Text = `Your {resource} storage is full` })
	end
end

function ResourceService:Init()
	if not guard:MarkInitialized() then
		return
	end
	self._PlayerDataService = ServiceLocator:Get("PlayerDataService")
end

function ResourceService:Start()
	if not guard:MarkStarted() then
		return
	end

	EventBus:On(Events.C2S_PLAYER_CLICK_COLLECTOR, function(data)
		self:Collect(data.Player, data.CollectorType)
	end)
end

return ResourceService
