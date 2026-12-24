--!strict
--[[
    คลัน: สมาชิกอยู่คนละเซิร์ฟเวอร์ได้ ตัวจริงจึงอยู่ใน DataStore หนึ่ง key ต่อคลัน
    ทุกการเปลี่ยนแปลงผ่าน _update (UpdateAsync) หลายเซิร์ฟเวอร์แก้พร้อมกันจึงไม่ทับกัน
    เซฟของผู้เล่นเก็บแค่ ClanId ("" = ไม่มี) ส่วนใครอยู่ในคลันจริงๆ ดูที่ Members เท่านั้น

    ปุ่มใหม่ในหน้าคลัน = เพิ่มชื่อใน enum ของ C2S_CLAN_ACTION และฟังก์ชันชื่อเดียวกันใน Actions
]]
local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local TextService = game:GetService("TextService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local ClanConfig = require(ReplicatedStorage.Shared.ClanConfig)
local Events = require(ReplicatedStorage.Shared.Events)
local EventBus = require(ReplicatedStorage.SystemsShared.EventBus)
local IdempotentGuard = require(ServerScriptService.Utils.IdempotentGuard)
local ServiceLocator = require(ServerScriptService.Utils.ServiceLocator)
local guard = IdempotentGuard.new("ClanService")

local CONFIG = {
	STORE = "COB_Clans_v1",
	TOP_STORE = "COB_TopClans_v1",
	TOP_COUNT = 20,
	TOP_CACHE_SECONDS = 60,
	-- ponytail: อ่านซ้ำเป็นรอบ คนละเซิร์ฟเวอร์จึงเห็นแชทช้าได้เท่านี้; อยากให้ทันทีค่อยใช้ MessagingService
	REFRESH_SECONDS = 20,
	COOLDOWN = 2, -- วินาทีต่อคำสั่งของผู้เล่นหนึ่งคน; โควตา DataStore ใช้ร่วมกับการเซฟ
	BUSY_TEXT = "The clan service is busy, try again",
}

type Clan = ClanConfig.Clan
export type ListEntry = { Name: string, Members: number, Trophies: number }

local ClanService = {}
ClanService.__index = ClanService
function ClanService.new()
	local self = setmetatable({}, ClanService)
	self._PlayerDataService = nil
	self._clans = {} :: { [string]: Clan } -- คลันของคนที่ออนไลน์อยู่ที่นี่
	self._submitted = {} :: { [string]: number }
	self._top = { List = {} :: { ListEntry }, ExpiresAt = 0 }
	self._busy = {} :: { [Player]: boolean }
	return self
end

local function keyOf(player: Player): string
	return tostring(player.UserId)
end

local function log(clan: Clan, text: string)
	table.insert(clan.Log, 1, { Time = os.time(), Text = text })
	clan.Log[ClanConfig.LOG_SIZE + 1] = nil
end

function ClanService:_clanId(player: Player): string
	return self._PlayerDataService:Get(player, "ClanId") or ""
end

function ClanService:_online(clanId: string): { Player }
	local online = {}
	for _, player in Players:GetPlayers() do
		if self:_clanId(player) == clanId then
			table.insert(online, player)
		end
	end
	return online
end

-- คลันของผู้เล่นตามที่รู้ล่าสุด
function ClanService:GetClan(player: Player): Clan?
	return self._clans[self:_clanId(player)]
end

function ClanService:_member(player: Player, role: ClanConfig.Role): ClanConfig.Member
	return {
		Name = player.Name,
		Role = role,
		Trophies = self._PlayerDataService:Get(player, "Trophies") or 0,
		JoinedAt = os.time(),
	}
end

-- yield; change แก้คลันที่ได้รับตรงๆ คืนข้อความ = ไม่แก้แล้วเพราะอะไร
-- change อาจถูกเรียกซ้ำ: ห้ามจ่ายเงินหรือส่งข้อความในนั้น
function ClanService:_update(clanId: string, change: (clan: Clan) -> string?): string?
	local problem: string? = nil
	local ok, result = pcall(function()
		return DataStoreService:GetDataStore(CONFIG.STORE):UpdateAsync(clanId, function(old: any)
			local clan: Clan = old or { Id = clanId, Version = 0, Members = {}, Log = {} }
			problem = change(clan)
			clan.Version += 1
			return if problem then nil else clan
		end)
	end)
	if not ok then
		warn(`[ClanService] could not change {clanId}: {result}`)
		return CONFIG.BUSY_TEXT
	end
	if not problem then
		self:_show(clanId, result :: any)
	end
	return problem
end

-- yield; ข้อมูลที่เซิร์ฟเวอร์อื่นอาจเปลี่ยนไปแล้ว
function ClanService:_refresh(clanId: string)
	local online: { Player } = self:_online(clanId)
	if #online == 0 then
		self._clans[clanId] = nil
		return
	end
	local ok, clan = pcall(function()
		return DataStoreService:GetDataStore(CONFIG.STORE):GetAsync(clanId)
	end)
	if not ok then
		warn(`[ClanService] could not read {clanId}: {clan}`)
		return
	end

	-- ถ้วยในคลันเป็นสำเนา ให้ตรงกับเซฟของคนที่อยู่ที่นี่
	local function copyTrophies(target: Clan): boolean
		local isChanged = false
		for _, player in online do
			local member = target.Members[keyOf(player)]
			local trophies = self._PlayerDataService:Get(player, "Trophies")
			if member and trophies and member.Trophies ~= trophies then
				member.Trophies = trophies
				isChanged = true
			end
		end
		return isChanged
	end
	if clan and copyTrophies(clan) then
		self:_update(clanId, function(latest)
			copyTrophies(latest)
			return nil
		end)
	else
		self:_show(clanId, clan or { Id = clanId, Version = -1, Members = {}, Log = {} })
	end
end

-- ส่งคลันให้สมาชิกที่อยู่ที่นี่ ถ้ามีอะไรเปลี่ยน; คนที่โดนไล่ออกจากเซิร์ฟเวอร์อื่นจะรู้ตรงนี้
function ClanService:_show(clanId: string, clan: Clan)
	local known: Clan? = self._clans[clanId]
	if known and known.Version == clan.Version then
		return
	end
	self._clans[clanId] = clan
	for _, player in self:_online(clanId) do
		self:_send(player)
	end

	-- 1234 ถ้วย 30 คน = 123430: เลขเดียวพอทั้งเรียงอันดับและบอกจำนวนสมาชิก
	local count = #ClanConfig.Ranking(clan)
	local score = ClanConfig.Trophies(clan) * 100 + count
	if self._submitted[clanId] ~= score and clan.Version > 0 then
		self._submitted[clanId] = score
		task.spawn(function()
			local ok, err = pcall(function()
				local store = DataStoreService:GetOrderedDataStore(CONFIG.TOP_STORE)
				if count == 0 then
					store:RemoveAsync(clanId)
				else
					store:SetAsync(clanId, score)
				end
			end)
			if not ok then
				self._submitted[clanId] = nil
				warn(`[ClanService] could not rank {clanId}: {err}`)
			end
		end)
	end
end

function ClanService:_send(player: Player)
	local clanId = self:_clanId(player)
	local clan: Clan? = self._clans[clanId]
	if clan and not clan.Members[keyOf(player)] then
		self._PlayerDataService:Set(player, "ClanId", "")
		self:_tell(player, `You are no longer in {clanId}`)
		clan = nil
	end
	EventBus:Emit(Events.S2C_CLAN, { Player = player, Clan = clan })
end

function ClanService:_tell(player: Player, text: string)
	EventBus:Emit(Events.S2C_NOTICE, { Player = player, Text = text })
end

-- ── คำสั่งจากหน้าจอ: คืนข้อความ = ไม่ทำเพราะอะไร ─────────────────
local Actions = {} :: { [string]: (self: any, player: Player, data: any) -> string? }

-- เข้าคลันแล้วจริงเมื่อเซฟจำได้ด้วย; ออกจากเกมไปก่อน = ถอนชื่อออก
local function enter(self: any, player: Player, clanId: string)
	if self._PlayerDataService:Set(player, "ClanId", clanId) then
		self:_send(player)
	else
		self:_remove(clanId, keyOf(player), nil)
	end
end

function ClanService:_isAllowedName(player: Player, name: string): boolean
	local ok, filtered = pcall(function()
		return TextService:FilterStringAsync(name, player.UserId):GetNonChatStringForBroadcastAsync()
	end)
	return ok and filtered == name
end

function Actions.Create(self, player, data)
	if self:_clanId(player) ~= "" then
		return "Leave your clan first"
	end
	local name = ClanConfig.NormalName(data.Text or "")
	if not name then
		return `A clan name has {ClanConfig.NAME_MIN} to {ClanConfig.NAME_MAX} letters`
	elseif not self:_isAllowedName(player, name) then
		return "That name is not allowed"
	end
	local cost = ClanConfig.CREATE_COST
	if not self._PlayerDataService:Spend(player, cost.Resource, cost.Amount) then
		return nil -- Spend บอกผู้เล่นแล้ว
	end
	local problem = self:_update(name, function(clan): string?
		if next(clan.Members) then
			return "That name is taken"
		end
		clan.Members = { [keyOf(player)] = self:_member(player, "Leader") }
		clan.Log = {}
		log(clan, `{player.Name} started the clan`)
		return nil
	end)
	if problem then
		self._PlayerDataService:Increment(player, cost.Resource, cost.Amount)
		return problem
	end
	enter(self, player, name)
	return nil
end

function Actions.Join(self, player, data)
	if self:_clanId(player) ~= "" then
		return "Leave your clan first"
	end
	local name = ClanConfig.NormalName(data.Text or "")
	if not name then
		return "There is no clan with that name"
	end
	local problem = self:_update(name, function(clan): string?
		if not next(clan.Members) then
			return "There is no clan with that name"
		elseif #ClanConfig.Ranking(clan) >= ClanConfig.MAX_MEMBERS then
			return "That clan is full"
		end
		clan.Members[keyOf(player)] = self:_member(player, "Member")
		log(clan, `{player.Name} joined`)
		return nil
	end)
	if not problem then
		enter(self, player, name)
	end
	return problem
end

-- หัวหน้าออก = คนตำแหน่งสูงสุดที่อยู่มานานสุดขึ้นแทน
function ClanService:_remove(clanId: string, userId: string, text: string?): string?
	return self:_update(clanId, function(clan): string?
		local member = clan.Members[userId]
		if not member then
			return "That player is not in the clan"
		end
		clan.Members[userId] = nil
		if text then
			log(clan, text)
		end
		if member.Role == "Leader" then
			local heir: ClanConfig.Member? = nil
			for _, other in clan.Members do
				if
					not heir
					or ClanConfig.IsAbove(other.Role, heir.Role)
					or (other.Role == heir.Role and other.JoinedAt < heir.JoinedAt)
				then
					heir = other
				end
			end
			if heir then
				heir.Role = "Leader"
				log(clan, `{heir.Name} is the new leader`)
			end
		end
		return nil
	end)
end

function Actions.Leave(self, player)
	local clanId = self:_clanId(player)
	if clanId == "" then
		return nil
	end
	local problem = self:_remove(clanId, keyOf(player), `{player.Name} left`)
	if problem == CONFIG.BUSY_TEXT then
		return problem
	end
	self._PlayerDataService:Set(player, "ClanId", "")
	self:_send(player)
	return nil
end

-- เปลี่ยนสมาชิกอีกคน; ตำแหน่งดูจาก DataStore ไม่ใช่จากที่จำไว้
local function manage(
	self: any,
	player: Player,
	data: any,
	change: (Clan, ClanConfig.Member, ClanConfig.Member) -> string?
): string?
	local clanId = self:_clanId(player)
	if clanId == "" or not data.UserId then
		return nil
	end
	return self:_update(clanId, function(clan): string?
		local me, other = clan.Members[keyOf(player)], clan.Members[tostring(data.UserId)]
		if not me or not other then
			return "That player is not in the clan"
		elseif not ClanConfig.IsAbove(me.Role, other.Role) then
			return "You can't do that"
		end
		return change(clan, me, other)
	end)
end

function Actions.Kick(self, player, data)
	return manage(self, player, data, function(clan, _, other)
		clan.Members[tostring(data.UserId)] = nil
		log(clan, `{player.Name} removed {other.Name}`)
		return nil
	end)
end

local function leaderOnly(change: (Clan, ClanConfig.Member, ClanConfig.Member) -> ())
	return function(self, player, data)
		return manage(self, player, data, function(clan, me, other)
			if me.Role ~= "Leader" then
				return "Only the leader can do that"
			end
			change(clan, me, other)
			return nil
		end)
	end
end

Actions.Promote = leaderOnly(function(clan, _, other)
	other.Role = "Elder"
	log(clan, `{other.Name} is now an elder`)
end)

Actions.Demote = leaderOnly(function(clan, _, other)
	other.Role = "Member"
	log(clan, `{other.Name} is no longer an elder`)
end)

Actions.MakeLeader = leaderOnly(function(clan, me, other)
	me.Role, other.Role = "Elder", "Leader"
	log(clan, `{other.Name} is the new leader`)
end)

function Actions.Say(self, player, data)
	local clanId, phrase = self:_clanId(player), ClanConfig.PHRASES[data.Number]
	if clanId == "" or not phrase then
		return nil
	end
	return self:_update(clanId, function(clan): string?
		if not clan.Members[keyOf(player)] then
			return "You are not in this clan"
		end
		log(clan, `{player.Name}: {phrase}`)
		return nil
	end)
end

function Actions.Search(self, player, data)
	local name = ClanConfig.NormalName(data.Text or "")
	if not name then
		return `A clan name has {ClanConfig.NAME_MIN} to {ClanConfig.NAME_MAX} letters`
	end
	local ok, clan = pcall(function()
		return DataStoreService:GetDataStore(CONFIG.STORE):GetAsync(name)
	end)
	if not ok then
		return CONFIG.BUSY_TEXT
	elseif not clan or not next(clan.Members) then
		return `There is no clan called {name}`
	end
	local entry: ListEntry = { Name = name, Members = #ClanConfig.Ranking(clan), Trophies = ClanConfig.Trophies(clan) }
	EventBus:Emit(Events.S2C_CLAN_LIST, { Player = player, Entries = { entry } })
	return nil
end

-- yield; คลันที่ถ้วยรวมสูงสุด
function ClanService:_topClans(): { ListEntry }
	if os.clock() < self._top.ExpiresAt then
		return self._top.List
	end
	if #self._top.List > 0 then
		self._top.ExpiresAt = os.clock() + CONFIG.TOP_CACHE_SECONDS -- ระหว่างโหลด คนอื่นใช้ชุดเดิมไปก่อน
	end
	local ok, page = pcall(function()
		return DataStoreService:GetOrderedDataStore(CONFIG.TOP_STORE)
			:GetSortedAsync(false, CONFIG.TOP_COUNT)
			:GetCurrentPage()
	end)
	if not ok then
		warn(`[ClanService] could not read the top clans: {page}`)
		return self._top.List
	end
	local list = {}
	for _, entry in page do
		table.insert(list, { Name = entry.key, Members = entry.value % 100, Trophies = entry.value // 100 })
	end
	self._top = { List = list, ExpiresAt = os.clock() + CONFIG.TOP_CACHE_SECONDS }
	return list
end

function ClanService:Act(player: Player, data: any)
	if not self._PlayerDataService:IsDataLoaded(player) then
		return
	elseif self._busy[player] then
		self:_tell(player, "One moment...") -- คำสั่งก่อนหน้ายังไม่เสร็จ
		return
	end
	self._busy[player] = true
	task.spawn(function()
		local startedAt = os.clock()
		local problem = Actions[data.Action](self, player, data)
		if problem then
			self:_tell(player, problem)
		end
		task.wait(math.max(0, startedAt + CONFIG.COOLDOWN - os.clock()))
		self._busy[player] = nil
	end)
end

function ClanService:Init()
	if not guard:MarkInitialized() then
		return
	end
	self._PlayerDataService = ServiceLocator:Get("PlayerDataService")
end

function ClanService:Start()
	if not guard:MarkStarted() then
		return
	end

	EventBus:On(Events.C2S_CLAN_ACTION, function(data)
		self:Act(data.Player, data)
	end)
	EventBus:On(Events.C2S_REQUEST_TOP_CLANS, function(data)
		task.spawn(function()
			EventBus:Emit(Events.S2C_CLAN_LIST, { Player = data.Player, Entries = self:_topClans() })
		end)
	end)

	EventBus:On(Events.C2S_CLIENT_READY, function(data)
		local player = data.Player
		self._PlayerDataService
			:WaitForData(player)
			:andThen(function()
				local clanId = self:_clanId(player)
				if clanId ~= "" then
					self:_refresh(clanId)
					self:_send(player)
				end
			end)
			:catch(function(err)
				warn(`[ClanService] could not load the clan of {player.Name}: {err}`)
			end)
	end)

	Players.PlayerRemoving:Connect(function(player: Player)
		self._busy[player] = nil
	end)

	task.spawn(function()
		while true do
			task.wait(CONFIG.REFRESH_SECONDS)
			for clanId in table.clone(self._clans) do
				self:_refresh(clanId)
			end
		end
	end)
end

return ClanService
