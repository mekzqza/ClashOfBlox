--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")
local GameEnum = require(ReplicatedStorage.Shared.GameEnum)
local BaseStats = require(ReplicatedStorage.Shared.BaseStats)
local BuildingConfig = require(ReplicatedStorage.Shared.BuildingConfig)
local TownHallConfig = require(ReplicatedStorage.Shared.TownHallConfig)
local Placeholder = require(ReplicatedStorage.Utils.Placeholder)
local Ui = require(ReplicatedStorage.Utils.Ui)
local EventBus = require(ReplicatedStorage.SystemsShared.EventBus)
local Events = require(ReplicatedStorage.Shared.Events)

local CONFIG = {
	START_LEVEL = 1,
	CANNOT_AFFORD_COLOR = Color3.fromRGB(255, 80, 80),
	PLACEHOLDER_SIZE = Vector3.new(8, 5, 8), -- รูปในการ์ดของตึกที่ยังไม่มีโมเดล
}

local ShopVisualize = {}
ShopVisualize.__index = ShopVisualize
function ShopVisualize.new()
	local self = setmetatable({}, ShopVisualize)
	-- Dependencies
	self._PlayerDataController = nil
	self._StructureModel = nil

	--Cache
	self._cards = {} :: { [string]: { cost: TextLabel, color: Color3, name: TextLabel } }
	self._CardConn = {} :: { [string]: { MainButton: RBXScriptConnection, DetailBtn: RBXScriptConnection } }

	-- Ui
	self._ShopGui = nil
	self._MainFrame = nil
	self._MainFrame2 = nil
	self._Resource = nil
	self._DisplayFrame = nil

	self._closeBtn = nil

	self._MainShop = nil
	self._BuildingContrainer = nil
	return self
end

function ShopVisualize:SetDependencies(locator)
	self._PlayerDataController = locator:Get("PlayerDataController")
end

local function setupBuildingViewport(viewPort: ViewportFrame, modelTemplate: Model)
	viewPort:ClearAllChildren()

	local model = modelTemplate:Clone()
	model.Parent = viewPort

	local camera = Instance.new("Camera")
	camera.FieldOfView = 30
	viewPort.CurrentCamera = camera
	camera.Parent = viewPort

	local boundsCF, boundsSize = model:GetBoundingBox()
	local radius = boundsSize.Magnitude / 2
	local distance = radius / math.tan(math.rad(camera.FieldOfView / 2))

	local rotation = CFrame.fromEulerAnglesYXZ(math.rad(-25), math.rad(45), 0)
	local offset = rotation:VectorToWorldSpace(Vector3.new(0, 0, distance * 1.05))

	camera.CFrame = CFrame.lookAt(boundsCF.Position + offset, boundsCF.Position)
end

-- nil = ซื้อได้, ไม่งั้นคืนเหตุผล (server ตรวจซ้ำอีกครั้งตอนวางจริง)
function ShopVisualize:_whyNot(buildingType: string): string?
	local buildings = self._PlayerDataController:Get("PlayerBuildings") or {}
	local count = BaseStats.Count(buildings, buildingType)
	local nexusNeeded = TownHallConfig.NexusNeeded(buildingType, count + 1, CONFIG.START_LEVEL)
	if not nexusNeeded then
		return "You can't build more of these"
	elseif nexusNeeded > BaseStats.LevelOf(buildings, "Nexus") then
		return `You need a level {nexusNeeded} Nexus first`
	end
	local cost = BuildingConfig:GetUpgradeCost(GameEnum:GetBuildingTypeIdByName(buildingType), CONFIG.START_LEVEL)
	if not cost or (self._PlayerDataController:Get(cost.Resource) or 0) < cost.Amount then
		return `Not enough {if cost then cost.Resource else "money"}`
	end
	return nil
end

-- ซื้อไม่ได้ราคาเป็นสีแดง; หลังชื่อคือจำนวนที่มี/ที่มีได้
function ShopVisualize:_refreshCards()
	local buildings = self._PlayerDataController:Get("PlayerBuildings") or {}
	local nexusLevel = BaseStats.LevelOf(buildings, "Nexus")
	for buildingType, card in self._cards do
		card.cost.TextColor3 = if self:_whyNot(buildingType) then CONFIG.CANNOT_AFFORD_COLOR else card.color
		local count, max = BaseStats.Count(buildings, buildingType), TownHallConfig.MaxCount(buildingType, nexusLevel)
		card.name.Text = `{GameEnum.Display(buildingType)} {count}/{max}`
	end
end

