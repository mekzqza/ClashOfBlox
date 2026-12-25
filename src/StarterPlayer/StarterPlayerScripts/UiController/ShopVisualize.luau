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
	TABS_WIDTH = 0.95, -- ของความกว้างแถบหมวด ที่เหลือคือขอบซ้าย
	DISPLAY_ORDER = 10, -- เหนือเมนูและแถบบนจอ ใต้หน้าต่างและข้อความแจ้ง
	GEM_IMAGE = "rbxassetid://86215391828671",
	CANNOT_AFFORD_COLOR = Color3.fromRGB(255, 80, 80),
	PLACEHOLDER_SIZE = Vector3.new(8, 5, 8), -- รูปในการ์ดของตึกที่ยังไม่มีโมเดล
}

-- ชื่อปุ่มหมวดใน Studio -> ข้อความบนปุ่ม และหมวดใน BuildingConfig
local TABS: { [string]: { Text: string, Categories: { string } } } = {
	Army = { Text = "Army", Categories = { "Army" } },
	Resources = { Text = "Resources", Categories = { "Resources" } },
	Defrens = { Text = "Defence", Categories = { "Defence", "Wall" } },
	Trap = { Text = "Traps", Categories = { "Trap" } },
	Decoration = { Text = "Decorations", Categories = { "Decoration" } },
}

local ShopVisualize = {}
ShopVisualize.__index = ShopVisualize
function ShopVisualize.new()
	local self = setmetatable({}, ShopVisualize)
	-- Dependencies
	self._PlayerDataController = nil
	self._StructureModel = nil

	--Cache
	self._cards = {} :: { [string]: { cost: TextLabel, color: Color3, name: TextLabel, frame: Frame } }
	self._CardConn = {} :: { [string]: { MainButton: RBXScriptConnection, DetailBtn: RBXScriptConnection } }

	-- Ui
	self._ShopGui = nil
	self._MainFrame = nil
	self._MainFrame2 = nil
	self._Resource = nil
	self._DisplayFrame = nil

	self._closeBtn = nil
	self._title = nil
	self._tabs = nil
	self._tab = nil :: string?

	self._MainShop = nil
	self._BuildingContrainer = nil
	return self
end

function ShopVisualize:SetDependencies(locator)
	self._PlayerDataController = locator:Get("PlayerDataController")
end

local function categoryOf(buildingType: string): string
	return BuildingConfig:GetCategoryByEnum(GameEnum:GetBuildingTypeIdByName(buildingType)) or ""
end

local function isForSale(buildingType: string): boolean
	return buildingType ~= "Nexus" and TownHallConfig.NexusNeeded(buildingType, 1, CONFIG.START_LEVEL) ~= nil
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
	local buyable: { [string]: number } = {}
	for buildingType, card in self._cards do
		local reason = self:_whyNot(buildingType)
		card.cost.TextColor3 = if reason then CONFIG.CANNOT_AFFORD_COLOR else card.color
		if not reason then
			local category = categoryOf(buildingType)
			buyable[category] = (buyable[category] or 0) + 1
		end
		local count, max = BaseStats.Count(buildings, buildingType), TownHallConfig.MaxCount(buildingType, nexusLevel)
		card.name.Text = `{GameEnum.Display(buildingType)} {count}/{max}`
	end

	-- ตัวเลขแดงบนหมวด = จำนวนชนิดที่ซื้อได้ตอนนี้
	for name, tab in TABS do
		local count = 0
		for _, category in tab.Categories do
			count += buyable[category] or 0
		end
		local badge = self._tabs[name].Frame
		badge.Visible = count > 0
		badge.TextLabel.Text = tostring(count)
	end
end

-- nil = ทุกหมวด
function ShopVisualize:_showTab(name: string?)
	self._tab = name
	self._title.Text = if name then TABS[name].Text else "Shop"
	for tabName in TABS do
		self._tabs[tabName].BackgroundColor3 = if tabName == name then Ui.COLORS.Gold else Ui.COLORS.White
	end
	for buildingType, card in self._cards do
		card.frame.Visible = not name or table.find(TABS[name].Categories, categoryOf(buildingType)) ~= nil
	end
	self._BuildingContrainer.CanvasPosition = Vector2.zero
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

	Ui.photograph(viewPort, modelTemplate:Clone())

	local nameContrainer = frameName:FindFirstChild("NameContainer")
	local buildingName = nameContrainer:FindFirstChild("BuildingName") :: textLabel
	local DetailBtn = nameContrainer:FindFirstChild("DetailBtn")

	time.Text = Ui.time(buildingData.UpgradeTime)
	Cost.Text = Ui.number(buildingData.UpgradeCost)
	self._cards[frameName.Name] = { cost = Cost, color = Cost.TextColor3, name = buildingName, frame = frameName }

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
	textLabel.Text = Ui.number(value)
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

	self._title = self._MainFrame.CloseContrain:WaitForChild("Cuurent_Category")
	self._tabs = self._MainFrame2:WaitForChild("Category Frame")

	self._StructureModel = ReplicatedStorage:WaitForChild("Assets"):WaitForChild("Structure")
	if not self._StructureModel then
		warn("[ShopVisualize] Cannot find Structure model in ReplicatedStorage.Assets")
		return
	end
