--!strict
-- แถบบนจอระหว่าง raid: คู่ต่อสู้ สิ่งที่เดิมพัน ปุ่มเปลี่ยนคู่ แล้วเป็นเวลากับดาวเมื่อเริ่มสู้
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Events = require(ReplicatedStorage.Shared.Events)
local EventBus = require(ReplicatedStorage.SystemsShared.EventBus)
local RaidConfig = require(ReplicatedStorage.Shared.RaidConfig)
local Simulation = require(ReplicatedStorage.Shared.Simulation)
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

	local raid = battle:GetRaid()
	if not raid then
		return { Text = "Looking for an opponent..." }
	end
	local target: RaidConfig.Target = raid.Target -- nil เฉพาะตอนดูย้อนหลัง ซึ่งจบที่ if แรก
	local result: Simulation.Result? = battle:GetResult()
	if result and raid.Replay then
		return {
			Text = `Replay: {result.Stars}/3 stars, {result.DestroyedPercent}% destroyed`,
			Buttons = {
				{
					Text = "Leave",
					OnClick = function()
						battle:GiveUp()
					end,
				},
			},
		}
	end
	if result then
		local text =
			`{Ui.time(battle:GetSecondsLeft())} left, {result.Stars}/3 stars, {result.DestroyedPercent}% destroyed`
		if not target.War then
			local stolen = RaidConfig.Sum(target.Loot, result.Destroyed)
			text ..= `\nStolen: {Ui.number(stolen.Crystals)} Crystals, {Ui.number(stolen.Aethers)} Aethers`
		end
		return { Text = text }
	end
	if target.War then
		return {
			Text = `War attack on {target.Name}, level {target.Level}\nWin stars for {target.War.ClanId}!`,
			Buttons = {
				{
					Text = "Leave",
					OnClick = function()
						battle:GiveUp()
					end,
				},
			},
		}
	end
	local loot = RaidConfig.Sum(target.Loot)
	local name = `{target.Name}, level {target.Level}`
	local stake = "Made by the computer: no trophies to win or lose"
	if target.UserId ~= RaidConfig.COMPUTER then
		name ..= `, {Ui.number(target.Trophies)} trophies`
		stake = `3 stars: +{target.Win} trophies. No stars: -{target.Lose}`
	end
	return {
		Text = `{name}\nTo steal: {Ui.number(loot.Crystals)} Crystals, {Ui.number(loot.Aethers)} Aethers\n{stake}`,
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

-- ปุ่ม raid จาก Studio ไม่มีรูป จึงซ่อนไว้ (รวมกรอบที่หุ้ม) แล้ววาดเอง; ลบ Test_Raid ใน Studio ได้
local function hideStudioButton()
	local input = Players.LocalPlayer:WaitForChild("PlayerGui"):WaitForChild("MainInPut")
	local box: Instance? = input:FindFirstChild("Test_Raid", true)
	while box and box.Parent and box.Parent ~= input and not box.Parent:FindFirstChild("BuildingShop", true) do
		box = box.Parent
	end
	if box and box:IsA("GuiObject") then
		box.Visible = false
	end
end

function RaidHudVisualize:Start()
	hideStudioButton()
	Ui.mainButton("RaidButton", "⚔️", "Raid", function()
		EventBus:Emit(Events.LOCAL_TOGGLE_UI, "Test_Raid")
	end)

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
