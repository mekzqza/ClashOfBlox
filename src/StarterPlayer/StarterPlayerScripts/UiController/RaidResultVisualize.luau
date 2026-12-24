--!strict
-- หน้าสรุปหลังจบ raid: ดาว, % ที่ทำลาย, จบเพราะอะไร, ได้อะไรกลับมา
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Events = require(ReplicatedStorage.Shared.Events)
local EventBus = require(ReplicatedStorage.SystemsShared.EventBus)
local RaidConfig = require(ReplicatedStorage.Shared.RaidConfig)
local Simulation = require(ReplicatedStorage.Shared.Simulation)
local Ui = require(ReplicatedStorage.Utils.Ui)

local MAX_STARS = 3
local REASON_TEXT: { [string]: string } = {
	AllDestroyed = "Base destroyed",
	NoTroops = "All troops defeated",
	TimeUp = "Time's up",
	GiveUp = "You gave up",
}

local RaidResultVisualize = {}
RaidResultVisualize.__index = RaidResultVisualize
function RaidResultVisualize.new()
	local self = setmetatable({}, RaidResultVisualize)
	self._PlayerDataController = nil
	self._target = nil :: RaidConfig.Target?
	self._result = nil :: Simulation.Result?
	self._wasBeginner = false -- ตอนเริ่ม raid นี้
	return self
end

function RaidResultVisualize:SetDependencies(locator)
	self._PlayerDataController = locator:Get("PlayerDataController")
end

-- แค่แสดงผล ของจริง server เป็นคนจ่าย
function RaidResultVisualize:_rows(close: () -> ()): { Ui.Row }
	local result: Simulation.Result? = self._result
	if not result then
		return {}
	end
	local stars = string.rep("★", result.Stars) .. string.rep("☆", MAX_STARS - result.Stars)
	local rows: { Ui.Row } = {
		{ Text = `{if result.Stars > 0 then "Victory" else "Defeat"}  {stars}`, IsTitle = true },
		{ Text = `{result.DestroyedPercent}% destroyed. {REASON_TEXT[result.Reason]}.` },
	}
	local target: RaidConfig.Target? = self._target
	if target and target.War then
		table.insert(rows, { Text = `War attack: {result.Stars} stars for {target.War.ClanId}` })
	elseif target then
		local reward = RaidConfig.Reward(target, result)
		local bonus = target.StarBonus * result.Stars
		table.insert(rows, {
			Picture = { Icon = "💰" },
			Text = `Stolen: {Ui.number(reward.Stolen.Crystals)} Crystals, {Ui.number(reward.Stolen.Aethers)} Aethers`,
		})
		if bonus > 0 then
			table.insert(rows, {
				Picture = { Icon = "⭐" },
				Text = `Star bonus: {Ui.number(bonus)} Crystals, {Ui.number(bonus)} Aethers`,
			})
		end
		if target.UserId ~= RaidConfig.COMPUTER then
			table.insert(rows, {
				Picture = { Icon = "🏆" },
				Text = `{if reward.Trophies > 0 then "+" else ""}{reward.Trophies} trophies`,
			})
		end
	end
	if self._wasBeginner and not RaidConfig.IsBeginner(self._PlayerDataController:Get("Raids")) then
		table.insert(rows, {
			Picture = { Icon = "⚔️" },
			Text = "From now on you raid real players,\nand they can raid you.",
		})
	end
	table.insert(rows, { Buttons = { { Text = "Return Home", OnClick = close } } })
	return rows
end

function RaidResultVisualize:Start()
	local window: Ui.Window
	window = Ui.window("Raid result", function()
		return self:_rows(function()
			window.Close()
		end)
	end)

	EventBus:On(Events.LOCAL_RAID_FOUND, function(data)
		self._target = data.Target
		self._wasBeginner = RaidConfig.IsBeginner(self._PlayerDataController:Get("Raids"))
	end)
	-- result = nil เมื่อยอมแพ้ก่อนวางทหารตัวแรก → กลับบ้านเฉย ๆ
	EventBus:On(Events.LOCAL_RAID_ENDED, function(result: Simulation.Result?)
		self._result = result
		if result then
			window.Open()
		end
	end)
end

return RaidResultVisualize.new()