function ShopVisualize:_setupBuildingCard(frameName: Frame, modelTemplate: Model)
	local mainBtn = frameName:FindFirstChild("MainButton")
	if not mainBtn then
		warn(`[ShopVisualize] Cannot find MainButton ViewportFrame in {frameName.Name}`)
		return
	end

	local viewPort = mainBtn:FindFirstChildOfClass("ViewportFrame")
	if not viewPort then
		warn(`[ShopVisualize] Cannot find ViewportFrame in MainButton of {frameName.Name}`)
		return
	end

	local buildingData = BuildingConfig:GetBuildingData(frameName.Name, CONFIG.START_LEVEL)
	if not buildingData then
		warn(`[ShopVisualize] Cannot find building data for {frameName.Name} at level {CONFIG.START_LEVEL}`)
		return
	end

	local detailFrame = frameName:FindFirstChild("DetailFrame")
	local timeFrame = detailFrame:FindFirstChild("TimeFrame")
	local time = timeFrame:FindFirstChild("Time") :: textLabel

	local costFrame = detailFrame:FindFirstChild("CostFrame")
	local Cost = costFrame:FindFirstChild("Cost") :: TextLabel
	local currencryImmage = costFrame:FindFirstChild("Currencry") :: ImageLabel

	setupBuildingViewport(viewPort, modelTemplate)

	local nameContrainer = frameName:FindFirstChild("NameContainer")
	local buildingName = nameContrainer:FindFirstChild("BuildingName") :: textLabel
	local DetailBtn = nameContrainer:FindFirstChild("DetailBtn")

	time.Text = Ui.time(buildingData.UpgradeTime)
	Cost.Text = Ui.number(buildingData.UpgradeCost)
	self._cards[frameName.Name] = { cost = Cost, color = Cost.TextColor3, name = buildingName }

	self._CardConn[frameName.Name] = {
		MainButton = mainBtn.MouseButton1Click:Connect(function()
			local reason = self:_whyNot(frameName.Name)
			if reason then
				Ui.toast(reason)
				return
			end
			self._MainFrame.Visible = false
			EventBus:Emit(Events.LOCAL_TEST_BUILDING, frameName.Name)
		end),
		DetailBtn = DetailBtn.MouseButton1Click:Connect(function()
			Ui.toast(buildingData.Description or frameName.Name)
		end),
	}
end

function ShopVisualize:_getModelByName(frameName: string, level: number)
	local lv = level or CONFIG.START_LEVEL
	local modelFloder = self._StructureModel:FindFirstChild(frameName)
	return modelFloder and modelFloder:FindFirstChild(tostring(lv))
		or Placeholder.create(frameName, CONFIG.PLACEHOLDER_SIZE)
end

function ShopVisualize:_updateResourceDisplay(key: string, value: number)
	local target = self._DisplayFrame:FindFirstChild(key, true)
	if not target or not target:IsA("Frame") then
		warn(`[ShopVisualize] Cannot find resource display with name {key}`)
		return
	end

	local textLabel = target:FindFirstChild("Value", true)
	if not textLabel or not textLabel:IsA("TextLabel") then
		warn(`[ShopVisualize] Cannot find TextLabel named "Value" in resource display {key}`)
		return
	end
	value = math.floor(value)
	textLabel.Text = tostring(value)
end

function ShopVisualize:Init()
	self._ShopGui = Players.LocalPlayer:WaitForChild("PlayerGui"):WaitForChild("Shop")
	self._MainFrame = self._ShopGui:WaitForChild("MainFrame")
	self._Resource = self._MainFrame:WaitForChild("Resource")
	self._DisplayFrame = self._Resource:WaitForChild("DisplayFrame")

	self._MainFrame2 = self._MainFrame:WaitForChild("MainFrame2")
	self._MainShop = self._MainFrame2:WaitForChild("MainShop")
	self._BuildingContrainer = self._MainShop:WaitForChild("BuildingContrainer")
	self._closeBtn = self._MainFrame:WaitForChild("CloseContrain"):WaitForChild("CloseFrame"):WaitForChild("CloseBtn")

	self._StructureModel = ReplicatedStorage:WaitForChild("Assets"):WaitForChild("Structure")
	if not self._StructureModel then
		warn("[ShopVisualize] Cannot find Structure model in ReplicatedStorage.Assets")
		return
	end
end

-- ตึกที่ซื้อได้แต่ยังไม่มีการ์ดใน Studio ได้การ์ดที่ถอดแบบจากใบแรก
function ShopVisualize:_addMissingCards()
	local template = self._BuildingContrainer:FindFirstChildWhichIsA("Frame")
	local buildingEnum = 1
	while template and GameEnum:GetBuildingTypeById(buildingEnum) ~= "Unknown" do
		local buildingType = GameEnum:GetBuildingTypeById(buildingEnum)
		local isForSale = TownHallConfig.NexusNeeded(buildingType, 1, CONFIG.START_LEVEL) and buildingType ~= "Nexus"
		if isForSale and not self._BuildingContrainer:FindFirstChild(buildingType) then
			local card = template:Clone()
			card.Name = buildingType
			card.LayoutOrder = 100 + buildingEnum
			card.Parent = self._BuildingContrainer
		end
		buildingEnum += 1
	end
end

function ShopVisualize:Start()
	self:_addMissingCards()
	for _, frame in ipairs(self._BuildingContrainer:GetChildren()) do
		if frame:IsA("Frame") then
			self:_setupBuildingCard(frame, self:_getModelByName(frame.Name, CONFIG.START_LEVEL))
		end
	end

	self._closeBtn.Activated:Connect(function()
		self._MainFrame.Visible = false
	end)

	EventBus:On(Events.LOCAL_TOGGLE_UI, function(window)
		if window == "BuildingShop" then
			self._MainFrame.Visible = not self._MainFrame.Visible
		end
	end)

	EventBus:On(Events.LOCAL_WALL_PLACED, function(buildingType: string)
		if not self:_whyNot(buildingType) then
			EventBus:Emit(Events.LOCAL_TEST_BUILDING, buildingType)
		end
	end)

	EventBus:On(Events.LOCAL_DATA_CHANGED, function(data)
		if data.Key == "Crystals" then
			self:_updateResourceDisplay("Crystals", data.Value)
		elseif data.Key == "Aethers" then
			self:_updateResourceDisplay("Aethers", data.Value)
		elseif data.Key == "Gems" then
			self:_updateResourceDisplay("Gems", data.Value)
		end
		self:_refreshCards()
	end)
end

return ShopVisualize.new()
