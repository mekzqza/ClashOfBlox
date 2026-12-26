--!strict
-- ถ้วยและ league ของเรา กับอันดับสูงสุดของทั้งเกม
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")
local Events = require(ReplicatedStorage.Shared.Events)
local EventBus = require(ReplicatedStorage.SystemsShared.EventBus)
local RaidConfig = require(ReplicatedStorage.Shared.RaidConfig)
local Ui = require(ReplicatedStorage.Utils.Ui)

local RankingVisualize = {}
RankingVisualize.__index = RankingVisualize
function RankingVisualize.new()
	local self = setmetatable({}, RankingVisualize)
	self._PlayerDataController = nil
	self._entries = {} :: { { UserId: number, Name: string, Trophies: number } }
	return self
end

function RankingVisualize:SetDependencies(locator)
	self._PlayerDataController = locator:Get("PlayerDataController")
end

function RankingVisualize:_leagueRow(): Ui.Row
	local trophies = self._PlayerDataController:Get("Trophies") or 0
	local league, nextLeague = RaidConfig.League(trophies)
	local row: Ui.Row = {
		Picture = { Icon = "trophies" },
		Title = `{league.Name} league`,
		Text = `Every star in a raid gives {Ui.number(league.StarBonus)} Crystals and Aethers.`
			.. (if nextLeague then ` In the {nextLeague.Name} league: {Ui.number(nextLeague.StarBonus)}.` else ""),
	}
	if nextLeague then
		row.Bar = {
			Part = (trophies - league.Trophies) / (nextLeague.Trophies - league.Trophies),
			Text = `{Ui.number(trophies)} of {Ui.number(nextLeague.Trophies)} trophies for {nextLeague.Name}`,
			Color = Ui.COLORS.Orange,
		}
	else
		row.Amounts = { { Icon = "trophies", Text = Ui.number(trophies) } }
	end
	return row
end

function RankingVisualize:_rows(): { Ui.Row }
	local rows: { Ui.Row } = { self:_leagueRow(), { Title = "Top players", IsTitle = true } }
	for rank, entry in self._entries do
		table.insert(rows, {
			IsSmall = true,
			Picture = Ui.face(entry.UserId),
			Title = `{rank}. {entry.Name}`,
			Amounts = { { Icon = "trophies", Text = Ui.number(entry.Trophies) } },
			Color = if entry.UserId == Players.LocalPlayer.UserId then Ui.COLORS.Mine else nil,
		})
	end
	return rows
end

function RankingVisualize:Start()
	local window = Ui.window("Ranking", function()
		return self:_rows()
	end)
	EventBus:On(Events.S2C_LEADERBOARD, function(data)
		self._entries = data.Entries
		Ui.refresh()
	end)
	Ui.statButton(1, function()
		return {
			Amounts = { { Icon = "trophies", Text = Ui.number(self._PlayerDataController:Get("Trophies") or 0) } },
			Color = Ui.COLORS.Beige,
			OnClick = function()
				EventBus:Emit(Events.C2S_REQUEST_LEADERBOARD)
				window.Toggle()
			end,
		}
	end)
end

return RankingVisualize.new()
