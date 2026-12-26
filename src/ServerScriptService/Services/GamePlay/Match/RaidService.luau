-- !strict
-- [[
--  finding target player to raid and send the snapshot of the target player to the attacker
-- ]]

local Players = game:GetService("Players")
local ServerScriptService = game:GetService("ServerScriptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Promise = require(ReplicatedStorage.Packages.Promise)
local Events = require(ReplicatedStorage.Shared.Events)
local EventBus = require(ReplicatedStorage.SystemsShared.EventBus)
local Army = require(ReplicatedStorage.Shared.Army)
local BaseStats = require(ReplicatedStorage.Shared.BaseStats)
local ItemConfig = require(ReplicatedStorage.Shared.ItemConfig)
local Kit = require(ReplicatedStorage.Shared.Kit)
local RaidConfig = require(ReplicatedStorage.Shared.RaidConfig)
local IdempotentGuard = require(ServerScriptService.Utils.IdempotentGuard)
local guard = IdempotentGuard.new("RaidService")
local ServiceLocator = require(ServerScriptService.Utils.ServiceLocator)
local newComputerBase = require(script.Parent.ComputerBase)

local CONFIG = {
	NEAREST = 50, -- สุ่มจากคนที่ถ้วยใกล้เราสุดกี่คน
	ENOUGH_PLAYERS = 5, -- หาได้น้อยกว่านี้ เอาคนในเซิร์ฟเวอร์เดียวกันมาด้วยไม่ว่าถ้วยเท่าไหร่
	MAX_TRIES = 5, -- เจอเซฟหาย ฐานว่าง หรือมีโล่ ลองคนถัดไปได้กี่ครั้ง
	SEARCH_COOLDOWN = 2, -- วินาที; ทุกครั้งที่หาอ่าน DataStore ซึ่งใช้โควตาร่วมกับการเซฟ
	SEARCH_TIMEOUT = 8, -- วินาที; เกินนี้ให้ตีฐานของคอมพิวเตอร์แทน ไม่ปล่อยให้ผู้เล่นค้างหน้าว่าง
}

type LogEntry = { Id: string, UserId: number, Name: string, IsAvenged: boolean? }

-- ไปตีคนนี้โดยเฉพาะ: แก้แค้น หรือสงครามคลัน
export type Wanted = { UserId: number, Name: string, RevengeId: string?, War: RaidConfig.WarRef? }

local RaidService = {}
RaidService.__index = RaidService
function RaidService.new()
	local self = setmetatable({}, RaidService)

	self._PlayerDataService = nil
	self._TroopService = nil
	self._TrophyService = nil
	self._lastOpponent = {} :: { [Player]: number } -- UserId
	self._shieldUntil = {} :: { [number]: number } -- UserId ที่รู้ว่ามีโล่ จะได้ไม่อ่านเซฟซ้ำ
	-- ตั้งแต่เริ่มหาจนฐานไปถึงจอผู้เล่น: คำขอที่กดซ้ำระหว่างนั้นต้องไม่ได้อีกฐานมาทับการรบที่เริ่มไปแล้ว
	self._searching = {} :: { [Player]: string } -- "Busy" = กำลังหา, "Sent" = ส่งไปแล้ว รอหน้าจอตอบ
	self._nextSearchAt = {} :: { [Player]: number }
	return self
end

-- คนที่ถ้วยใกล้เรา สุ่มลำดับ คนที่เพิ่งเจอไปอยู่ท้ายสุด
function RaidService:_candidates(player: Player): { number }
	local ids: { number } = {}
	for _, entry in self._TrophyService:Near(self._PlayerDataService:Get(player, "Trophies") or 0) do
		if entry.UserId ~= player.UserId and #ids < CONFIG.NEAREST then
			table.insert(ids, entry.UserId)
		end
	end
	-- ผู้เล่นยังน้อย DataStore ล่ม หรือเทสใน Studio
	if #ids < CONFIG.ENOUGH_PLAYERS then
		for _, other in Players:GetPlayers() do
			local isBeginner = RaidConfig.IsBeginner(self._PlayerDataService:Get(other, "Raids"))
			if other ~= player and not isBeginner and not table.find(ids, other.UserId) then
				table.insert(ids, other.UserId)
			end
		end
	end
	for i = #ids, 2, -1 do
		local j = math.random(i)
		ids[i], ids[j] = ids[j], ids[i]
	end
	local last = table.find(ids, self._lastOpponent[player] or 0)
	if last then
		table.insert(ids, table.remove(ids, last) :: number)
	end
	return ids
end

-- yield; nil = ไม่มีใครให้ตี หรือยังเป็นมือใหม่
function RaidService:_findOpponent(player: Player): (number?, any)
	if RaidConfig.IsBeginner(self._PlayerDataService:Get(player, "Raids")) then
		return nil, nil
	end
	local triesLeft = CONFIG.MAX_TRIES
	for _, userId: number in self:_candidates(player) do
		if (self._shieldUntil[userId] or 0) > os.time() then
			continue
		end
		if triesLeft == 0 then
			break
		end
		triesLeft -= 1
		local ok, data = pcall(function()
			return self._PlayerDataService:ViewData(userId)
		end)
		if not ok then
			warn(`[RaidService] could not read the base of {userId}: {data}`)
		elseif data and next(data.PlayerBuildings or {}) and not RaidConfig.IsBeginner(data.Raids) then
			local shieldUntil = data.ShieldUntil or 0
			self._shieldUntil[userId] = shieldUntil
			if shieldUntil <= os.time() then
				self._lastOpponent[player] = userId
				return userId, data
			end
		end
	end
	return nil, nil
end

-- yield; ตีไม่ได้ตอนนี้ = บอกผู้เล่นแล้วคืน nil; โล่ไม่กันสงคราม
function RaidService:_findWanted(player: Player, wanted: Wanted): (number?, any)
	local data = self._PlayerDataService:ViewData(wanted.UserId)
	local problem = nil
	if not data or not data.PlayerBuildings then
		problem = `{wanted.Name} has no base anymore`
	elseif not wanted.War and (data.ShieldUntil or 0) > os.time() then
		problem = `{wanted.Name} has a shield right now, try again later`
	end
	if problem then
		EventBus:Emit(Events.S2C_NOTICE, { Player = player, Text = problem })
		return nil, nil
	end
	return wanted.UserId, data
end

-- รายการใน RaidLog ของผู้เล่น
function RaidService:_logEntry(player: Player, id: string): LogEntry?
	local log: { LogEntry } = self._PlayerDataService:Get(player, "RaidLog") or {}
	for _, entry in log do
		if entry.Id == id then
			return entry
		end
	end
	return nil
end

-- wanted = nil: หาใครก็ได้
function RaidService:FoundTarget(player: Player, wanted: Wanted?)
	if self._searching[player] then
		return -- คำตอบของคำขอก่อนหน้ากำลังหา หรือกำลังเดินทาง
	end
	self._searching[player] = "Busy"

	self._PlayerDataService
		:WaitForData(player)
		:andThen(function()
			return Promise.new(function(resolve)
				local cooldown = (self._nextSearchAt[player] or 0) - os.clock()
				if cooldown > 0 then
					task.wait(cooldown)
				end
				self._nextSearchAt[player] = os.clock() + CONFIG.SEARCH_COOLDOWN
				if wanted then
					resolve(self:_findWanted(player, wanted))
				else
					resolve(self:_findOpponent(player))
				end
			end)
				:timeout(CONFIG.SEARCH_TIMEOUT)
				:catch(function(err)
					warn(`[RaidService] opponent search failed for {player.Name}: {err}`)
					return nil
				end)
		end)
		:andThen(function(opponentId: number?, opponent: any)
			if wanted and not opponent then
				return false -- ผู้เล่นยังอยู่บ้าน ไม่ต้องหาฐานอื่นให้แทน
			end
			local myBuildings: any = self._PlayerDataService:Get(player, "PlayerBuildings")
			if not myBuildings or not player.Parent then
				return false -- ออกไประหว่างหา
			end
			local target = opponent or newComputerBase(BaseStats.LevelOf(myBuildings, "Nexus"))
			local now = os.time()
			local buildings = BaseStats.AsRaided(target.PlayerBuildings, now)
			local trophies = self._PlayerDataService:Get(player, "Trophies") or 0
			local war = if wanted then wanted.War else nil
			local raidTarget =
				RaidConfig.NewTarget(trophies, opponentId or RaidConfig.COMPUTER, target, buildings, now, war)
			raidTarget.RevengeId = if wanted then wanted.RevengeId else nil
			local mine = {
				Items = self._PlayerDataService:Get(player, "Items") or {},
				Skills = self._PlayerDataService:Get(player, "Skills") or {},
			}
			raidTarget.Item = if war then nil else ItemConfig.Find(mine.Items)
			self._searching[player] = "Sent" -- ก่อนหน้านี้คำว่า "ได้รับแล้ว" จากหน้าจอยังไม่มีความหมาย
			EventBus:Emit(Events.S2C_FOUND_RAID_TARGET, {
				Player = player,
				Buildings = buildings,
				Guards = Army.Guards(buildings, target, now),
				MapSkin = target.MapSkin or 1,
				Troops = self._TroopService:GetArmy(player),
				Kits = Kit.All(mine),
				Target = raidTarget,
			})
			return true
		end)
		:catch(function(err)
			warn(`[RaidService] raid request failed for {player.Name}: {err}`)
			return false
		end)
		:andThen(function(isSent: boolean)
			if not isSent then
				self._searching[player] = nil
			end
		end)
end

function RaidService:Init()
	if not guard:MarkInitialized() then
		return
	end

	self._PlayerDataService = ServiceLocator:Get("PlayerDataService")
	self._TroopService = ServiceLocator:Get("TroopService")
	self._TrophyService = ServiceLocator:Get("TrophyService")
end

function RaidService:Start()
	if not guard:MarkStarted() then
		return
	end

	Players.PlayerRemoving:Connect(function(player: Player)
		self._nextSearchAt[player] = nil
		self._lastOpponent[player] = nil
		self._searching[player] = nil
	end)

	EventBus:On(Events.C2S_RAID_TARGET_ARRIVED, function(data)
		if self._searching[data.Player] == "Sent" then
			self._searching[data.Player] = nil
		end
	end)

	EventBus:On(Events.C2S_REQUEST_FINDING_RAID, function(data)
		self:FoundTarget(data.Player, nil :: Wanted?)
	end)

	EventBus:On(Events.C2S_RAID_LOG_ACTION, function(data)
		local entry = self:_logEntry(data.Player, data.Id)
		if not entry then
			return
		end
		if data.Action == "Replay" then
			local replays = self._PlayerDataService:Get(data.Player, "_Replays") or {}
			EventBus:Emit(
				Events.S2C_REPLAY,
				{ Player = data.Player, Replay = replays[entry.Id], Attacker = entry.UserId }
			)
		elseif not entry.IsAvenged then
			self:FoundTarget(data.Player, { UserId = entry.UserId, Name = entry.Name, RevengeId = entry.Id })
		end
	end)
end

return RaidService
