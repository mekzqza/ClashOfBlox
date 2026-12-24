--!strict
--[[
    สงครามคลัน: สองคลันมีเวลา 24 ชั่วโมง ตีฐานกันคนละ 2 ครั้ง นับผลที่ดีที่สุดของแต่ละฐาน

    ใน DataStore มีสองอย่าง
    - รายชื่อ (key เดียวของทั้งเกม): คลันไหนรอคู่ หรือสู้กับใครอยู่ จับคู่ใน UpdateAsync ครั้งเดียว
      สองเซิร์ฟเวอร์จับคลันเดียวกันพร้อมกันจึงไม่มีทางได้สองคู่
    - บันทึกของแต่ละสงคราม: ใครตีใครได้กี่ดาว คนแรกที่เปิดดูเป็นคนสร้าง
    เซิร์ฟเวอร์ดับกลางทางตรงไหน รอบถัดไปของเซิร์ฟเวอร์ไหนก็ทำต่อได้
]]
local DataStoreService = game:GetService("DataStoreService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local ClanConfig = require(ReplicatedStorage.Shared.ClanConfig)
local Events = require(ReplicatedStorage.Shared.Events)
local RaidConfig = require(ReplicatedStorage.Shared.RaidConfig)
local WarConfig = require(ReplicatedStorage.Shared.WarConfig)
local EventBus = require(ReplicatedStorage.SystemsShared.EventBus)
local IdempotentGuard = require(ServerScriptService.Utils.IdempotentGuard)
local ServiceLocator = require(ServerScriptService.Utils.ServiceLocator)
local guard = IdempotentGuard.new("WarService")

local CONFIG = {
	STORE = "COB_Wars_v1",
	-- ponytail: ทั้งเกมใช้ key เดียว รับได้ราวสองหมื่นคลัน; เกินนั้นค่อยแยกตามช่วงถ้วย
	LIST_KEY = "List",
	REFRESH_SECONDS = 20,
	MAX_TRIES = 5, -- คลันที่รออยู่อาจเลิกไปแล้ว ลองคลันถัดไปได้กี่ครั้ง
	KEEP_SECONDS = 7 * 86400, -- จบไปนานเท่านี้แล้วลบออกจากรายชื่อ
	BUSY_TEXT = "The war service is busy, try again",
}

type Clan = ClanConfig.Clan
type War = WarConfig.War
type List = { Count: number, Clans: { [string]: WarConfig.Entry } }

local WarService = {}
WarService.__index = WarService
function WarService.new()
	local self = setmetatable({}, WarService)
	self._ClanService = nil
	self._RaidService = nil
	self._BattleService = nil
	self._PlayerDataService = nil
	self._list = nil :: List? -- nil = ยังไม่เคยอ่าน
	self._wars = {} :: { [string]: War }
	self._shown = {} :: { [string]: string } -- สิ่งที่สมาชิกแต่ละคลันเห็นอยู่
	self._isRefreshing = false
	return self
end

local function store(): any
	return DataStoreService:GetDataStore(CONFIG.STORE)
end

-- yield; change คืน nil = ไม่เปลี่ยน; คืนค่าใหม่ หรือ nil ถ้าไม่ได้เปลี่ยนหรือ DataStore ล่ม
function WarService:_change(key: string, change: (old: any) -> any): any
	local isChanged = false
	local ok, value = pcall(function()
		return store():UpdateAsync(key, function(old)
			local new = change(old)
			isChanged = new ~= nil
			return new
		end)
	end)
	if not ok then
		warn(`[WarService] could not change {key}: {value}`)
	end
	return if ok and isChanged then value else nil
end

function WarService:_entry(clanId: string): WarConfig.Entry?
	local list: List? = self._list
	return if list then list.Clans[clanId] else nil
end

local function warsIn(list: List): { [string]: boolean }
	local ids = {}
	for _, entry in list.Clans do
		if entry.WarId then
			ids[entry.WarId] = true
		end
	end
	return ids
end

-- yield; จับคู่กับคลันที่รออยู่ซึ่งถ้วยรวมใกล้เราสุด ไม่มีใครรอ = ลงชื่อรอ; false = DataStore ล่ม
function WarService:_match(clan: Clan): boolean
	local trophies = ClanConfig.Trophies(clan)
	local waiting: { { Id: string, Gap: number } } = {}
	for clanId, entry in (self._list :: List).Clans do
		if clanId ~= clan.Id and not entry.WarId then
			table.insert(waiting, { Id = clanId, Gap = math.abs(entry.Trophies - trophies) })
		end
	end
	table.sort(waiting, function(a, b)
		return if a.Gap == b.Gap then a.Id < b.Id else a.Gap < b.Gap
	end)

	local opponentId: string? = nil
	local gone: { string } = {} -- เลิกคลันไประหว่างรอ
	for index = 1, math.min(#waiting, CONFIG.MAX_TRIES) do
		if self._ClanService:View(waiting[index].Id) then
			opponentId = waiting[index].Id
			break
		end
		table.insert(gone, waiting[index].Id)
	end

	local now = os.time()
	local before: { [string]: boolean } = {}
	local list: List? = self:_change(CONFIG.LIST_KEY, function(old)
		local latest: List = old or { Count = 0, Clans = {} }
		before = warsIn(latest)
		for clanId, entry in table.clone(latest.Clans) do
			local isGone = not entry.WarId and table.find(gone, clanId)
			if isGone or (entry.EndsAt and now > entry.EndsAt + CONFIG.KEEP_SECONDS) then
				latest.Clans[clanId] = nil
			end
		end

		local mine: WarConfig.Entry? = latest.Clans[clan.Id]
		if mine and mine.EndsAt and not WarConfig.IsOver(mine.EndsAt, now) then
			return latest -- เซิร์ฟเวอร์อื่นจับคู่ให้แล้ว
		end
		local opponent = if opponentId then latest.Clans[opponentId] else nil
		if opponentId and opponent and not opponent.WarId then
			latest.Count += 1
			local warId, endsAt = `War{latest.Count}`, now + WarConfig.SECONDS
			latest.Clans[clan.Id] =
				{ Trophies = trophies, Since = now, WarId = warId, Opponent = opponentId, EndsAt = endsAt }
			latest.Clans[opponentId] =
				{ Trophies = opponent.Trophies, Since = now, WarId = warId, Opponent = clan.Id, EndsAt = endsAt }
		elseif not mine or mine.WarId then
			latest.Clans[clan.Id] = { Trophies = trophies, Since = now }
		end
		return latest
	end)
	if not list then
		return false
	end
	self._list = list

	-- สงครามที่ทั้งสองคลันไปต่อแล้ว ไม่มีใครเปิดดูได้อีก
	local after = warsIn(list)
	for warId in before do
		if not after[warId] then
			task.spawn(function()
				pcall(function()
					store():RemoveAsync(warId)
				end)
			end)
		end
	end
	return true
end

-- yield; ฝั่งละเท่ากัน เอาคนถ้วยสูงสุดก่อน
function WarService:_create(clan: Clan, warId: string, opponentId: string, endsAt: number): War?
	local opponent: Clan? = self._ClanService:View(opponentId)
	local ours = ClanConfig.Ranking(clan)
	local theirs = if opponent then ClanConfig.Ranking(opponent) else {}
	local size = math.min(#ours, #theirs)
	local function side(ranking: typeof(ours)): { [string]: WarConfig.Fighter }
		local fighters = {}
		for index = 1, size do
			fighters[tostring(ranking[index].UserId)] = {
				Name = ranking[index].Member.Name,
				Attacks = WarConfig.ATTACKS,
				Earned = 0,
				Stars = 0,
				Percent = 0,
			}
		end
		return fighters
	end
	local war: War = {
		Id = warId,
		Version = 1,
		EndsAt = endsAt,
		Sides = { [clan.Id] = side(ours), [opponentId] = side(theirs) },
	}
	return self:_change(warId, function(old)
		return old or war
	end)
end

-- yield; error ถ้า DataStore ล่ม
function WarService:_follow(clan: Clan, entry: WarConfig.Entry)
	local warId, opponentId, endsAt = entry.WarId :: string, entry.Opponent :: string, entry.EndsAt :: number
	local war: War? = store():GetAsync(warId) or self:_create(clan, warId, opponentId, endsAt)
	if not war then
		return
	end
	self._wars[warId] = war

	-- ประกาศในแชทคลันครั้งเดียว ไม่ว่ามีกี่เซิร์ฟเวอร์เห็นพร้อมกัน
	local isOver = WarConfig.IsOver(endsAt, os.time())
	local news = `{warId} {if isOver then "over" else "started"}`
	if clan.WarNews == news then
		return
	end
	self._ClanService:Change(clan.Id, function(latest: Clan): string?
		if latest.WarNews == news then
			return "already told"
		end
		latest.WarNews = news
		if isOver then
			local outcome = WarConfig.Outcome(war, clan.Id)
			latest.Wins += if outcome == "Won" then 1 else 0
			ClanConfig.AddLog(latest, `War against {opponentId} is over: {outcome:lower()}`)
		else
			ClanConfig.AddLog(latest, `War against {opponentId}! Everyone has {WarConfig.ATTACKS} attacks`)
		end
		return nil
	end)
end

-- yield; อ่านใหม่ทุกอย่างของคลันที่มีคนออนไลน์ที่นี่
function WarService:_refresh()
	local clans: { [string]: Clan } = table.clone(self._ClanService:Online())
	if self._isRefreshing or not next(clans) then
		return
	end
	self._isRefreshing = true
	local ok, err = pcall(function()
		self._list = store():GetAsync(CONFIG.LIST_KEY) or { Count = 0, Clans = {} }
		for clanId, clan in clans do
			local entry: WarConfig.Entry? = self:_entry(clanId)
			if entry and not entry.WarId then
				self:_match(clan) -- คลันที่เริ่มหาพร้อมกันเป๊ะเมื่อรอบก่อน เจอกันตรงนี้
				entry = self:_entry(clanId)
			end
			if entry and entry.WarId then
				self:_follow(clan, entry)
			end
			self:_show(clanId)
		end
	end)
	self._isRefreshing = false
	if not ok then
		warn(`[WarService] could not read the wars: {err}`)
	end
end

-- ส่งให้สมาชิกที่อยู่ที่นี่ ถ้ามีอะไรเปลี่ยน
function WarService:_show(clanId: string)
	local entry: WarConfig.Entry? = self:_entry(clanId)
	local war = if entry and entry.WarId then self._wars[entry.WarId] else nil
	local seen = if entry then `{entry.WarId} {if war then war.Version else 0}` else ""
	if self._shown[clanId] == seen then
		return
	end
	self._shown[clanId] = seen
	for _, player in self._ClanService:Members(clanId) do
		self:_send(player)
	end
end

function WarService:_send(player: Player)
	local entry: WarConfig.Entry? = self:_entry(self._ClanService:IdOf(player))
	EventBus:Emit(Events.S2C_WAR, {
		Player = player,
		Entry = entry,
		War = if entry and entry.WarId then self._wars[entry.WarId] else nil,
	})
end

-- สงครามของผู้เล่นตามที่รู้ล่าสุด; Fighter = nil เข้าคลันหลังสงครามเริ่ม
function WarService:_warOf(player: Player): (War?, string, WarConfig.Fighter?)
	local clanId = self._ClanService:IdOf(player)
	local entry: WarConfig.Entry? = self:_entry(clanId)
	local war = if entry and entry.WarId then self._wars[entry.WarId] else nil
	local side = if war then war.Sides[clanId] else nil
	return war, clanId, if side then side[tostring(player.UserId)] else nil
end

-- yield; change แก้สงครามที่ได้รับตรงๆ คืนข้อความ = ไม่แก้เพราะอะไร
function WarService:_changeWar(warId: string, clanId: string, change: (war: War) -> string?): string?
	local problem: string? = CONFIG.BUSY_TEXT
	local war: War? = self:_change(warId, function(old): War?
		problem = if old then change(old) else "This war is gone"
		if problem then
			return nil
		end
		old.Version += 1
		return old
	end)
	if not war then
		return problem or CONFIG.BUSY_TEXT
	end
	self._wars[warId] = war
	self:_show(clanId)
	return nil
end

-- yield, error ถ้า DataStore ล่ม; ลบคนนี้ออกจากสงครามล่าสุดของคลัน ดูคำสั่ง erasedata
function WarService:Forget(clanId: string, userId: string, name: string)
	local list: List? = store():GetAsync(CONFIG.LIST_KEY)
	local entry: WarConfig.Entry? = if list then list.Clans[clanId] else nil
	if not entry or not entry.WarId then
		return
	end
	local problem = self:_changeWar(entry.WarId, clanId, function(war): string?
		war.Sides[clanId][userId] = nil
		for _, fighters in war.Sides do
			for _, fighter in fighters do
				if fighter.By == name then
					fighter.By = nil
				end
			end
		end
		return nil
	end)
	assert(problem ~= CONFIG.BUSY_TEXT, problem)
end

-- ผลของการตีหนึ่งครั้ง; ออกจากเกมกลางคัน = 0 ดาว
function WarService:Report(player: Player, target: RaidConfig.Target, stars: number, percent: number)
	local war = target.War :: { Id: string, ClanId: string }
	task.spawn(function()
		local problem = self:_changeWar(war.Id, war.ClanId, function(latest): string?
			local _, enemies = WarConfig.Enemies(latest, war.ClanId)
			local me = latest.Sides[war.ClanId][tostring(player.UserId)]
			local base = enemies[tostring(target.UserId)]
			if not me or not base or me.Attacks <= 0 or WarConfig.IsOver(latest.EndsAt, os.time()) then
				return "This attack came too late"
			end
			me.Attacks -= 1
			me.Earned += stars
			if stars > base.Stars or (stars == base.Stars and percent > base.Percent) then
				base.Stars, base.Percent, base.By = stars, percent, player.Name
			end
			return nil
		end)
		if problem then
			warn(`[WarService] an attack of {player.Name} did not count: {problem}`)
			EventBus:Emit(Events.S2C_NOTICE, { Player = player, Text = problem })
		end
	end)
end

-- ── คำสั่งจากหน้าจอ: คืนข้อความ = ไม่ทำเพราะอะไร ─────────────────
local Actions = {} :: { [string]: (self: any, player: Player, data: any) -> string? }

function Actions.Start(self, player)
	local clan: Clan? = self._ClanService:GetClan(player)
	local me = if clan then clan.Members[tostring(player.UserId)] else nil
	if not clan or not me then
		return nil
	elseif me.Role == "Member" then
		return "Only the leader and elders can start a war"
	end
	self._list = store():GetAsync(CONFIG.LIST_KEY) or { Count = 0, Clans = {} }
	if not self:_match(clan) then
		return CONFIG.BUSY_TEXT
	end
	self:_show(clan.Id)
	self:_refresh() -- เจอคู่ทันที = เปิดสงครามเลย ไม่ต้องรอรอบหน้า
	return nil
end

function Actions.Attack(self, player, data)
	local war: War?, clanId: string, me: WarConfig.Fighter? = self:_warOf(player)
	if not war then
		return nil
	elseif not me then
		return "You joined after this war began"
	elseif os.time() >= war.EndsAt then
		return "The war is over"
	elseif me.Attacks <= 0 then
		return "You used all your attacks"
	end
	local _, enemies = WarConfig.Enemies(war, clanId)
	local enemy = enemies[tostring(data.UserId)]
	if enemy then
		self._RaidService:FoundTarget(player, {
			UserId = data.UserId,
			Name = enemy.Name,
			War = { Id = war.Id, ClanId = clanId },
		})
	end
	return nil
end

function Actions.Collect(self, player)
	local war: War?, clanId: string, me: WarConfig.Fighter? = self:_warOf(player)
	if not war or not me or not WarConfig.IsOver(war.EndsAt, os.time()) then
		return nil
	end
	local reward = 0
	local problem = self:_changeWar(war.Id, clanId, function(latest): string?
		local fighter = latest.Sides[clanId][tostring(player.UserId)]
		if fighter.IsPaid then
			return "You already collected this"
		end
		fighter.IsPaid = true
		reward = WarConfig.Reward(
			WarConfig.Outcome(latest, clanId),
			fighter.Earned,
			self._PlayerDataService:Get(player, "Trophies") or 0
		)
		return nil
	end)
	if not problem then
		self._BattleService:PayLoot(player, { Crystals = reward, Aethers = reward })
	end
	return problem
end

function WarService:Init()
	if not guard:MarkInitialized() then
		return
	end
	self._ClanService = ServiceLocator:Get("ClanService")
	self._RaidService = ServiceLocator:Get("RaidService")
	self._BattleService = ServiceLocator:Get("BattleService")
	self._PlayerDataService = ServiceLocator:Get("PlayerDataService")
end

function WarService:Start()
	if not guard:MarkStarted() then
		return
	end

	EventBus:On(Events.C2S_WAR_ACTION, function(data)
		if data.Action == "Show" then
			task.spawn(function()
				if not self._list then
					self:_refresh()
				end
				self:_send(data.Player)
			end)
			return
		end
		self._ClanService:Act(data.Player, function()
			return Actions[data.Action](self, data.Player, data)
		end)
	end)

	task.spawn(function()
		while true do
			task.wait(CONFIG.REFRESH_SECONDS)
			self:_refresh()
		end
	end)
end

return WarService
