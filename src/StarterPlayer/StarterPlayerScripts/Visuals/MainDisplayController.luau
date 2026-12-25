--!strict
-- ขอบบนของจอตอนอยู่บ้าน: ชื่อ level ช่าง และเงิน (ถ้วยอยู่ใน RankingVisualize, โล่อยู่ใน RaidLogVisualize)
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")
local StarterGui = game:GetService("StarterGui")
local BaseStats = require(ReplicatedStorage.Shared.BaseStats)
local PlayerLevel = require(ReplicatedStorage.Shared.PlayerLevel)
local Events = require(ReplicatedStorage.Shared.Events)
local EventBus = require(ReplicatedStorage.SystemsShared.EventBus)
local Ui = require(ReplicatedStorage.Utils.Ui)

local COLORS = Ui.COLORS
local BAR = Vector2.new(140, 30)

-- หน้าจอที่เคยวาดใน Studio ตอนนี้วาดด้วยโค้ดหมดแล้ว; ตัวจริงยังอยู่ใน StarterGui ลบแค่ชุดที่ก๊อปมาให้ผู้เล่น
local OLD_SCREENS = { "MainDisPlay", "MainInPut", "Shop", "RaidScreen", "BuildingData", "PlaceBillderboards" }

local MainDisplayController = {}
MainDisplayController.__index = MainDisplayController
function MainDisplayController.new()
	local self = setmetatable({}, MainDisplayController)
	self._PlayerDataController = nil
	self._ModeController = nil
	return self
end

function MainDisplayController:SetDependencies(locator)
	self._PlayerDataController = locator:Get("PlayerDataController")
	self._ModeController = locator:Get("ModeController")
end

-- Roblox ก๊อปชุดใหม่ให้ทุกครั้งที่ตัวละครเกิด; ซ่อนไว้เฉยๆ ไม่พอ ปุ่มข้างในชื่อซ้ำกับปุ่มใหม่ที่บทเรียนต้องหา
local function removeOldScreens()
	local gui = Players.LocalPlayer:WaitForChild("PlayerGui")
	local function remove(screen: Instance)
		if screen:IsA("LayerCollector") and screen.ResetOnSpawn and table.find(OLD_SCREENS, screen.Name) then
			screen:Destroy()
		end
	end
	for _, screen in gui:GetChildren() do
		remove(screen)
	end
	gui.ChildAdded:Connect(function(screen: Instance)
		task.defer(remove, screen) -- ทำลายของที่กำลังถูกใส่เข้ามาพอดีไม่ได้
	end)
end

-- หน้าต่างแชทของ Roblox เปิดมาทับชื่อกับ level: เริ่มแบบปิดไว้ ผู้เล่นเปิดเองได้จากไอคอนแชทขอบบน
local function closeChat()
	for _ = 1, 10 do
		if pcall(StarterGui.SetCore, StarterGui, "ChatActive", false) then
			return
		end
		task.wait(1) -- สคริปต์ของ Roblox ยังโหลดไม่เสร็จ
	end
end

function MainDisplayController:_drawProfile()
	local profile: Frame = Ui.new("Frame", Ui.menu, {
		Name = "Profile",
		Position = UDim2.fromOffset(14, 6),
		Size = UDim2.fromOffset(230, 48),
		BackgroundTransparency = 1,
		Visible = false,
	})
	Ui.label(profile, {
		Name = "PlayerName",
		Position = UDim2.fromOffset(54, 1),
		Size = UDim2.new(1, -54, 0, 20),
		Text = Players.LocalPlayer.Name,
		TextSize = 20,
		TextXAlignment = Enum.TextXAlignment.Left,
	}, 2)
	local experience = Ui.meter(profile, { Position = UDim2.fromOffset(36, 24), Size = UDim2.new(1, -36, 0, 22) })
	local setLevel = Ui.levelStar(profile, 48, { ZIndex = 2 })
	Ui.onRefresh(function()
		local save: any = self._PlayerDataController:GetAll()
		if save then
			local needed = PlayerLevel.XpNeeded(save.Level)
			setLevel(save.Level)
			Ui.setMeter(experience, save.Experience / needed, `{save.Experience}/{needed} XP`, COLORS.Blue)
			profile.Visible = true
		end
	end)
