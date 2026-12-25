--!strict
-- ใครมาตีฐานเราบ้าง และโล่เหลือเท่าไหร่; มีรายการใหม่ระหว่างที่อยู่บ้าน = เปิดให้ดูเลย
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Army = require(ReplicatedStorage.Shared.Army)
local Events = require(ReplicatedStorage.Shared.Events)
local RaidConfig = require(ReplicatedStorage.Shared.RaidConfig)
local Simulation = require(ReplicatedStorage.Shared.Simulation)
local EventBus = require(ReplicatedStorage.SystemsShared.EventBus)
local Ui = require(ReplicatedStorage.Utils.Ui)

local RaidLogVisualize = {}
RaidLogVisualize.__index = RaidLogVisualize
function RaidLogVisualize.new()
	local self = setmetatable({}, RaidLogVisualize)
	self._PlayerDataController = nil
	self._ModeController = nil
	self._newestSeen = nil :: number? -- Time ของรายการล่าสุดที่รู้จัก; nil = เซฟยังไม่มา
	self._unseen = 0
	return self
end

function RaidLogVisualize:SetDependencies(locator)
	self._PlayerDataController = locator:Get("PlayerDataController")
	self._ModeController = locator:Get("ModeController")
end

-- มือใหม่ยังไม่มีใครตีได้ และวินาทีที่โล่เหลือ (ติดลบ = ไม่มีโล่)
function RaidLogVisualize:_safety(): (boolean, number)
	local shieldUntil: number = self._PlayerDataController:Get("ShieldUntil") or 0
	return RaidConfig.IsBeginner(self._PlayerDataController:Get("Raids")), shieldUntil - workspace:GetServerTimeNow()
end

function RaidLogVisualize:_shieldRow(): Ui.Row
	local isBeginner, left = self:_safety()
	local row: Ui.Row = {
		IsFixed = true,
		Picture = { Icon = "Shield" },
		Title = "No shield",
		Text = "Other players can raid you. You get a shield after losing a raid.",
	}
	if isBeginner then
		row.Title = "You're new here, so nobody can raid you yet"
		row.Text =
			`That starts after {RaidConfig.BEGINNER_RAIDS} raids. You've finished {self._PlayerDataController:Get(
				"Raids"
			) or 0}.`
	elseif left > 0 then
		row.Title = `Shield: {Ui.time(left)}`
		row.Text = "Nobody can raid you now. Raiding another player ends it."
	end
	return row
end

function RaidLogVisualize:_entryRow(entry: any): Ui.Row
	local amounts: { Ui.Amount } = {
		{ Icon = "Star", Text = `{entry.Stars}/3, {entry.Percent}%` },
		{ Icon = "trophies", Text = `{if entry.Trophies > 0 then "+" else ""}{entry.Trophies}` },
	}
	for _, resource in { "Crystals", "Aethers" } do
		if entry.Stolen[resource] > 0 then
			table.insert(amounts, { Icon = resource, Text = `-{Ui.number(entry.Stolen[resource])}` })
		end
	end
	return {
		Color = if entry.Stars > 0 then Ui.COLORS.Lost else Ui.COLORS.Won,
		Picture = Ui.face(entry.UserId or RaidConfig.COMPUTER),
		Title = entry.Name,
		Text = `{if entry.Stars > 0 then "Won against you" else "You held them off"}, {Ui.time(
			workspace:GetServerTimeNow() - entry.Time
		)} ago`,
		Amounts = amounts,
		Buttons = {
			{
				Text = "Replay",
				Color = Ui.COLORS.Blue,
				-- กติกาเปลี่ยนไปแล้ว เล่นซ้ำจะไม่เหมือนเดิม
				WhyNot = if entry.Version ~= Simulation.VERSION then "This replay is too old" else nil,
				OnClick = function()
					EventBus:Emit(Events.C2S_RAID_LOG_ACTION, { Id = entry.Id, Action = "Replay" })
				end,
			},
			{
				Text = "Revenge",
				Color = Ui.COLORS.Orange,
				WhyNot = if entry.IsAvenged then "You already took revenge" else self:_whyNoRaid(),
				OnClick = function()
					EventBus:Emit(Events.C2S_RAID_LOG_ACTION, { Id = entry.Id, Action = "Revenge" })
				end,
			},
		},
	}
end

function RaidLogVisualize:_whyNoRaid(): string?
	local troops = self._PlayerDataController:Get("Troops") or {} :: any
	local hasTroops = next(Army.CountReady(troops, workspace:GetServerTimeNow())) ~= nil
	return if hasTroops then nil else "Train some troops first"
end

function RaidLogVisualize:_rows(): { Ui.Row }
	local rows: { Ui.Row } = { self:_shieldRow() }
	for _, entry in self._PlayerDataController:Get("RaidLog") or {} :: any do
		table.insert(rows, self:_entryRow(entry))
	end
	if #rows == 1 then
		table.insert(rows, { Text = "Nobody has raided you yet." })
	end
	return rows
end

function RaidLogVisualize:Start()
	local window = Ui.window("Raid log", function()
		self._unseen = 0
		return self:_rows()
	end)
	Ui.menuButton("Raid log", function()
		return "Raid log", self._unseen
	end, window.Toggle)
	Ui.statButton(3, function()
		local isBeginner, left = self:_safety()
		return {
			Amounts = {
				{ Icon = "Shield", Text = if isBeginner then "Safe" elseif left > 0 then Ui.time(left) else "None" },
			},
			Color = Ui.COLORS.Frame,
			OnClick = window.Toggle,
		}
	end)

	EventBus:On(Events.LOCAL_DATA_CHANGED, function(change)
		if change.Key ~= "RaidLog" then
			return
		end
		local newest = if change.Value[1] then change.Value[1].Time else 0
		local isNew = self._newestSeen ~= nil and newest > 0
		self._newestSeen = newest
		if isNew then
			self._unseen += 1
			if self._ModeController:GetMode() == "OwnHome" then
				window.Open()
			end
		end
	end)
end

return RaidLogVisualize.new()
