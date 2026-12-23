-- !strict
-- [[
--  finding target player to raid and send the snapshot of the target player to the attacker
-- ]]

local Players = game:GetService("Players")
local DataStoreService = game:GetService("DataStoreService")
local ServerScriptService = game:GetService("ServerScriptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Promise = require(ReplicatedStorage.Packages.Promise)
local Events = require(ReplicatedStorage.Shared.Events)
local EventBus = require(ReplicatedStorage.SystemsShared.EventBus)
local BaseStats = require(ReplicatedStorage.Shared.BaseStats)
local BuildingConfig = require(ReplicatedStorage.Shared.BuildingConfig)
local IdempotentGuard = require(ServerScriptService.Utils.IdempotentGuard)
local guard = IdempotentGuard.new("RaidService")
local ServiceLocator = require(ServerScriptService.Utils.ServiceLocator)

local CONFIG = {
	POOL_STORE = "COB_RaidTargets_v1", -- key = UserId, value = เวลาที่เข้าเกมล่าสุด
	POOL_SIZE = 100, -- สุ่มจากคนที่เข้าเกมล่าสุดกี่คน (DataStore ให้สูงสุด 100 ต่อครั้ง)
	POOL_REFRESH = 60, -- วินาที
	MAX_TRIES = 3, -- เจอเซฟหายหรือฐานว่าง ลองคนถัดไปได้กี่ครั้ง
	SEARCH_COOLDOWN = 2, -- วินาที; ทุกครั้งที่หาอ่าน DataStore ซึ่งใช้โควตาร่วมกับการเซฟ
	SEARCH_TIMEOUT = 8, -- วินาที; เกินนี้ให้ซ้อมกับฐานตัวเองแทน ไม่ปล่อยให้ผู้เล่นค้างหน้าว่าง
}

local RaidService = {}
RaidService.__index = RaidService
function RaidService.new()
	local self = setmetatable({}, RaidService)

	self._PlayerDataService = nil
	self._TroopService = nil
	self._pool = {} :: { number } -- UserId ของคนที่เข้าเกมล่าสุด
	self._poolExpiresAt = 0
	self._searching = {} :: { [Player]: true }
	self._nextSearchAt = {} :: { [Player]: number }
	return self
end

-- ให้คนอื่นหาเราเจอ แม้ตอนออฟไลน์
local function joinPool(player: Player)
	if player.UserId <= 0 then
		return -- ผู้เล่นจำลองใน Studio
	end
	local ok, err = pcall(function()
		DataStoreService:GetOrderedDataStore(CONFIG.POOL_STORE):SetAsync(tostring(player.UserId), os.time())
	end)
	if not ok then
		warn(`[RaidService] could not add {player.Name} to the raid pool: {err}`)
	end
end

function RaidService:_refreshPool()
	if os.clock() < self._poolExpiresAt then
		return
	end
	-- ตั้งเวลาก่อนโหลด: คนที่หาพร้อมกันใช้ชุดเดิมไปก่อน ไม่ยิง DataStore ซ้ำ
	self._poolExpiresAt = os.clock() + CONFIG.POOL_REFRESH

	local ok, page = pcall(function()
		return DataStoreService:GetOrderedDataStore(CONFIG.POOL_STORE)
			:GetSortedAsync(false, CONFIG.POOL_SIZE)
			:GetCurrentPage()
	end)
	if not ok then
		warn(`[RaidService] could not load the raid pool: {page}`)
		return
	end

	local pool: { number } = {}
	for _, entry in page do
		table.insert(pool, tonumber(entry.key) :: number)
	end
	self._pool = pool
end

-- nil = ไม่มีใครให้ตี
-- ponytail: สุ่มล้วน; จับคู่ตาม Level เมื่อ Level มีผลกับความแรงของฐาน
function RaidService:_findOpponent(player: Player): any?
	self:_refreshPool()

	local candidates = table.clone(self._pool)
	-- คนในเซิร์ฟเวอร์นี้ตีได้เสมอ แม้ DataStore ล่มหรือเทสใน Studio
	for _, other in Players:GetPlayers() do
		if not table.find(candidates, other.UserId) then
			table.insert(candidates, other.UserId)
		end
	end
	local me = table.find(candidates, player.UserId)
	if me then
		table.remove(candidates, me)
	end

	for _ = 1, math.min(CONFIG.MAX_TRIES, #candidates) do
		local userId = table.remove(candidates, math.random(#candidates)) :: number
		local ok, data = pcall(function()
			return self._PlayerDataService:ViewData(userId)
		end)
		if not ok then
			warn(`[RaidService] could not read the base of {userId}: {data}`)
		elseif data and data.PlayerBuildings and next(data.PlayerBuildings) then
			return data
		end
	end
	return nil
end

function RaidService:FoundTarget(player: Player)
	if self._searching[player] then
		return -- คำตอบของคำขอก่อนหน้ากำลังจะไป
	end
	self._searching[player] = true

	self._PlayerDataService
		:WaitForData(player)
		:andThen(function()
			return Promise.new(function(resolve)
				local cooldown = (self._nextSearchAt[player] or 0) - os.clock()
				if cooldown > 0 then
					task.wait(cooldown)
				end
				self._nextSearchAt[player] = os.clock() + CONFIG.SEARCH_COOLDOWN
				resolve(self:_findOpponent(player))
			end)
				:timeout(CONFIG.SEARCH_TIMEOUT)
				:catch(function(err)
					warn(`[RaidService] opponent search failed for {player.Name}: {err}`)
					return nil
				end)
		end)
		:andThen(function(opponent)
			local target = opponent or self._PlayerDataService:GetAll(player)
			if not target or not player.Parent then
				return -- ออกไประหว่างหา
			end
			local buildings: BaseStats.Buildings = {}
			for buildingId, record in target.PlayerBuildings :: BaseStats.Buildings do
				-- ต้นไม้กับหินไม่ขวางทางและตีไม่ได้; งานที่ครบเวลาแล้วถือว่าเสร็จ แม้เจ้าของไม่ได้เข้าเกมมานาน
				if BuildingConfig:GetCategoryByEnum(record[BaseStats.FIELD.BuildingEnum]) ~= "Obstacle" then
					buildings[buildingId] = BaseStats.Finish(record, os.time()) or record
				end
			end
			EventBus:Emit(Events.S2C_FOUND_RAID_TARGET, {
				Player = player,
				Buildings = buildings,
				MapSkin = target.MapSkin or 1,
				Troops = self._TroopService:GetArmy(player),
				IsPractice = opponent == nil,
			})
		end)
		:catch(function(err)
			warn(`[RaidService] raid request failed for {player.Name}: {err}`)
		end)
		:finally(function()
			self._searching[player] = nil
		end)
end

function RaidService:Init()
	if not guard:MarkInitialized() then
		return
	end

	self._PlayerDataService = ServiceLocator:Get("PlayerDataService")
	self._TroopService = ServiceLocator:Get("TroopService")
end

function RaidService:Start()
	if not guard:MarkStarted() then
		return
	end

	Players.PlayerAdded:Connect(joinPool)
	for _, player in Players:GetPlayers() do
		task.spawn(joinPool, player)
	end
	Players.PlayerRemoving:Connect(function(player: Player)
		self._nextSearchAt[player] = nil
	end)
	task.spawn(function()
		self:_refreshPool()
	end)

	EventBus:On(Events.C2S_REQUEST_FINDING_RAID, function(data)
		self:FoundTarget(data.Player)
	end)
end

return RaidService
