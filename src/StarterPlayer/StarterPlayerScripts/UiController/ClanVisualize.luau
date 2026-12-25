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

local PHRASES_PER_ROW = 2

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
				OnSubmit = function(text)
					ask("Search", { Text = text })()
				end,
			},
		},
		{
			Input = {
				Placeholder = `Start your own clan: type a name ({cost.Amount} {cost.Resource})`,
				OnSubmit = function(text)
					ask("Create", { Text = text })()
				end,
			},
		},
		{ Text = "Clans", IsTitle = true },
	}
	for _, entry in self._entries do
		table.insert(rows, {
			Text = `{entry.Name}: {entry.Members}/{ClanConfig.MAX_MEMBERS} members, {Ui.number(entry.Trophies)} trophies`,
			Buttons = {
				{
					Text = "Join",
					Enabled = entry.Members < ClanConfig.MAX_MEMBERS,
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
	local space = ClanConfig.GiftSpace(buildings) - Army.Space(self:_troops(), buildings).Gifts
	local rows: { Ui.Row } = {
		{
			Text = if space <= 0
				then "Your clan filled your army. Go raid!"
				else `Your clan can give you {space} spaces of troops on top of your own army`,
			Buttons = {
				{
					Text = if wait > 0 then `Ask again in {Ui.time(wait)}` else "Ask for troops",
					Enabled = wait <= 0 and space > 0,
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
				Text = `{entry.Member.Name} needs troops: {request.Space} spaces left`,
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
			Text = `Troops for {other.Name}: {space} spaces left`,
			IsTitle = true,
			Buttons = {
				{
					Text = "Back",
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
					Enabled = most > 0,
					OnClick = ask("Give", { UserId = tonumber(userId), Number = unitEnum, Count = amount }),
				})
			end
			table.insert(
				rows,
				{ Text = `{GameEnum.Display(GameEnum:GetUnitTypeById(unitEnum))}: {count} ready`, Buttons = buttons }
			)
		end
	end
	if #rows == 1 then
		table.insert(rows, { Text = "You have no trained troops. Train some first." })
	end
	return rows
end

function ClanVisualize:_chatRows(clan: ClanConfig.Clan): { Ui.Row }
	local rows: { Ui.Row } = self:_requestRows(clan)
	for first = 1, #ClanConfig.PHRASES, PHRASES_PER_ROW do
		local buttons: { Ui.Button } = {}
		for index = first, math.min(first + PHRASES_PER_ROW - 1, #ClanConfig.PHRASES) do
			table.insert(buttons, { Text = ClanConfig.PHRASES[index], OnClick = ask("Say", { Number = index }) })
		end
		table.insert(rows, { Text = if first == 1 then "Say:" else "", Buttons = buttons })
	end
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

local function baseText(fighter: WarConfig.Fighter): string
	return if fighter.By
		then `{fighter.Name}\n{fighter.Stars} stars, {fighter.Percent}% by {fighter.By}`
		else `{fighter.Name}\nnot attacked yet`
end

function ClanVisualize:_attack(userId: number)
	if not next(Army.CountReady(self:_troops(), workspace:GetServerTimeNow())) then
		Ui.toast("Train some troops first")
		return
	end
	askWar("Attack", userId)()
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
					Enabled = not mine.IsPaid,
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
		{ Text = `{clan.Id} {stars} : {theirStars} {opponentId}`, IsTitle = true },
		{ Text = status, Buttons = buttons },
		{ Text = `Bases of {opponentId}`, IsTitle = true },
	}
	for _, entry in byStars(enemies) do
		table.insert(rows, {
			Text = baseText(entry.Fighter),
			Buttons = if isOver
				then nil
				else {
					{
						Text = "Attack",
						Enabled = mine ~= nil and mine.Attacks > 0 and now < war.EndsAt,
						OnClick = function()
							self:_attack(entry.UserId)
						end,
					},
				},
		})
	end
	table.insert(rows, { Text = "Our bases", IsTitle = true })
	for _, entry in byStars(fighters) do
		table.insert(rows, { Text = baseText(entry.Fighter) })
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
			Text = `Clan war: 24 hours, {WarConfig.ATTACKS} attacks each, the best result on every base counts.`
				.. `\nWars won: {clan.Wins}`,
			Buttons = { { Text = "Start a war", Enabled = me.Role ~= "Member", OnClick = askWar("Start") } },
		})
	end
	if war then
		local fight: { Ui.Row } = self:_fightRows(clan, war)
		table.move(fight, 1, #fight, #rows + 1, rows)
	end
	return rows
end

function ClanVisualize:_memberRows(clan: ClanConfig.Clan, me: ClanConfig.Member): { Ui.Row }
	local rows: { Ui.Row } = {}
	for rank, entry in ClanConfig.Ranking(clan) do
		local member, target = entry.Member, { UserId = entry.UserId }
		local buttons: { Ui.Button } = {}
		if me.Role == "Leader" and member.Role ~= "Leader" then
			if member.Role == "Elder" then
				table.insert(buttons, { Text = "Leader", OnClick = ask("MakeLeader", target) })
				table.insert(buttons, { Text = "Demote", OnClick = ask("Demote", target) })
			else
				table.insert(buttons, { Text = "Promote", OnClick = ask("Promote", target) })
			end
		end
		if ClanConfig.IsAbove(me.Role, member.Role) then
			table.insert(buttons, { Text = "Kick", OnClick = ask("Kick", target) })
		end
		table.insert(rows, {
			Text = `{rank}. {member.Name}\n{member.Role}, {Ui.number(member.Trophies)} trophies, gave {Ui.number(
				member.Donated
			)}`,
			Buttons = buttons,
		})
	end
	table.insert(rows, { Text = "", Buttons = { { Text = "Leave clan", OnClick = ask("Leave") } } })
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
	local rows: { Ui.Row } = {
		{ Text = `{clan.Id}\n{Ui.number(ClanConfig.Trophies(clan))} trophies`, IsTitle = true, Buttons = tabs },
	}
	local content: { Ui.Row } = if self._tab == "Members"
		then self:_memberRows(clan, me)
		elseif self._tab == "War" then self:_warRows(clan, me)
		else self:_chatRows(clan)
	return table.move(content, 1, #content, #rows + 1, rows)
end

function ClanVisualize:Start()
	local window = Ui.window("Clan", function()
		return self:_rows()
	end)
	Ui.menuButton(5, "🏰", "Clan", function()
		if not self._clan and not window.IsOpen() then
			EventBus:Emit(Events.C2S_REQUEST_TOP_CLANS)
		end
		window.Toggle()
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
