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

function RaidLogVisualize:_rows(): { Ui.Row }
	local now = workspace:GetServerTimeNow()
	local shieldUntil: number = self._PlayerDataController:Get("ShieldUntil") or 0
	local shieldLeft = shieldUntil - now
	local raids: number = self._PlayerDataController:Get("Raids") or 0
	local status = "No shield. You get one after losing a raid."
	if RaidConfig.IsBeginner(raids) then
		status =
			`You're new here, so nobody can raid you yet.\nThat starts after {RaidConfig.BEGINNER_RAIDS} raids. You've finished {raids}.`
	elseif shieldLeft > 0 then
		status = `Shield: nobody can raid you for {Ui.time(shieldLeft)}.\nRaiding another player ends it.`
	end
	local rows: { Ui.Row } = { { Text = status } }
	local log = self._PlayerDataController:Get("RaidLog") or {} :: any
	for _, entry in log do
		local isWon = entry.Stars > 0
		table.insert(rows, {
			Text = `{entry.Name} raided you {Ui.time(now - entry.Time)} ago: {entry.Stars} stars, {entry.Percent}%`
				.. `\n{if isWon then "Lost" else "You held! Lost"} {Ui.number(entry.Stolen.Crystals)} Crystals, {Ui.number(
					entry.Stolen.Aethers
				)} Aethers, {if entry.Trophies > 0 then "+" else ""}{entry.Trophies} trophies`,
			Buttons = {
				{
					Text = "Replay",
					Enabled = entry.Version == Simulation.VERSION, -- กติกาเปลี่ยนไปแล้ว เล่นซ้ำจะไม่เหมือนเดิม
					OnClick = function()
						EventBus:Emit(Events.C2S_RAID_LOG_ACTION, { Id = entry.Id, Action = "Replay" })
					end,
				},
				{
					Text = "Revenge",
					Enabled = not entry.IsAvenged,
					OnClick = function()
						self:_revenge(entry.Id)
					end,
				},
			},
		})
	end
	if #log == 0 then
		table.insert(rows, { Text = "Nobody has raided you yet." })
	end
	return rows
end

function RaidLogVisualize:_revenge(id: string)
	local troops = self._PlayerDataController:Get("Troops") or {} :: any
	if not next(Army.CountReady(troops, workspace:GetServerTimeNow())) then
		Ui.toast("Train some troops first")
		return
	end
	EventBus:Emit(Events.C2S_RAID_LOG_ACTION, { Id = id, Action = "Revenge" })
end

function RaidLogVisualize:Start()
	local window = Ui.window("Raid log", function()
		self._unseen = 0
		return self:_rows()
	end)
	Ui.menuButton(4, "📜", function()
		return if self._unseen > 0 then `Raid log ({self._unseen})` else "Raid log"
	end, window.Toggle)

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