end

-- แถบเงินมุมขวาบน จากขวาไปซ้าย
function MainDisplayController:_drawMoney()
	local canvas = Ui.screen("Money", 5, true)
	Ui.setShown(canvas, false)
	local bars: { [string]: { Meter: Ui.Meter, Caption: TextLabel } } = {}
	for index, resource in { "Gems", "Aethers", "Crystals" } do
		local meter = Ui.meter(canvas, {
			Name = resource,
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.new(1, -26 - (index - 1) * (BAR.X + 28), 0, 8),
			Size = UDim2.fromOffset(BAR.X, BAR.Y),
		})
		Ui.outline(meter.Frame, 2)
		meter.Label.TextSize = 18
		Ui.icon(meter.Frame, resource, 40, {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.new(1, -2, 0.5, 0),
			ZIndex = 3,
		})
		local caption = Ui.label(meter.Frame, {
			Name = "Max",
			Position = UDim2.new(0, 0, 1, 3),
			Size = UDim2.new(1, -20, 0, 14),
			TextSize = 14,
		}, 1.5)
		bars[resource] = { Meter = meter, Caption = caption }
	end

	-- ทั้งแถบ Gems กดได้ ไม่ใช่แค่ปุ่ม +
	local gems = bars.Gems.Meter.Frame
	local area = Ui.new("TextButton", gems, { Name = "BuyGems", Size = UDim2.fromScale(1, 1), Text = "", ZIndex = 4 })
	area.BackgroundTransparency = 1
	local plus, face = Ui.button(gems, COLORS.Green, 8, {
		Name = "Plus",
		Position = UDim2.fromOffset(-8, -3),
		Size = UDim2.fromOffset(34, 37),
		ZIndex = 5,
	})
	Ui.label(face, { Size = UDim2.fromScale(1, 1), Text = "+", TextSize = 28 }, 2)
	for _, button in { area, plus } do
		button.Activated:Connect(function()
			EventBus:Emit(Events.LOCAL_TOGGLE_UI, "Gems")
		end)
	end

	Ui.onRefresh(function()
		local save: any = self._PlayerDataController:GetAll()
		if not save then
			return
		end
		local storage = BaseStats.Storage(save.PlayerBuildings)
		for resource, bar in bars do
			local amount, max = save[resource], storage[resource]
			-- Gems ไม่มีคลัง: ไม่มีแถบ ไม่มีเพดาน
			Ui.setMeter(bar.Meter, if max then amount / math.max(max, 1) else 0, Ui.number(amount), COLORS[resource])
			bar.Caption.Text = if max then `Max: {Ui.number(max)}` else ""
		end
		local isHome = self._ModeController:GetMode() == "OwnHome"
		Ui.setShown(canvas, isHome)
		Ui.setShown(Ui.menu, isHome)
	end)
end

-- ก่อน Start ของทุกตัว: จอเก่าจะได้ไม่โผล่ให้เห็นแวบหนึ่ง
function MainDisplayController:Init()
	removeOldScreens()
end

function MainDisplayController:Start()
	-- รายชื่อผู้เล่นของ Roblox อยู่มุมเดียวกับแถบเงิน; อันดับมีหน้าต่างของตัวเองแล้ว
	StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.PlayerList, false)
	task.spawn(closeChat)

	self:_drawProfile()
	self:_drawMoney()
	Ui.statButton(2, function()
		local buildings = self._PlayerDataController:Get("PlayerBuildings") or {} :: any
		local builders = BaseStats.Builders(buildings)
		local free = math.max(0, builders - BaseStats.BusyBuilders(buildings))
		return {
			Amounts = { { Icon = "Builders", Text = `{free}/{builders}` } },
			Color = COLORS.Beige,
			OnClick = function()
				Ui.toast(`{free} of your {builders} builders are free. Every Artificer Hut gives you one more.`)
			end,
		}
	end)
end

return MainDisplayController.new()
