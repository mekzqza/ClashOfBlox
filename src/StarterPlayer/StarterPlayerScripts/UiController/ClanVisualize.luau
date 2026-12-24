--!strict
-- หน้าต่างคลัน: ยังไม่มีคลัน = หาและสร้าง, มีแล้ว = แชทกับรายชื่อสมาชิก
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")
local ClanConfig = require(ReplicatedStorage.Shared.ClanConfig)
local Events = require(ReplicatedStorage.Shared.Events)
local EventBus = require(ReplicatedStorage.SystemsShared.EventBus)
local Ui = require(ReplicatedStorage.Utils.Ui)

local PHRASES_PER_ROW = 2

local ClanVisualize = {}
ClanVisualize.__index = ClanVisualize
function ClanVisualize.new()
	local self = setmetatable({}, ClanVisualize)
	self._clan = nil :: ClanConfig.Clan?
	self._entries = {} :: { { Name: string, Members: number, Trophies: number } }
	self._tab = "Chat"
	return self
end

local function ask(action: string, fields: { Text: string?, UserId: number?, Number: number? }?): () -> ()
	return function()
		local message: any = table.clone(fields or {})
		message.Action = action
		EventBus:Emit(Events.C2S_CLAN_ACTION, message)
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

function ClanVisualize:_chatRows(clan: ClanConfig.Clan): { Ui.Row }
	local rows: { Ui.Row } = {}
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
			Text = `{rank}. {member.Name}\n{member.Role}, {Ui.number(member.Trophies)} trophies`,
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

	local tabs: { Ui.Button } = {}
	for _, tab in { "Chat", "Members" } do
		table.insert(tabs, {
			Text = tab,
			Enabled = self._tab ~= tab,
			OnClick = function()
				self._tab = tab
				Ui.refresh()
			end,
		})
	end
	local rows: { Ui.Row } = {
		{ Text = `{clan.Id}\n{Ui.number(ClanConfig.Trophies(clan))} trophies`, IsTitle = true, Buttons = tabs },
	}
	local content: { Ui.Row } = if self._tab == "Members" then self:_memberRows(clan, me) else self:_chatRows(clan)
	return table.move(content, 1, #content, #rows + 1, rows)
end

function ClanVisualize:Start()
	local window = Ui.window("Clan", function()
		return self:_rows()
	end)
	Ui.menuButton(5, "Clan", function()
		if not self._clan and not window.IsOpen() then
			EventBus:Emit(Events.C2S_REQUEST_TOP_CLANS)
		end
		window.Toggle()
	end)

	EventBus:On(Events.S2C_CLAN, function(data)
		self._clan = data.Clan
		Ui.refresh()
	end)
	EventBus:On(Events.S2C_CLAN_LIST, function(data)
		self._entries = data.Entries
		Ui.refresh()
	end)
end

return ClanVisualize.new()
