--!strict
-- หน้าต่างของขวัญรายวัน: การ์ดเจ็ดวัน กับปุ่มรับของวันนี้
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local DailyConfig = require(ReplicatedStorage.Shared.DailyConfig)
local Events = require(ReplicatedStorage.Shared.Events)
local EventBus = require(ReplicatedStorage.SystemsShared.EventBus)
local Sounds = require(ReplicatedStorage.Utils.Sounds)
local Ui = require(ReplicatedStorage.Utils.Ui)

local WIDTH = 920 -- เจ็ดใบในแถวเดียว

local DailyVisualize = {}
DailyVisualize.__index = DailyVisualize
function DailyVisualize.new()
	local self = setmetatable({}, DailyVisualize)
	self._PlayerDataController = nil
	self._claimed = nil :: number?
	return self
end

function DailyVisualize:SetDependencies(locator)
	self._PlayerDataController = locator:Get("PlayerDataController")
end

local function collect()
	EventBus:Emit(Events.C2S_COLLECT_DAILY)
end

local function describe(reward: DailyConfig.Reward): string
	return `{reward.Amount} {reward.Resource}`
end

function DailyVisualize:_isReady(): boolean
	local daily: DailyConfig.Daily? = self._PlayerDataController:Get("Daily")
	return daily ~= nil and DailyConfig.IsReady(daily, workspace:GetServerTimeNow())
end

function DailyVisualize:_rows(): { Ui.Row }
	local daily: DailyConfig.Daily? = self._PlayerDataController:Get("Daily")
	if not daily then
		return {}
	end
	local isReady, nextDay = self:_isReady(), DailyConfig.Next(daily)
	-- รับชิ้นสุดท้ายแล้ว: ให้เห็นครบทั้งสัปดาห์ไปจนถึงพรุ่งนี้
	local done = if nextDay == 1 and daily.Claimed > 0 and not isReady then #DailyConfig.WEEK else nextDay - 1

	local cards: { Ui.Card } = {}
	for day, reward in DailyConfig.WEEK do
		local isDone, isToday = day <= done, isReady and day == nextDay
		table.insert(cards, {
			Name = `Day{day}`,
			Title = `Day {day}`,
			Picture = { Icon = reward.Resource },
			Color = if day == #DailyConfig.WEEK then Ui.COLORS.Orange else Ui.COLORS.Blue,
			Amounts = { { Text = `+{reward.Amount}` } },
			Icon = if isDone then "Yes" else nil,
			IsOff = isDone,
			IsPicked = isToday,
			WhyNot = if isDone
				then "You already have this one"
				elseif not isToday then `{describe(reward)}, on another day. You get one reward a day`
				else nil,
			OnClick = collect,
		})
	end
	return {
		{
			Picture = { Icon = "Daily" },
			Title = if isReady then "Your reward for today is ready!" else "Come back tomorrow for the next one",
			Text = "One reward every day. When you miss a day, you lose nothing: the next reward waits for you.",
			Amounts = if isReady
				then nil
				else { { Icon = "Time", Text = Ui.time(DailyConfig.SecondsLeft(workspace:GetServerTimeNow())) } },
		},
		{ Cards = cards },
		{
			Buttons = {
				{
					Text = "Collect",
					IsBig = true,
					Color = Ui.COLORS.Gold,
					WhyNot = if isReady then nil else "You already have today's reward",
					OnClick = collect,
				},
			},
		},
	}
end

-- เซฟที่เพิ่งโหลดมาก็มาทางนี้: ฉลองเฉพาะเมื่อเลขเพิ่มขึ้นจากที่เคยเห็น
function DailyVisualize:_celebrate(daily: DailyConfig.Daily)
	local before: number? = self._claimed
	self._claimed = daily.Claimed
	if before and daily.Claimed > before then
		local got = DailyConfig.WEEK[(daily.Claimed - 1) % #DailyConfig.WEEK + 1]
		Ui.toast(`+{describe(got)}! Tomorrow you get {describe(DailyConfig.WEEK[DailyConfig.Next(daily)])}`)
		Sounds.play("Daily")
	end
end

function DailyVisualize:Start()
	local window = Ui.window("Daily rewards", function()
		return self:_rows()
	end, nil, WIDTH)
	Ui.menuButton("Daily", function()
		return "Daily", if self:_isReady() then 1 else 0
	end, window.Toggle)
	EventBus:On(Events.LOCAL_DATA_CHANGED, function(change)
		if change.Key == "Daily" then
			self:_celebrate(change.Value)
		end
	end)
end

return DailyVisualize.new()
