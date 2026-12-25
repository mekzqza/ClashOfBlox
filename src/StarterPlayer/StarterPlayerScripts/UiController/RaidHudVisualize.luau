--!strict
-- หน้าจอระหว่าง raid: คู่ต่อสู้กับสิ่งที่เดิมพัน ปุ่มเปลี่ยนคู่และปุ่มเลิก แล้วเป็นเวลากับดาวเมื่อเริ่มสู้
-- (การ์ดทหารอยู่ใน InraidController)
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Events = require(ReplicatedStorage.Shared.Events)
local EventBus = require(ReplicatedStorage.SystemsShared.EventBus)
local RaidConfig = require(ReplicatedStorage.Shared.RaidConfig)
local Simulation = require(ReplicatedStorage.Shared.Simulation)
local Ui = require(ReplicatedStorage.Utils.Ui)

local COLORS = Ui.COLORS
local SIDE_BUTTON = Vector2.new(126, 56)
local LAST_SECONDS = 30 -- เวลาเป็นสีแดง

local RaidHudVisualize = {}
RaidHudVisualize.__index = RaidHudVisualize
function RaidHudVisualize.new()
	local self = setmetatable({}, RaidHudVisualize)
	self._BattleController = nil
	return self
end

function RaidHudVisualize:SetDependencies(locator)
	self._BattleController = locator:Get("BattleController")
end

local function loot(bag: RaidConfig.Bag): { Ui.Amount }
	return {
		{ Icon = "Crystals", Text = Ui.number(bag.Crystals) },
		{ Icon = "Aethers", Text = Ui.number(bag.Aethers) },
	}
end

-- การ์ดของคู่ต่อสู้; nil = ไม่ได้อยู่ใน raid หรือยังหาไม่เจอ
function RaidHudVisualize:_opponentRow(): Ui.Row?
	local battle = self._BattleController
	local raid = battle:GetRaid()
	if not battle:IsAway() or not raid then
		return nil
	end
	local result: Simulation.Result? = battle:GetResult()
	if raid.Replay then
		return { Title = "Replay", Text = "This is how the raid on your base went." }
	end
	local target: RaidConfig.Target = raid.Target
	local row: Ui.Row = { Title = target.Name, Text = `Level {target.Level}` }
	if target.War then
		row.Text = `Level {target.Level}. War attack: win stars for {target.War.ClanId}!`
	elseif result then
		row.Text = "Stolen so far:"
		row.Amounts = loot(RaidConfig.Sum(target.Loot, result.Destroyed))
	else
		local amounts = loot(RaidConfig.Sum(target.Loot))
		if target.UserId == RaidConfig.COMPUTER then
			row.Text = `Level {target.Level}, made by the computer. To steal:`
		else
			row.Text = `Level {target.Level}, {Ui.number(target.Trophies)} trophies. To steal:`
			table.insert(amounts, { Icon = "trophies", Text = `+{target.Win} or -{target.Lose}` })
		end
		row.Amounts = amounts
	end
	return row
end

-- เวลา ดาว และ % บนสุดกลางจอ; ก่อนเจอฐานเป็นข้อความกลางจอว่ากำลังหา
function RaidHudVisualize:_drawBattle()
	local battle = self._BattleController
	local canvas = Ui.screen("Battle", 6, true)
	Ui.setShown(canvas, false)
	local function panel(properties: { [string]: any }): Frame
		local frame = Ui.new("Frame", canvas, { BackgroundColor3 = COLORS.Ink, BackgroundTransparency = 0.15 })
		for key, value in properties do
			frame[key] = value
		end
		Ui.round(frame, 16)
		return frame
	end

	local searching = panel({
		Name = "Searching",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(360, 64),
	})
	Ui.label(searching, { Size = UDim2.fromScale(1, 1), Text = "Looking for an opponent...", TextSize = 24 })

	local score = panel({
		Name = "Score",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 6),
		Size = UDim2.fromOffset(210, 68),
	})
	local time = Ui.line(score)
	time.Frame.AnchorPoint = Vector2.new(0.5, 0)
	time.Frame.Position = UDim2.new(0.5, 0, 0, 5)
	local stars, setStars = Ui.stars(score, 30)
	stars.Position = UDim2.fromOffset(16, 33)
	local percent = Ui.label(score, {
		Name = "Percent",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -16, 0, 33),
		Size = UDim2.fromOffset(70, 30),
		TextSize = 24,
		TextXAlignment = Enum.TextXAlignment.Right,
	})

	Ui.onRefresh(function()
		local result: Simulation.Result? = battle:GetResult()
		Ui.setShown(canvas, battle:IsAway())
		searching.Visible = battle:GetRaid() == nil
		score.Visible = result ~= nil
		if result then
			local left = battle:GetSecondsLeft()
			Ui.drawLine(
				time,
				{ { Icon = "Time", Text = `{Ui.time(left)} left` } },
				18,
				if left <= LAST_SECONDS then COLORS.Missing else COLORS.White
			)
			setStars(result.Stars)
			percent.Text = `{result.DestroyedPercent}%`
		end
	end)
end

-- ปุ่มใหญ่สองข้างของการ์ดทหาร
function RaidHudVisualize:_drawButtons()
	local battle = self._BattleController
	local canvas = Ui.screen("RaidButtons", 6)
	Ui.setShown(canvas, false)
	local leave = Ui.createButton(canvas, {
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 14, 1, -14),
	})
	local next_ = Ui.createButton(canvas, {
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.new(1, -14, 1, -14),
	})
	Ui.onRefresh(function()
		local isAway: boolean, raid = battle:IsAway(), battle:GetRaid()
		Ui.setShown(canvas, isAway)
		if not isAway then
			return
		end
		-- ยังหาฐานไม่เจอ (raid = nil) ก็กลับบ้านได้
		local isFighting = raid ~= nil and battle:GetResult() ~= nil and not raid.Replay
		Ui.drawButton(leave, {
			Text = if isFighting then "End battle" else "Go home",
			Color = COLORS.Red,
			Sure = if isFighting then "End the battle now? You keep what you won so far." else nil,
			OnClick = function()
				battle:GiveUp()
			end,
		}, SIDE_BUTTON, 19)
		Ui.drawButton(next_, {
			Text = "Next",
			Color = COLORS.Orange,
			OnClick = function()
				battle:Next()
			end,
		}, SIDE_BUTTON, 24)
		next_.Button.Visible = raid ~= nil and not isFighting and not raid.Replay and not raid.Target.War
	end)
end

function RaidHudVisualize:Start()
	local opponent = Ui.panel("RaidHud", 300, function()
		return self:_opponentRow()
	end)
	opponent.AnchorPoint = Vector2.zero
	opponent.Position = UDim2.fromOffset(14, 8)
	self:_drawBattle()
	self:_drawButtons()

	-- ไม่รอรอบวาดทุกวินาที: เปลี่ยนทันทีที่หาคู่ใหม่ เจอฐาน หรือเริ่มสู้
	for _, event in { Events.C2S_REQUEST_FINDING_RAID, Events.LOCAL_RAID_FOUND, Events.LOCAL_DEPLOY_UNIT } do
		EventBus:On(event, Ui.refreshSoon)
	end
end

return RaidHudVisualize.new()
