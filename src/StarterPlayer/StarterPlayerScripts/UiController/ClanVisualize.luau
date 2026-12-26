--!strict
-- หน้าต่างคลัน: ยังไม่มีคลัน = หาและสร้าง, มีแล้ว = แชท ขอทหาร สงคราม และรายชื่อสมาชิก
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")
local Army = require(ReplicatedStorage.Shared.Army)
local BaseStats = require(ReplicatedStorage.Shared.BaseStats)
local ClanConfig = require(ReplicatedStorage.Shared.ClanConfig)
local Events = require(ReplicatedStorage.Shared.Events)
local GameEnum = require(ReplicatedStorage.Shared.GameEnum)
local UnitConfig = require(ReplicatedStorage.Shared.UnitConfig)
local WarConfig = require(ReplicatedStorage.Shared.WarConfig)
local EventBus = require(ReplicatedStorage.SystemsShared.EventBus)
local Ui = require(ReplicatedStorage.Utils.Ui)

local ClanVisualize = {}
ClanVisualize.__index = ClanVisualize
function ClanVisualize.new()
	local self = setmetatable({}, ClanVisualize)
	self._PlayerDataController = nil
	self._clan = nil :: ClanConfig.Clan?
	self._entries = {} :: { { Name: string, Members: number, Trophies: number } }
	self._tab = "Chat"
	self._givingTo = nil :: string? -- กำลังเลือกทหารให้ใคร
	self._entry = nil :: WarConfig.Entry?
	self._war = nil :: WarConfig.War?
	return self
end

function ClanVisualize:SetDependencies(locator)
	self._PlayerDataController = locator:Get("PlayerDataController")
end

type Fields = { Text: string?, UserId: number?, Number: number?, Count: number? }
local function ask(action: string, fields: Fields?): () -> ()
	return function()
		local message: any = table.clone(fields or {})
		message.Action = action
		EventBus:Emit(Events.C2S_CLAN_ACTION, message)
	end
end

local function askWar(action: string, userId: number?): () -> ()
	return function()
		EventBus:Emit(Events.C2S_WAR_ACTION, { Action = action, UserId = userId })
	end
end

function ClanVisualize:_searchRows(): { Ui.Row }
	local cost = ClanConfig.CREATE_COST
	local rows: { Ui.Row } = {
		{
			Input = {
				Placeholder = "Search a clan by its name",
				Button = "Search",
				OnSubmit = function(text)
					ask("Search", { Text = text })()
				end,
			},
		},
		{
			Input = {
				Placeholder = `Start your own clan: type a name ({cost.Amount} {cost.Resource})`,
				Button = "Create",
				OnSubmit = function(text)
					ask("Create", { Text = text })()
				end,
			},
		},
		{ Title = "Clans", IsTitle = true },
	}
	for _, entry in self._entries do
		table.insert(rows, {
			IsSmall = true,
			Picture = { Icon = "Clan" },
			Title = entry.Name,
			Amounts = {
				{ Icon = "Members", Text = `{entry.Members}/{ClanConfig.MAX_MEMBERS}` },
				{ Icon = "trophies", Text = Ui.number(entry.Trophies) },
			},
			Buttons = {
				{
					Text = "Join",
					WhyNot = if entry.Members >= ClanConfig.MAX_MEMBERS then "That clan is full" else nil,
					OnClick = ask("Join", { Text = entry.Name }),
				},
			},
		})
	end
	if #self._entries == 0 then
		table.insert(rows, { Text = "No clans yet. Start the first one!" })
	end
	return rows
end

function ClanVisualize:_troops(): { Army.Troop }
	return self._PlayerDataController:Get("Troops") or {}
end

-- ปุ่มขอทหาร และคนอื่นที่กำลังขออยู่
function ClanVisualize:_requestRows(clan: ClanConfig.Clan): { Ui.Row }
	local myId = tostring(Players.LocalPlayer.UserId)
	local mine = clan.Requests[myId]
	local wait = if mine then mine.At + ClanConfig.ASK_SECONDS - workspace:GetServerTimeNow() else 0
	local buildings: BaseStats.Buildings = self._PlayerDataController:Get("PlayerBuildings") or {}
	local space = ClanConfig.GiftSpace(buildings) - Army.Space(self:_troops()).Gifts
	local isFull = space <= 0
	local rows: { Ui.Row } = {
		{
			Text = if isFull
				then "Your clan filled your army. Go raid!"
				else `Your clan can give you {space} spaces of troops on top of your own army`,
			Buttons = {
				{
					Text = if wait > 0 then `Ask again in {Ui.time(wait)}` else "Ask for troops",
					WhyNot = if wait > 0
						then "You asked a moment ago"
						elseif isFull then "Use the troops from your clan first"
						else nil,
					OnClick = ask("AskTroops"),
				},
			},
		},
	}
	for _, entry in ClanConfig.Ranking(clan) do
		local userId = tostring(entry.UserId)
		local request = clan.Requests[userId]
		if userId ~= myId and request and request.Space > 0 then
			table.insert(rows, {
				Picture = Ui.face(entry.UserId),
				Title = `{entry.Member.Name} needs troops`,
				Text = `{request.Space} spaces left`,
				Buttons = {
					{
						Text = "Give",
						OnClick = function()
							self._givingTo = userId
							Ui.refresh()
						end,
					},
				},
			})
		end
	end
	return rows
