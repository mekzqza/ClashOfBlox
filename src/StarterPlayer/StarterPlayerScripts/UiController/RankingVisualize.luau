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

function RankingVisualize:_rows(): { Ui.Row }
	local trophies = self._PlayerDataController:Get("Trophies") or 0
	local league, nextLeague = RaidConfig.League(trophies)
	local rows: { Ui.Row } = {
		{ Text = `{league.Name} league, {Ui.number(trophies)} trophies`, IsTitle = true },
		{
			Text = `Every star in a raid gives {Ui.number(league.StarBonus)} Crystals and Aethers` .. (if nextLeague
				then `\n{nextLeague.Name} league at {Ui.number(nextLeague.Trophies)} trophies: {Ui.number(
					nextLeague.StarBonus
				)} per star`
				else ""),
		},
		{ Text = "Top players", IsTitle = true },
	}
	for rank, entry in self._entries do
		table.insert(rows, {
			Text = `{rank}. {entry.Name}: {Ui.number(entry.Trophies)}`,
			IsTitle = entry.UserId == Players.LocalPlayer.UserId,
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
	Ui.menuButton(3, function()
		return `{Ui.number(self._PlayerDataController:Get("Trophies") or 0)} trophies`
	end, function()
		EventBus:Emit(Events.C2S_REQUEST_LEADERBOARD)
		window.Toggle()
	end)
end

return RankingVisualize.new()
