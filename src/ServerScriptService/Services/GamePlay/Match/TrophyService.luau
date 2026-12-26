--!strict
--[[
    ตารางถ้วยรวมของทุกเซิร์ฟเวอร์ (OrderedDataStore: key = UserId, value = ถ้วย)
    ใช้หาคู่ต่อสู้ที่ถ้วยใกล้กันและจัดอันดับเท่านั้น ถ้วยตัวจริงอยู่ในเซฟ
]]
local Players = game:GetService("Players")
local DataStoreService = game:GetService("DataStoreService")
local UserService = game:GetService("UserService")
local ServerScriptService = game:GetService("ServerScriptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Events = require(ReplicatedStorage.Shared.Events)
local EventBus = require(ReplicatedStorage.SystemsShared.EventBus)
local RaidConfig = require(ReplicatedStorage.Shared.RaidConfig)
local IdempotentGuard = require(ServerScriptService.Utils.IdempotentGuard)
local ServiceLocator = require(ServerScriptService.Utils.ServiceLocator)
local guard = IdempotentGuard.new("TrophyService")

local CONFIG = {
	STORE = "COB_Trophies_v1",
	NEAR_COUNT = 50, -- คนที่ถ้วยใกล้สุด ข้างบนและข้างล่างข้างละกี่คน
	NEAR_STEP = 50, -- ผู้เล่นที่ถ้วยอยู่ในช่วงเดียวกันใช้รายชื่อชุดเดียวกัน
	TOP_COUNT = 50,
	CACHE_SECONDS = 60, -- โควตา DataStore ใช้ร่วมกับการเซฟ
	RETRY_SECONDS = 10,
}

export type Entry = { UserId: number, Trophies: number }
type Cached = { List: { Entry }, ExpiresAt: number }

local TrophyService = {}
TrophyService.__index = TrophyService
function TrophyService.new()
	local self = setmetatable({}, TrophyService)
	self._PlayerDataService = nil
	self._cache = {} :: { [string]: Cached }
	self._names = {} :: { [number]: string }
	return self
end

-- ให้คนอื่นหาเราเจอ แม้ตอนออฟไลน์
function TrophyService:Submit(userId: number, trophies: number)
	if userId <= 0 then
		return -- ผู้เล่นจำลองใน Studio
	end
	task.spawn(function()
		local ok, err = pcall(function()
			DataStoreService:GetOrderedDataStore(CONFIG.STORE):SetAsync(tostring(userId), trophies)
		end)
		if not ok then
			warn(`[TrophyService] could not save the trophies of {userId}: {err}`)
		end
	end)
end

-- yield; DataStore ล่ม = รายชื่อชุดเก่า
function TrophyService:_read(ascending: boolean, count: number, minimum: number?, maximum: number?): { Entry }
	local key = `{ascending} {minimum} {maximum}`
	local old: Cached? = self._cache[key]
	if old then
		if os.clock() < old.ExpiresAt then
			return old.List
		end
		old.ExpiresAt = os.clock() + CONFIG.RETRY_SECONDS -- ระหว่างโหลด คนอื่นใช้ชุดเดิมไปก่อน
	end

	local ok, page = pcall(function()
		return DataStoreService:GetOrderedDataStore(CONFIG.STORE)
			:GetSortedAsync(ascending, count, minimum, maximum)
			:GetCurrentPage()
	end)
	if not ok then
		warn(`[TrophyService] could not read the trophies: {page}`)
		return if old then old.List else {}
	end

	local list: { Entry } = {}
	for _, entry in page do
		table.insert(list, { UserId = tonumber(entry.key) :: number, Trophies = entry.value })
	end
	self._cache[key] = { List = list, ExpiresAt = os.clock() + CONFIG.CACHE_SECONDS }
	return list
end

-- yield; คนที่ถ้วยใกล้ trophies เรียงจากใกล้สุด
-- ponytail: ถ้ามีคนถ้วยเท่ากันเป๊ะเกิน 50 คน จะเห็นแค่ 50 คนแรก; ผู้เล่นเยอะเมื่อไหร่ค่อยสุ่มหน้า (AdvanceToNextPageAsync)
function TrophyService:Near(trophies: number): { Entry }
	local middle = trophies // CONFIG.NEAR_STEP * CONFIG.NEAR_STEP
	local list: { Entry } = table.clone(self:_read(true, CONFIG.NEAR_COUNT, middle, nil :: number?))
	if middle > 0 then
		local below: { Entry } = self:_read(false, CONFIG.NEAR_COUNT, 0, middle - 1)
		table.move(below, 1, #below, #list + 1, list)
	end
	table.sort(list, function(a, b)
		local toA, toB = math.abs(a.Trophies - trophies), math.abs(b.Trophies - trophies)
		return if toA == toB then a.UserId < b.UserId else toA < toB
	end)
	return list
end

function TrophyService:_loadNames(list: { Entry })
	local missing = {}
	for _, entry in list do
		if not self._names[entry.UserId] then
			table.insert(missing, entry.UserId)
		end
	end
	if #missing == 0 then
		return
	end
	local ok, infos = pcall(function()
		return UserService:GetUserInfosByUserIdsAsync(missing)
	end)
	if not ok then
		warn(`[TrophyService] could not load player names: {infos}`)
		return
	end
	for _, info in infos do
		self._names[info.Id] = info.Username
	end
end

-- yield; อันดับสูงสุดของทั้งเกม
function TrophyService:Top(): { { UserId: number, Name: string, Trophies: number } }
	local list: { Entry } = self:_read(false, CONFIG.TOP_COUNT, nil, nil)
	self:_loadNames(list)
	local top = {}
	for _, entry in list do
		table.insert(top, {
			UserId = entry.UserId,
			Name = self._names[entry.UserId] or `Player {entry.UserId}`,
			Trophies = entry.Trophies,
		})
	end
	return top
end

function TrophyService:Init()
	if not guard:MarkInitialized() then
		return
	end
	self._PlayerDataService = ServiceLocator:Get("PlayerDataService")
end

function TrophyService:Start()
	if not guard:MarkStarted() then
		return
	end

	local function join(player: Player)
		self._PlayerDataService
			:WaitForData(player)
			:andThen(function()
				-- มือใหม่ตีไม่ได้ แต่ถ้วย 0 ของเขาจะเบียดคนที่ตีได้ออกจาก NEAR_COUNT คนแรก
				if not RaidConfig.IsBeginner(self._PlayerDataService:Get(player, "Raids")) then
					self:Submit(player.UserId, self._PlayerDataService:Get(player, "Trophies") or 0)
				end
			end)
			:catch(function() end) -- โหลดเซฟไม่ได้ PlayerDataService แจ้งแล้ว
	end
	Players.PlayerAdded:Connect(join)
	for _, player in Players:GetPlayers() do
		join(player)
	end

	EventBus:On(Events.C2S_REQUEST_LEADERBOARD, function(data)
		task.spawn(function()
			EventBus:Emit(Events.S2C_LEADERBOARD, { Player = data.Player, Entries = self:Top() })
		end)
	end)
end

return TrophyService
