--!strict
--[[
    คลัน: สมาชิกอยู่คนละเซิร์ฟเวอร์ได้ ตัวจริงจึงอยู่ใน DataStore หนึ่ง key ต่อคลัน
    ทุกการเปลี่ยนแปลงผ่าน Change (UpdateAsync) หลายเซิร์ฟเวอร์แก้พร้อมกันจึงไม่ทับกัน
    เซฟของผู้เล่นเก็บแค่ ClanId ("" = ไม่มี) ส่วนใครอยู่ในคลันจริงๆ ดูที่ Members เท่านั้น

    ปุ่มใหม่ในหน้าคลัน = เพิ่มชื่อใน enum ของ C2S_CLAN_ACTION และฟังก์ชันชื่อเดียวกันใน Actions
]]
local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local TextService = game:GetService("TextService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local Army = require(ReplicatedStorage.Shared.Army)
local BaseStats = require(ReplicatedStorage.Shared.BaseStats)
local ClanConfig = require(ReplicatedStorage.Shared.ClanConfig)
local Events = require(ReplicatedStorage.Shared.Events)
local UnitConfig = require(ReplicatedStorage.Shared.UnitConfig)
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
	self._TroopService = nil
	self._ExperienceService = nil
	self._clans = {} :: { [string]: Clan } -- คลันของคนที่ออนไลน์อยู่ที่นี่
	self._submitted = {} :: { [string]: number }
	self._top = { List = {} :: { ListEntry }, ExpiresAt = 0 }
	self._busy = {} :: { [Player]: boolean }
	return self
end

local function keyOf(player: Player): string
	return tostring(player.UserId)
end

-- คลันใหม่ หรือคลันที่บันทึกไว้ก่อนจะมี field ใหม่ๆ
local function open(clanId: string, saved: any): Clan
	local clan = saved or {}
	local defaults: { [string]: any } =
		{ Id = clanId, Version = 0, Members = {}, Log = {}, Requests = {}, Wins = 0, WarNews = "" }
	for key, default in defaults do
		if clan[key] == nil then
			clan[key] = default
		end
	end
	return clan
end

-- หัวหน้าออก = คนตำแหน่งสูงสุดที่อยู่มานานสุดขึ้นแทน
local function removeMember(clan: Clan, userId: string)
	local member: ClanConfig.Member? = clan.Members[userId]
	clan.Members[userId] = nil
	clan.Requests[userId] = nil
	if not member or member.Role ~= "Leader" then
		return
	end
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
		ClanConfig.AddLog(clan, `{heir.Name} is the new leader`)
	end
end

function ClanService:IdOf(player: Player): string
	return self._PlayerDataService:Get(player, "ClanId") or ""
end

function ClanService:Members(clanId: string): { Player }
	local online = {}
	for _, player in Players:GetPlayers() do
		if self:IdOf(player) == clanId then
			table.insert(online, player)
		end
	end
	return online
end

-- คลันของผู้เล่นตามที่รู้ล่าสุด
function ClanService:GetClan(player: Player): Clan?
	return self._clans[self:IdOf(player)]
end

-- ทุกคลันที่มีคนออนไลน์อยู่ที่นี่
function ClanService:Online(): { [string]: Clan }
	return self._clans
end

-- yield; คลันไหนก็ได้ (error ถ้า DataStore ล่ม); nil = ไม่มีหรือเลิกไปแล้ว
function ClanService:View(clanId: string): Clan?
	local saved = DataStoreService:GetDataStore(CONFIG.STORE):GetAsync(clanId)
	return if saved and next(saved.Members) then open(clanId, saved) else nil
end

function ClanService:_member(player: Player, role: ClanConfig.Role): ClanConfig.Member
	return {
		Name = player.Name,
		Role = role,
		Trophies = self._PlayerDataService:Get(player, "Trophies") or 0,
		JoinedAt = os.time(),
		Donated = 0,
	}
end

-- yield; change แก้คลันที่ได้รับตรงๆ คืนข้อความ = ไม่แก้แล้วเพราะอะไร
-- change อาจถูกเรียกซ้ำ: ห้ามจ่ายเงินหรือส่งข้อความในนั้น
function ClanService:Change(clanId: string, change: (clan: Clan) -> string?): string?
	local problem: string? = nil
	local ok, result = pcall(function()
		return DataStoreService:GetDataStore(CONFIG.STORE):UpdateAsync(clanId, function(old: any)
			local clan = open(clanId, old)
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
	local online: { Player } = self:Members(clanId)
	if #online == 0 then
		self._clans[clanId] = nil
		return
	end
	local ok, clan = pcall(function()
		return self:View(clanId)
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
		self:Change(clanId, function(latest)
			copyTrophies(latest)
			return nil
		end)
	else
		self:_show(clanId, open(clanId, clan))
	end
end

-- ส่งคลันให้สมาชิกที่อยู่ที่นี่ ถ้ามีอะไรเปลี่ยน; คนที่โดนไล่ออกจากเซิร์ฟเวอร์อื่นจะรู้ตรงนี้
function ClanService:_show(clanId: string, clan: Clan)
	local known: Clan? = self._clans[clanId]
	if known and known.Version == clan.Version then
		return
	end
	self._clans[clanId] = clan
	for _, player in self:Members(clanId) do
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
	local clanId = self:IdOf(player)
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
	if self:IdOf(player) ~= "" then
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
	local problem = self:Change(name, function(clan): string?
		if next(clan.Members) then
			return "That name is taken"
		end
		local version = clan.Version
		table.clear(clan :: any) -- คลันเก่าชื่อเดียวกันที่เลิกไปแล้ว
		open(name, clan)
		clan.Version = version
		clan.Members[keyOf(player)] = self:_member(player, "Leader")
		ClanConfig.AddLog(clan, `{player.Name} started the clan`)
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
	if self:IdOf(player) ~= "" then
		return "Leave your clan first"
	end
	local name = ClanConfig.NormalName(data.Text or "")
	if not name then
		return "There is no clan with that name"
	end
	local problem = self:Change(name, function(clan): string?
		if not next(clan.Members) then
			return "There is no clan with that name"
		elseif #ClanConfig.Ranking(clan) >= ClanConfig.MAX_MEMBERS and not clan.Members[keyOf(player)] then
			return "That clan is full"
		end
		-- เป็นสมาชิกอยู่แล้วแต่เซฟไม่รู้ (เซิร์ฟเวอร์ล่มก่อนเซฟ): กลับเข้ามาในตำแหน่งเดิม
		clan.Members[keyOf(player)] = clan.Members[keyOf(player)] or self:_member(player, "Member")
		ClanConfig.AddLog(clan, `{player.Name} joined`)
		return nil
	end)
	if not problem then
		enter(self, player, name)
	end
	return problem
end

function ClanService:_remove(clanId: string, userId: string, text: string?): string?
	return self:Change(clanId, function(clan): string?
		if not clan.Members[userId] then
			return "That player is not in the clan"
		end
		if text then
			ClanConfig.AddLog(clan, text)
		end
		removeMember(clan, userId)
		return nil
	end)
end

-- yield, error ถ้า DataStore ล่ม; ลบทุกอย่างที่คลันจำเกี่ยวกับคนนี้ ดูคำสั่ง erasedata
function ClanService:Forget(clanId: string, userId: string, name: string)
	local problem = self:Change(clanId, function(clan): string?
		removeMember(clan, userId)
		for index = #clan.Log, 1, -1 do
			if name ~= "" and clan.Log[index].Text:find(name, 1, true) then
				table.remove(clan.Log, index)
			end
		end
		return nil
	end)
	assert(not problem, problem)
end

-- yield; คืนข้อความ = ยังไม่ได้ออก เพราะอะไร
function ClanService:Leave(player: Player): string?
	local clanId = self:IdOf(player)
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
function Actions.Leave(self, player)
	return self:Leave(player)
end

-- เปลี่ยนสมาชิกอีกคน; ตำแหน่งดูจาก DataStore ไม่ใช่จากที่จำไว้
local function manage(
	self: any,
	player: Player,
	data: any,
	change: (Clan, ClanConfig.Member, ClanConfig.Member) -> string?
): string?
	local clanId = self:IdOf(player)
	if clanId == "" or not data.UserId then
		return nil
	end
	return self:Change(clanId, function(clan): string?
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
		removeMember(clan, tostring(data.UserId))
		ClanConfig.AddLog(clan, `{player.Name} removed {other.Name}`)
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
	ClanConfig.AddLog(clan, `{other.Name} is now an elder`)
end)

Actions.Demote = leaderOnly(function(clan, _, other)
	other.Role = "Member"
	ClanConfig.AddLog(clan, `{other.Name} is no longer an elder`)
end)

Actions.MakeLeader = leaderOnly(function(clan, me, other)
	me.Role, other.Role = "Elder", "Leader"
	ClanConfig.AddLog(clan, `{other.Name} is the new leader`)
end)

function Actions.Say(self, player, data)
	local clanId, phrase = self:IdOf(player), ClanConfig.PHRASES[data.Number]
	if clanId == "" or not phrase then
		return nil
	end
	return self:Change(clanId, function(clan): string?
		if not clan.Members[keyOf(player)] then
			return "You are not in this clan"
		end
		ClanConfig.AddLog(clan, `{player.Name}: {phrase}`)
		return nil
	end)
end

function Actions.AskTroops(self, player)
	local clanId = self:IdOf(player)
	if clanId == "" then
		return nil
	end
	local buildings: BaseStats.Buildings = self._PlayerDataService:Get(player, "PlayerBuildings") or {}
	local space = ClanConfig.GiftSpace(buildings)
		- Army.Space(self._PlayerDataService:Get(player, "Troops") or {}).Gifts
	if space <= 0 then
		return "Use the troops from your clan first"
	end
	return self:Change(clanId, function(clan): string?
		if not clan.Members[keyOf(player)] then
			return "You are not in this clan"
		end
		local last: { At: number, Space: number }? = clan.Requests[keyOf(player)]
		if last and os.time() < last.At + ClanConfig.ASK_SECONDS then
			return "You asked a moment ago"
		end
		clan.Requests[keyOf(player)] = { At = os.time(), Space = space }
		ClanConfig.AddLog(clan, `{player.Name} needs troops`)
		return nil
	end)
end

-- ทหาร Number (UnitEnum) จำนวน Count ให้ UserId
-- หักจากคนให้ก่อน ไม่สำเร็จค่อยคืน: ทหารตัวเดียวจึงไม่มีทางกลายเป็นสอง
function Actions.Give(self, player, data)
	local clanId, target = self:IdOf(player), tostring(data.UserId)
	local unitEnum, count = data.Number or 0, data.Count or 0
	if clanId == "" or count < 1 or target == keyOf(player) then
		return nil
	elseif not self._TroopService:Take(player, unitEnum, count) then
		return "Those troops are not ready"
	end

	local space = UnitConfig.SpaceOf(unitEnum) * count
	local problem = self:Change(clanId, function(clan): string?
		local me: ClanConfig.Member? = clan.Members[keyOf(player)]
		local other, request = clan.Members[target], clan.Requests[target]
		if not me or not other then
			return "That player is not in the clan"
		elseif not request or request.Space < space then
			return `{other.Name} has no space for that`
		end
		request.Space -= space
		me.Donated += space
		ClanConfig.AddLog(clan, `{player.Name} gave troops to {other.Name}`)
		return nil
	end)
	if
		not problem
		and not self._PlayerDataService:SendMail(data.UserId, { Kind = "Gift", UnitEnum = unitEnum, Count = count })
	then
		problem = CONFIG.BUSY_TEXT
	end
	if problem then
		self._TroopService:PutBack(player, unitEnum, count)
	else
		self._ExperienceService:Add(player, space)
	end
	return problem
end

function Actions.Search(self, player, data)
	local name = ClanConfig.NormalName(data.Text or "")
	if not name then
		return `A clan name has {ClanConfig.NAME_MIN} to {ClanConfig.NAME_MAX} letters`
	end
	local clan = self:View(name)
	if not clan then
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

-- ผู้เล่นหนึ่งคนทำทีละคำสั่ง; run คืนข้อความ = บอกผู้เล่นว่าไม่ทำเพราะอะไร
function ClanService:Act(player: Player, run: () -> string?)
	if not self._PlayerDataService:IsDataLoaded(player) then
		return
	elseif self._busy[player] then
		self:_tell(player, "One moment...") -- คำสั่งก่อนหน้ายังไม่เสร็จ
		return
	end
	self._busy[player] = true
	task.spawn(function()
		local startedAt = os.clock()
		local ok, problem = pcall(run)
		if not ok then
			warn(`[ClanService] {player.Name}: {problem}`)
			problem = CONFIG.BUSY_TEXT
		end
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
	self._TroopService = ServiceLocator:Get("TroopService")
	self._ExperienceService = ServiceLocator:Get("ExperienceService")
end

function ClanService:Start()
	if not guard:MarkStarted() then
		return
	end

	EventBus:On(Events.C2S_CLAN_ACTION, function(data)
		self:Act(data.Player, function()
			return Actions[data.Action](self, data.Player, data)
		end)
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
				local clanId = self:IdOf(player)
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