end

-- ตึกที่ซื้อได้แต่ยังไม่มีการ์ดใน Studio ได้การ์ดที่ถอดแบบจากใบแรก
function ShopVisualize:_addMissingCards()
	local template = self._BuildingContrainer:FindFirstChildWhichIsA("Frame")
	for buildingEnum = 1, if template then GameEnum.BUILDINGS else 0 do
		local buildingType = GameEnum:GetBuildingTypeById(buildingEnum)
		if isForSale(buildingType) and not self._BuildingContrainer:FindFirstChild(buildingType) then
			local card = template:Clone()
			card.Name = buildingType
			card.LayoutOrder = 100 + buildingEnum
			card.Parent = self._BuildingContrainer
		end
	end
end

-- หมวดที่ยังไม่มีปุ่มใน Studio ได้ปุ่มที่ถอดแบบจากปุ่มแรก แล้วทุกปุ่มแคบลงให้อยู่แถวเดียวกัน
function ShopVisualize:_addMissingTabs()
	local count = 0
	for name in TABS do
		count += 1
		if not self._tabs:FindFirstChild(name) then
			local tab = self._tabs:FindFirstChildWhichIsA("TextButton"):Clone()
			tab.Name = name
			tab.Parent = self._tabs
		end
	end
	local grid: UIGridLayout? = self._tabs:FindFirstChildOfClass("UIGridLayout")
	if grid then
		grid.CellSize = UDim2.fromScale(CONFIG.TABS_WIDTH / count - grid.CellPadding.X.Scale, grid.CellSize.Y.Scale)
	end
end

function ShopVisualize:Start()
	self._ShopGui.DisplayOrder = CONFIG.DISPLAY_ORDER
	-- เส้นขอบของการ์ดอยู่นอกการ์ด: ไม่เผื่อที่ไว้ แถวแรกจะโดนตัด
	Ui.new("UIPadding", self._BuildingContrainer :: any, { PaddingLeft = UDim.new(0, 4), PaddingTop = UDim.new(0, 4) })
	self._MainFrame.Active = true -- กันคลิกทะลุไปโดนเมนูและตึกข้างหลัง
	local gemIcon = self._DisplayFrame.Gems:FindFirstChildOfClass("ImageLabel")
	if gemIcon then
		gemIcon.Image = CONFIG.GEM_IMAGE
	end

	self:_addMissingCards()
	for _, frame in ipairs(self._BuildingContrainer:GetChildren()) do
		if not frame:IsA("Frame") then
			continue
		elseif not isForSale(frame.Name) or self._cards[frame.Name] then
			frame:Destroy() -- ต้นไม้กับหินซื้อไม่ได้; ใน Studio มีการ์ดซ้ำอยู่หนึ่งใบ
		else
			self:_setupBuildingCard(frame, self:_getModelByName(frame.Name, CONFIG.START_LEVEL))
		end
	end

	self:_addMissingTabs()
	for name, tab in TABS do
		local button: TextButton = self._tabs[name]
		button.Text = tab.Text
		-- จอเล็ก: ย่อตัวอักษรให้พอดีปุ่ม แต่ไม่ใหญ่กว่าที่ตั้งไว้
		Ui.new("UITextSizeConstraint", button, { MaxTextSize = button.TextSize })
		button.TextScaled = true
		button.Activated:Connect(function()
			self:_showTab(if self._tab == name then nil else name) -- กดซ้ำ = กลับไปดูทั้งหมด
		end)
	end
	self:_showTab(nil)

	self._closeBtn.Activated:Connect(function()
		self._MainFrame.Visible = false
	end)

	EventBus:On(Events.LOCAL_TOGGLE_UI, function(window)
		if window == "BuildingShop" then
			self._MainFrame.Visible = not self._MainFrame.Visible
			Ui.closeWindow()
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