end

function ClanVisualize:_giveRows(other: ClanConfig.Member, userId: string, space: number): { Ui.Row }
	local rows: { Ui.Row } = {
		{
			Title = `Troops for {other.Name}: {space} spaces left`,
			IsTitle = true,
			IsFixed = true,
			Buttons = {
				{
					Text = "Back",
					Color = Ui.COLORS.Blue,
					OnClick = function()
						self._givingTo = nil
						Ui.refresh()
					end,
				},
			},
		},
	}
	local own = {}
	for _, troop in self:_troops() do
		if not troop.IsGift then
			table.insert(own, troop)
		end
	end
	local ready = Army.CountReady(own, workspace:GetServerTimeNow())
	for _, unitEnum in UnitConfig.ALL do
		local count = ready[unitEnum]
		if count then
			local most = math.min(count, space // UnitConfig.SpaceOf(unitEnum))
			local amounts: { number } = { 1 }
			if most > 1 then
				table.insert(amounts, most)
			end
			local buttons: { Ui.Button } = {}
			for _, amount in amounts do
				table.insert(buttons, {
					Text = `Give {amount}`,
					WhyNot = if most > 0 then nil else "No room for that troop",
					OnClick = ask("Give", { UserId = tonumber(userId), Number = unitEnum, Count = amount }),
				})
			end
			local unitType = GameEnum:GetUnitTypeById(unitEnum)
			local levels = self._PlayerDataController:Get("TroopLevels") or {}
			table.insert(rows, {
				Picture = Ui.picture("Units", unitType, Army.LevelOf(levels, unitEnum, workspace:GetServerTimeNow())),
				Title = GameEnum.Display(unitType),
				Text = `{count} ready`,
				Buttons = buttons,
			})
		end
	end
	if #rows == 1 then
		table.insert(rows, { Text = "You have no trained troops. Train some first." })
	end
	return rows
end

function ClanVisualize:_chatRows(clan: ClanConfig.Clan): { Ui.Row }
	local rows: { Ui.Row } = self:_requestRows(clan)
	local buttons: { Ui.Button } = {}
	for index, phrase in ClanConfig.PHRASES do
		buttons[index] = { Text = phrase, Color = Ui.COLORS.Blue, OnClick = ask("Say", { Number = index }) }
	end
	table.insert(rows, { Buttons = buttons })
	local now = workspace:GetServerTimeNow()
	for _, entry in clan.Log do
		table.insert(rows, { Text = `{entry.Text}  ({Ui.time(now - entry.Time)} ago)` })
	end
	return rows
end

local OUTCOME_TEXT: { [WarConfig.Outcome]: string } =
	{ Won = "Your clan won!", Lost = "Your clan lost.", Draw = "It is a draw." }

-- ฐานที่ยังตีได้น้อยสุดอยู่บนสุด
local function byStars(fighters: { [string]: WarConfig.Fighter }): { { UserId: number, Fighter: WarConfig.Fighter } }
	local list = {}
	for userId, fighter in fighters do
		table.insert(list, { UserId = tonumber(userId) :: number, Fighter = fighter })
	end
	table.sort(list, function(a, b)
		local toA, toB = a.Fighter.Stars * 1000 + a.Fighter.Percent, b.Fighter.Stars * 1000 + b.Fighter.Percent
		return if toA == toB then a.UserId < b.UserId else toA < toB
	end)
	return list
end

-- ฐานหนึ่งในสงคราม และผลที่ดีที่สุดที่โดนตีไป
local function baseRow(userId: number, fighter: WarConfig.Fighter): Ui.Row
	local row: Ui.Row = { IsSmall = true, Picture = Ui.face(userId), Title = fighter.Name }
	if fighter.By then
		row.Text = `Best attack: {fighter.By}`
		row.Amounts = { { Icon = "Star", Text = `{fighter.Stars}/3, {fighter.Percent}%` } }
	else
		row.Text = "Not attacked yet"
	end
	return row
end

-- nil = ตีได้
function ClanVisualize:_whyNoAttack(mine: WarConfig.Fighter?, isTimeUp: boolean): string?
	if not mine then
		return "You joined after this war began"
	elseif isTimeUp then
		return "The war is over"
	elseif mine.Attacks <= 0 then
		return "You used all your attacks"
	elseif not next(Army.CountReady(self:_troops(), workspace:GetServerTimeNow())) then
		return "Train some troops first"
	end
	return nil
end

function ClanVisualize:_fightRows(clan: ClanConfig.Clan, war: WarConfig.War): { Ui.Row }
	local now = workspace:GetServerTimeNow()
	local isOver = WarConfig.IsOver(war.EndsAt, now)
	local opponentId, enemies = WarConfig.Enemies(war, clan.Id)
	local stars = WarConfig.Score(war, clan.Id)
	local theirStars = WarConfig.Score(war, opponentId)
	local fighters = war.Sides[clan.Id]
	local mine = fighters[tostring(Players.LocalPlayer.UserId)]
	local outcome: WarConfig.Outcome = WarConfig.Outcome(war, clan.Id)
	local trophies = self._PlayerDataController:Get("Trophies") or 0

	local status: string
	local buttons: { Ui.Button }? = nil
	if isOver then
		status = OUTCOME_TEXT[outcome]
		local reward: number = if mine then WarConfig.Reward(outcome, mine.Earned, trophies) else 0
		if reward > 0 then
			status ..= `\n{Ui.number(reward)} Crystals and Aethers for you`
			buttons = {
				{
					Text = if mine.IsPaid then "Collected" else "Collect",
					WhyNot = if mine.IsPaid then "You already collected this" else nil,
					OnClick = askWar("Collect"),
				},
			}
		end
	elseif now >= war.EndsAt then
		status = "Counting the last attacks..."
	else
		status = `{Ui.time(war.EndsAt - now)} left. `
			.. (if mine then `You have {mine.Attacks} attacks left.` else "You joined after this war began.")
			.. `\nIf your clan wins, every star you get is worth {Ui.number(WarConfig.Reward("Won", 1, trophies))} Crystals and Aethers.`
	end

	local rows: { Ui.Row } = {
		{
			Picture = { Icon = "War" },
			Title = `{clan.Id} {stars} : {theirStars} {opponentId}`,
			Text = status,
			Buttons = buttons,
		},
		{ Title = `Bases of {opponentId}`, IsTitle = true },
	}
	local whyNot = self:_whyNoAttack(mine, now >= war.EndsAt)
	for _, entry in byStars(enemies) do
		local row = baseRow(entry.UserId, entry.Fighter)
		if not isOver then
			row.Buttons = {
				{
					Text = "Attack",
					Color = Ui.COLORS.Gold,
					WhyNot = whyNot,
					OnClick = askWar("Attack", entry.UserId),
				},
			}
		end
		table.insert(rows, row)
	end
	table.insert(rows, { Title = "Our bases", IsTitle = true })
	for _, entry in byStars(fighters) do
		table.insert(rows, baseRow(entry.UserId, entry.Fighter))
	end
	return rows
end

function ClanVisualize:_warRows(clan: ClanConfig.Clan, me: ClanConfig.Member): { Ui.Row }
	local entry: WarConfig.Entry?, war: WarConfig.War? = self._entry, self._war
	local now = workspace:GetServerTimeNow()
	if entry and not entry.WarId then
		return {
			{
				Text = `Looking for another clan for {Ui.time(now - entry.Since)}.\nThe search goes on while you are away.`,
			},
		}
	elseif entry and not war then
		return { { Text = "The war is about to begin..." } }
	end

	local rows: { Ui.Row } = {}
	if not war or WarConfig.IsOver(war.EndsAt, now) then
		table.insert(rows, {
			Picture = { Icon = "War" },
			Title = `Wars won: {clan.Wins}`,
			Text = `A war takes 24 hours. Everyone has {WarConfig.ATTACKS} attacks, and the best result on every base counts.`,
			Buttons = {
				{
					Text = "Start a war",
					Color = Ui.COLORS.Gold,
					WhyNot = if me.Role == "Member" then "Only the leader and elders can start a war" else nil,
					OnClick = askWar("Start"),
				},
			},
		})
	end
	if war then
		local fight: { Ui.Row } = self:_fightRows(clan, war)
		table.move(fight, 1, #fight, #rows + 1, rows)
	end
	return rows
end

function ClanVisualize:_memberRows(clan: ClanConfig.Clan, me: ClanConfig.Member): { Ui.Row }
	local ranking = ClanConfig.Ranking(clan)
	local rows: { Ui.Row } = {
		{
			Picture = { Icon = "Clan" },
			Title = clan.Id,
			Amounts = {
				{ Icon = "trophies", Text = Ui.number(ClanConfig.Trophies(clan)) },
				{ Icon = "Members", Text = `{#ranking}/{ClanConfig.MAX_MEMBERS}` },
				{ Icon = "War", Text = `{clan.Wins} wars won` },
			},
			Buttons = {
				{
					Text = "Leave clan",
					Color = Ui.COLORS.Red,
					Sure = `Leave {clan.Id}? Press again to leave.`,
					OnClick = ask("Leave"),
				},
			},
		},
	}
	for rank, entry in ranking do
		local member, target = entry.Member, { UserId = entry.UserId }
		local buttons: { Ui.Button } = {}
		if me.Role == "Leader" and member.Role ~= "Leader" then
			if member.Role == "Elder" then
				table.insert(buttons, {
					Text = "Leader",
					Sure = `Make {member.Name} the leader? You become an elder.`,
					OnClick = ask("MakeLeader", target),
				})
				table.insert(buttons, { Text = "Demote", Color = Ui.COLORS.Blue, OnClick = ask("Demote", target) })
			else
				table.insert(buttons, { Text = "Promote", OnClick = ask("Promote", target) })
			end
		end
		if ClanConfig.IsAbove(me.Role, member.Role) then
			table.insert(buttons, {
				Text = "Kick",
				Color = Ui.COLORS.Red,
				Sure = `Kick {member.Name}? Press again to do it.`,
				OnClick = ask("Kick", target),
			})
		end
		table.insert(rows, {
			IsSmall = true,
			Picture = Ui.face(entry.UserId),
			Title = `{rank}. {member.Name}`,
			Text = `{member.Role}, gave {Ui.number(member.Donated)} spaces of troops`,
			Amounts = { { Icon = "trophies", Text = Ui.number(member.Trophies) } },
			Color = if entry.UserId == Players.LocalPlayer.UserId then Ui.COLORS.Mine else nil,
			Buttons = buttons,
		})
	end
	return rows
end

function ClanVisualize:_rows(): { Ui.Row }
	local clan: ClanConfig.Clan? = self._clan
	local me = clan and clan.Members[tostring(Players.LocalPlayer.UserId)]
	if not clan or not me then
		return self:_searchRows()
	end

	local givingTo: string? = self._givingTo
	local request = if givingTo then clan.Requests[givingTo] else nil
	if givingTo and request and request.Space > 0 then
		return self:_giveRows(clan.Members[givingTo], givingTo, request.Space)
	end
	self._givingTo = nil :: string?

	local tabs = Ui.tabs({ "Chat", "War", "Members" }, self._tab, function(tab)
		self._tab = tab
		if tab == "War" then
			askWar("Show")()
		end
	end)
	local rows: { Ui.Row } = if self._tab == "Members"
		then self:_memberRows(clan, me)
		elseif self._tab == "War" then self:_warRows(clan, me)
		else self:_chatRows(clan)
	table.insert(rows, tabs)
	return rows
end

function ClanVisualize:Start()
	local window = Ui.window("Clan", function()
		return self:_rows()
	end, function()
		return if self._clan then self._clan.Id else "Clans"
	end)
	local function toggle()
		if not self._clan and not window.IsOpen() then
			EventBus:Emit(Events.C2S_REQUEST_TOP_CLANS)
		end
		window.Toggle()
	end
	Ui.menuButton("Clan", "Clan", toggle)
	EventBus:On(Events.LOCAL_TOGGLE_UI, function(target)
		if target == "Clan" then -- จากหน้ากองทัพ: ปุ่มขอทหารอยู่ในแชท
			self._tab = "Chat"
			toggle()
		end
	end)

	EventBus:On(Events.S2C_CLAN, function(data)
		self._clan = data.Clan
		Ui.refresh()
	end)
	EventBus:On(Events.S2C_WAR, function(data)
		self._entry, self._war = data.Entry, data.War
		Ui.refresh()
	end)
	EventBus:On(Events.S2C_CLAN_LIST, function(data)
		self._entries = data.Entries
		Ui.refresh()
	end)
end

return ClanVisualize.new()
