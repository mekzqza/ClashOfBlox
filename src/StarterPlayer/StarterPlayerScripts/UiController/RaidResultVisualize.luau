--!strict
-- หน้าสรุปหลังจบ raid: ดาว, % ที่ทำลาย, จบเพราะอะไร, ได้อะไรกลับมา
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Events = require(ReplicatedStorage.Shared.Events)
local EventBus = require(ReplicatedStorage.SystemsShared.EventBus)
local ItemConfig = require(ReplicatedStorage.Shared.ItemConfig)
local RaidConfig = require(ReplicatedStorage.Shared.RaidConfig)
local Simulation = require(ReplicatedStorage.Shared.Simulation)
local Sounds = require(ReplicatedStorage.Utils.Sounds)
local Ui = require(ReplicatedStorage.Utils.Ui)

local STAR_DELAY = 0.35

local REASON_TEXT: { [string]: string } = {
	AllDestroyed = "Base destroyed!",
	NoTroops = "All troops defeated.",
	TimeUp = "Time's up.",
	GiveUp = "You ended the battle.",
}

local RaidResultVisualize = {}
RaidResultVisualize.__index = RaidResultVisualize
function RaidResultVisualize.new()
	local self = setmetatable({}, RaidResultVisualize)
	self._PlayerDataController = nil
	self._target = nil :: RaidConfig.Target?
	self._result = nil :: Simulation.Result?
	self._stars = 0 -- ดาวที่โชว์ไปแล้ว: ขึ้นทีละดวง
	self._wasBeginner = false -- ตอนเริ่ม raid นี้
	self._itemLevel = 0 -- level ของไอเทมที่จะเจอ ตอนเริ่ม raid นี้; 0 = ยังไม่มี
	return self
end

function RaidResultVisualize:SetDependencies(locator)
	self._PlayerDataController = locator:Get("PlayerDataController")
end

local function bagRow(title: string, crystals: number, aethers: number, moonstones: number?): Ui.Row
	local amounts: { Ui.Amount } = {
		{ Icon = "Crystals", Text = `+{Ui.number(crystals)}` },
		{ Icon = "Aethers", Text = `+{Ui.number(aethers)}` },
	}
	if moonstones then
		table.insert(amounts, { Icon = "Moonstones", Text = `+{moonstones}` })
	end
	return { IsSmall = true, Title = title, Amounts = amounts }
end

-- ของที่เจอ: ชิ้นใหม่ หรือชิ้นเดิมที่ขึ้น level (เซฟอัปเดตไปแล้วหรือยังก็ได้ จึงจำ level ตอนเริ่มไว้)
function RaidResultVisualize:_foundRow(name: string): Ui.Row
	local level: number = self._itemLevel
	return {
		Color = Ui.COLORS.Mine,
		IsSmall = true,
		Title = if level == 0 then "You found" else "You found another",
		Amounts = {
			{ Icon = name, Text = ItemConfig.Display(name) .. (if level == 0 then "" else `, now level {level + 1}`) },
		},
	}
end

-- แค่แสดงผล ของจริง server เป็นคนจ่าย
function RaidResultVisualize:_rows(): { Ui.Row }
	local result: Simulation.Result? = self._result
	if not result then
		return {}
	end
	local summary: Ui.Row = {
		Stars = self._stars,
		Title = `{result.DestroyedPercent}% destroyed`,
		Text = REASON_TEXT[result.Reason],
	}
	local rows: { Ui.Row } = { summary }
	local target: RaidConfig.Target? = self._target
	if target and target.War then
		summary.Text = `{REASON_TEXT[result.Reason]} War attack for {target.War.ClanId}.`
	elseif target then
		local reward = RaidConfig.Reward(target, result)
		local bonus = target.StarBonus * result.Stars
		if target.UserId ~= RaidConfig.COMPUTER then
			table.insert(rows, {
				IsSmall = true,
				Title = "Trophies",
				Amounts = {
					{ Icon = "trophies", Text = `{if reward.Trophies > 0 then "+" else ""}{reward.Trophies}` },
				},
			})
		end
		table.insert(rows, bagRow("Stolen", reward.Stolen.Crystals, reward.Stolen.Aethers))
		if bonus > 0 then
			table.insert(rows, bagRow("Star bonus", bonus, bonus, reward.Moonstones))
		end
		if reward.Item then
			table.insert(rows, self:_foundRow(reward.Item))
		end
	end
	if self._wasBeginner and not RaidConfig.IsBeginner(self._PlayerDataController:Get("Raids")) then
		summary.Text = "From now on you raid real players, and they can raid you."
	end
	table.insert(rows, { Buttons = { { Text = "Return home", OnClick = Ui.closeWindow } } })
	return rows
end

function RaidResultVisualize:Start()
	local window = Ui.window("Raid result", function()
		return self:_rows()
	end, function()
		local result: Simulation.Result? = self._result
		return if result and result.Stars > 0 then "Victory" else "Defeat"
	end)

	EventBus:On(Events.LOCAL_RAID_FOUND, function(data)
		self._target = data.Target
		self._wasBeginner = RaidConfig.IsBeginner(self._PlayerDataController:Get("Raids"))
		local items: any = self._PlayerDataController:Get("Items") or {}
		local owned = if data.Target and data.Target.Item then items[data.Target.Item] else nil
		self._itemLevel = if owned then owned.Level else 0
	end)
	-- result = nil เมื่อยอมแพ้ก่อนวางทหารตัวแรก → กลับบ้านเฉย ๆ
	EventBus:On(Events.LOCAL_RAID_ENDED, function(result: Simulation.Result?)
		self._result, self._stars = result, 0
		if not result then
			return
		end
		window.Open()
		for count = 1, result.Stars do
			task.wait(STAR_DELAY)
			if self._result ~= result or not window.IsOpen() then
				return
			end
			self._stars = count
			window.Refresh()
		end
		local target: RaidConfig.Target? = self._target
		if target and not target.War and RaidConfig.Reward(target, result).Item then
			task.wait(STAR_DELAY)
			if self._result == result and window.IsOpen() then
				Sounds.play("ItemFound")
			end
		end
	end)
end

return RaidResultVisualize.new()
