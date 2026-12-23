--!strict
-- แถบบนจอระหว่าง raid: คู่ต่อสู้ สิ่งที่เดิมพัน ปุ่มเปลี่ยนคู่ แล้วเป็นเวลากับดาวเมื่อเริ่มสู้
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Events = require(ReplicatedStorage.Shared.Events)
local EventBus = require(ReplicatedStorage.SystemsShared.EventBus)
local RaidConfig = require(ReplicatedStorage.Shared.RaidConfig)
local Ui = require(ReplicatedStorage.Utils.Ui)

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

-- nil = ไม่ได้อยู่ใน raid
function RaidHudVisualize:_row(): Ui.Row?
	local battle = self._BattleController
	if not battle:IsAway() then
		return nil
	end

	local progress = battle:GetProgress()
	if progress then
		return {
			Text = `{Ui.time(progress.SecondsLeft)} left, {progress.Stars}/3 stars, {progress.DestroyedPercent}% destroyed`,
		}
	end
	local raid = battle:GetRaid()
	if not raid then
		return { Text = "Looking for an opponent..." }
	end
	local target: RaidConfig.Target? = raid.Target
	if not target then
		return { Text = "Practice raid on your own base.\nNothing to win, nothing to lose." }
	end
	local best = RaidConfig.Reward(target, 3)
	return {
		Text = `{target.Name}, level {target.Level}, {Ui.number(target.Trophies)} trophies`
			.. `\n3 stars: +{Ui.number(best.Loot.Crystals)} Crystals, +{Ui.number(best.Loot.Aethers)} Aethers, +{best.Trophies} trophies`
			.. `\nNo stars: -{target.Lose} trophies`,
		Buttons = {
			{
				Text = "Next",
				OnClick = function()
					battle:Next()
				end,
			},
		},
	}
end

function RaidHudVisualize:Start()
	local bar = Ui.bar("RaidHud", function()
		return self:_row()
	end)
	bar.AnchorPoint = Vector2.new(0.5, 0)
	bar.Position = UDim2.new(0.5, 0, 0, 8)

	-- ไม่รอรอบวาดทุกวินาที: เปลี่ยนทันทีที่ออกจากบ้าน เจอฐาน หรือจบ
	for _, event in
		{
			Events.LOCAL_MODE_CHANGED,
			Events.C2S_REQUEST_FINDING_RAID,
			Events.LOCAL_RAID_FOUND,
			Events.LOCAL_DEPLOY_UNIT,
		}
	do
		EventBus:On(event, function()
			task.defer(Ui.refresh)
		end)
	end
end

return RaidHudVisualize.new()
