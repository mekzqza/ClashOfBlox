--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")
local Player = Players.LocalPlayer
local Events = require(ReplicatedStorage.Shared.Events)
local EventBus = require(ReplicatedStorage.SystemsShared.EventBus)
local BaseStats = require(ReplicatedStorage.Shared.BaseStats)
local PlayerLevel = require(ReplicatedStorage.Shared.PlayerLevel)
local Ui = require(ReplicatedStorage.Utils.Ui)

local TOP_MARGIN = 6

local MainDisplayController = {}
MainDisplayController.__index = MainDisplayController
function MainDisplayController.new()
	local self = setmetatable({}, MainDisplayController)
	self._PlayerGui = nil
	self._MainDisPlay = nil
	self._MainFrame = nil
	self._ResourceFrame = nil
	self._ProfileContainer = nil
	self._LevelCount = nil
	self._LevelFillBar = nil
	self._BuilderHutSlotFrame = nil

	self._AethersContainer = nil
	self._GemContainer = nil
	self._CrystalsContainer = nil

	self._PlayerDataController = nil
	return self
end

function MainDisplayController:SetDependencies(locator)
	self._PlayerDataController = locator:Get("PlayerDataController")
end

-- storage = nil: ไม่มีเพดาน (Gems)
function MainDisplayController:_updateResourceDisplay(key: string, value: number, storage: number?)
	local target = self._ResourceFrame:FindFirstChild(key, true)
	local frameValue: TextLabel? = target and target:FindFirstChild("Value", true)
	if not target or not frameValue then
		warn(`[MainDisplayController] Cannot find the Value label of {key}`)
		return
	end
	frameValue.Text = Ui.number(value)
	if not storage then
		return
	end

	local fillFrame = target:FindFirstChild("Fill", true)
	if fillFrame and fillFrame:IsA("Frame") then
		fillFrame.AnchorPoint = Vector2.new(1, 0)
		fillFrame.Position = UDim2.new(1, 0, 0, 0)
		fillFrame.Size = UDim2.new(math.clamp(value / math.max(storage, 1), 0, 1), 0, 1, 0)
	end
	local maxValue: TextLabel? = target:FindFirstChild("MaxValue", true)
	if maxValue then
		maxValue.Text = `Max: {Ui.number(storage)}`
	end
end

function MainDisplayController:_setPlayerName(player: Player)
	local playerName: TextLabel = self._LevelFillBar:FindFirstChild("PlayerName", true)
	if not playerName then
		warn("[MainDisplayController] Cannot find PlayerName label in LevelFillBar")
		return
	end

	playerName.Text = player.Name
	playerName.TextColor3 = Ui.COLORS.White
	Ui.outline(playerName, 2, true)
	-- ค่าลบ = อยู่ใต้ปุ่มของ Roblox ที่ขอบบน
	local overlap = TOP_MARGIN - playerName.AbsolutePosition.Y
	if overlap > 0 then
		local profile: Frame = self._ProfileFrame
		profile.Position += UDim2.fromOffset(0, overlap)
	end
end

function MainDisplayController:_updateLevelDisplay(level: number)
	local levelText = self._LevelCount:FindFirstChild("Value", true)
	if not levelText then
		warn("[MainDisplayController] Cannot find Value label in LevelCount container")
		return
	end
	levelText.Text = tostring(level)
end

function MainDisplayController:_updateExperience(experience: number, level: number)
	local fillExperience = self._LevelFillBar:FindFirstChild("Fill", true)
	if not fillExperience or not fillExperience:IsA("Frame") then
		warn("[MainDisplayController] Cannot find Fill frame in LevelFillBar")
		return
	end
	local fillAmount = math.clamp(experience / PlayerLevel.XpNeeded(level), 0, 1)
	fillExperience.AnchorPoint = Vector2.new(0, 0)
	fillExperience.Position = UDim2.new(0, 0, 0, 0)
	fillExperience.Size = UDim2.new(fillAmount, 0, 1, 0)
end

function MainDisplayController:UpdateBuilderHutSlots(busySlots: number, totalSlots: number)
	if not self._BuilderHutSlotFrame then
		warn("[MainDisplayController] BuilderHutSlotFrame is not initialized")
		return
	end

	local frame = self._BuilderHutSlotFrame:FindFirstChild("Frame")
	if not frame then
		warn("[MainDisplayController] Cannot find Frame in BuilderHutSlotFrame")
		return
	end

	local slotValue = frame:FindFirstChild("Value")
	if not slotValue then
		warn("[MainDisplayController] Cannot find Value label in BuilderHutSlotFrame")
		return
	end
	slotValue.Text = `{busySlots} / {totalSlots}`
end

function MainDisplayController:Init()
	self._PlayerGui = Player:WaitForChild("PlayerGui")
	self._MainDisPlay = self._PlayerGui:WaitForChild("MainDisPlay")
	self._MainFrame = self._MainDisPlay:WaitForChild("MainFrame")
	self._MainFrame.Visible = false -- ตัวเลขใน Studio เป็นแค่ตัวอย่าง ยังไม่โชว์จนกว่าเซฟจะมา
	self._ResourceFrame = self._MainFrame:WaitForChild("ResourceFrame")
	self._ProfileFrame = self._MainFrame:WaitForChild("ProfileFrame")
	self._ProfileContainer = self._ProfileFrame:WaitForChild("ProfileContainer")
	self._LevelCount = self._ProfileContainer:WaitForChild("LevelCount")
	self._LevelFillBar = self._ProfileContainer:WaitForChild("LevelFillBar")
	self._BuilderHutSlotFrame = self._MainFrame:FindFirstChild("BuilderHutSlotFrame")

	self._CrystalsContainer = self._ResourceFrame:WaitForChild("Crystals")
	self._AethersContainer = self._ResourceFrame:WaitForChild("Aethers")
	self._GemContainer = self._ResourceFrame:WaitForChild("Gems")
end

-- วาดใหม่ทั้งแถบทุกครั้งที่เซฟเปลี่ยน: ความจุคลังกับจำนวนช่างขึ้นกับตึก ไม่ได้มี field ของตัวเอง
function MainDisplayController:_refresh()
	local data: any = self._PlayerDataController:GetAll()
	if not data then
		return
	end
	self._MainFrame.Visible = true
	local storage = BaseStats.Storage(data.PlayerBuildings)
	self:_updateResourceDisplay("Crystals", data.Crystals, storage.Crystals)
	self:_updateResourceDisplay("Aethers", data.Aethers, storage.Aethers)
	self:_updateResourceDisplay("Gems", data.Gems, nil :: any)
	self:_updateLevelDisplay(data.Level)
	self:_updateExperience(data.Experience, data.Level)
	self:UpdateBuilderHutSlots(BaseStats.BusyBuilders(data.PlayerBuildings), BaseStats.Builders(data.PlayerBuildings))
end

function MainDisplayController:Start()
	self:_setPlayerName(Player)
	EventBus:On(Events.LOCAL_DATA_CHANGED, function()
		self:_refresh()
	end)
end

return MainDisplayController.new()
