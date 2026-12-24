--!strict
--
-- [[
--    @signature
--  ระบบนี้จะจัดการเกี่ยวกับการแสดงผลของอาคาร เช่น การแสดงตำแหน่งที่สามารถวางอาคารได้ และการแสดงข้อมูลของอาคารเมื่อผู้เล่นคลิกที่อาคารนั้น
--  เชื่อม Ui กับ BuildingStore เพื่อดึงข้อมูลอาคารมาแสดงผล
-- ]]
local Player = game:GetService("Players").LocalPlayer
local UserInputService = game:GetService("UserInputService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local Camera = workspace.CurrentCamera
local Events = require(ReplicatedStorage.Shared.Events)
local EventBus = require(ReplicatedStorage.SystemsShared.EventBus)
local GameEnum = require(ReplicatedStorage.Shared.GameEnum)
local BuildingConfig = require(ReplicatedStorage.Shared.BuildingConfig)
local Pointer = require(ReplicatedStorage.Utils.Pointer)

local CONFIG = {
	MAX_DISTANCE = 1000, -- ต้องไกลกว่ากล้องตอนซูมออกสุด
	DEBUG_HIT = false,
	DEBUG_HIT_SIZE = 1,

	-- กดค้างนานเท่านี้ = หยิบตึก; นิ้วช้ากว่า เพราะเริ่มเลื่อนจอบนตึกบ่อยกว่าเมาส์
	HOLD_TIME = 0.1,
	TOUCH_HOLD_TIME = 0.3,
	MOVE_TOLERANCE = 12,

	TWENN_INFO = TweenInfo.new(0.2, Enum.EasingStyle.Back, Enum.EasingDirection.Out, 0, true),
}

local function levelText(building: { BuildingEnum: number, BuildingLevel: number }): string
	if BuildingConfig:GetCategoryByEnum(building.BuildingEnum) == "Obstacle" then
		return "" -- ต้นไม้กับหินไม่มี level
	end
	return if building.BuildingLevel == 0 then "Under construction" else `Level: {building.BuildingLevel}`
end

local BuildingVisualize = {}
BuildingVisualize.__index = BuildingVisualize
function BuildingVisualize.new()
	local self = setmetatable({}, BuildingVisualize)
	self._playerGui = nil
	self._MainDisPlay = nil
	self._MainInfoFrame = nil
	self._BuildingInfo = nil
	self._BuildingDataBill = nil

	self._currentBuildingId = nil
	self._shownId = nil :: string? -- ตึกที่ป้ายชื่อกำลังบอกอยู่
	self._connInputBegan = nil
	self._connInputChanged = nil
	self._connInputEnded = nil

	self._pressed = nil :: InputObject? -- นิ้วหรือปุ่มเมาส์ที่กดตึกอยู่
	self._pressStartPos = nil
	self._pendingBuildingId = nil
	self._holdThread = nil
	self._isDragging = false -- กดค้างครบเวลาแล้ว
	self._grabOffset = nil :: Vector3? -- จากจุดบนพื้นที่จับ ไปกลางตึก: ตึกจะได้ไม่กระโดดมาอยู่ใต้นิ้ว

	self._raycastParams = nil
	self._debugPart = nil

	--Visulaize
	self._modelIspoping = false

	self._BuildingStore = nil
	self._CameraController = nil
	return self
end

function BuildingVisualize:_updateBuildingDataBill(buildingId: string)
	local mainFrame = self._BuildingDataBill:FindFirstChild("MainFrame")
	if not mainFrame then
		warn("MainFrame not found in BuildingDataBill")
		return
	end
	mainFrame.Visible = true
	if not buildingId then
		mainFrame.Visible = false
		return
	end

	local building = self._BuildingStore:GetBuildingData(buildingId)
	if not building then
		warn("Building data not found for ID:", buildingId)
		mainFrame.Visible = false
		return
	end

	local buildingModel = building.BuildingModel
	if not buildingModel then
		warn("Building model not found for ID:", buildingId)
		mainFrame.Visible = false
		return
	end

	local attachment = buildingModel:FindFirstChild("Attachment", true)
	if not attachment then
		warn("Attachment not found in building model for ID:", buildingId)
		mainFrame.Visible = false
		return
	end

	local buildingLevelT = mainFrame:FindFirstChild("BuildingLevel")
	local buildingNameT = mainFrame:FindFirstChild("BuildingName")

	buildingLevelT.Text = levelText(building)
	buildingNameT.Text = GameEnum.Display(GameEnum:GetBuildingTypeById(building.BuildingEnum))
	self._BuildingDataBill.Adornee = attachment
end

function BuildingVisualize:_updateBuildingDataBillVisibility(buildingId: string)
	if not buildingId then
		return
	end
	local buildingData = self._BuildingStore:GetBuildingData(buildingId)
	if not buildingData then
		warn("Building data not found for ID:", buildingId)
		return
	end

	local buildingModel = buildingData.BuildingModel
	if not buildingModel then
		warn("Building model not found for ID:", buildingId)
		return
	end

	local tweenTarget = buildingModel:FindFirstChild(tostring(buildingData.BuildingLevel))
	if not tweenTarget or not tweenTarget:IsA("Model") then
		warn("Tween target not found in building model for ID:", buildingId)
		return
	end

	if self._modelIspoping then
		return
	end
	self._modelIspoping = true

	local base = tweenTarget:GetScale()
	local nv = Instance.new("NumberValue")
	nv.Value = base
	nv:GetPropertyChangedSignal("Value"):Connect(function()
		tweenTarget:ScaleTo(nv.Value)
	end)

	local info = CONFIG.TWENN_INFO
	local popInfo = TweenInfo.new(info.Time, info.EasingStyle, info.EasingDirection, 0, true) -- reverses = กลับมาเท่าเดิม
	local tween = TweenService:Create(nv, popInfo, { Value = base * 1.15 })
	tween.Completed:Connect(function()
		tweenTarget:ScaleTo(base) -- restore เป๊ะ กัน float drift
		self._modelIspoping = false
		nv:Destroy()
	end)
	tween:Play()
end

function BuildingVisualize:_buildingInfo(buildingId: string?)
	if buildingId == nil then
		self._MainInfoFrame.Visible = false
		return
	end

	local buildingCache = self._BuildingStore:GetBuildingData(buildingId)
	if not buildingCache then
		warn("Building data not found for ID:", buildingId)
		return
	end

	self._MainInfoFrame.Visible = true

	local buildingLevel = self._BuildingInfo:FindFirstChild("BuildingLevel")
	local buildingName = self._BuildingInfo:FindFirstChild("BuildingName")

	buildingLevel.Text = levelText(buildingCache)
	buildingName.Text = GameEnum.Display(GameEnum:GetBuildingTypeById(buildingCache.BuildingEnum))
end

-- nil = ซ่อนป้ายชื่อ
function BuildingVisualize:_show(buildingId: any)
	self._shownId = buildingId
	self:_buildingInfo(buildingId)
	self:_updateBuildingDataBill(buildingId)
end

function BuildingVisualize:_raycastFromInput(input: InputObject): RaycastResult?
	local filter: { Instance } = {}
	local character = Player.Character
	if character then
		table.insert(filter, character)
	end
	self._raycastParams.FilterDescendantsInstances = filter

	local ray = Camera:ScreenPointToRay(input.Position.X, input.Position.Y)
	local result = workspace:Raycast(ray.Origin, ray.Direction * CONFIG.MAX_DISTANCE, self._raycastParams)
	if CONFIG.DEBUG_HIT and result then
		self:_showDebugHit(result.Position)
	end
	return result
end

function BuildingVisualize:_resolveBuildingId(instance: Instance): string?
	local current: Instance? = instance
	while current and current ~= workspace do
		if self._BuildingStore:GetBuildingData(current.Name) then
			return current.Name
		end
		current = current.Parent
	end
	return nil
end

function BuildingVisualize:_showDebugHit(position: Vector3)
	if not self._debugPart then
		local part = Instance.new("Part")
		part.Name = "RaycastDebugHit"
		part.Shape = Enum.PartType.Ball
		part.Size = Vector3.new(CONFIG.DEBUG_HIT_SIZE, CONFIG.DEBUG_HIT_SIZE, CONFIG.DEBUG_HIT_SIZE)
		part.Color = Color3.new(1, 0, 0)
		part.Anchored = true
		part.CanCollide = false
		part.CanQuery = false
		part.Parent = workspace
		self._debugPart = part
	end
	self._debugPart.Position = position
end

function BuildingVisualize:_stopConnections()
	if self._connInputBegan then
		self._connInputBegan:Disconnect()
		self._connInputBegan = nil
	end
	if self._connInputChanged then
		self._connInputChanged:Disconnect()
		self._connInputChanged = nil
	end
	if self._connInputEnded then
		self._connInputEnded:Disconnect()
		self._connInputEnded = nil
	end
end

function BuildingVisualize:_cancelPress()
	if self._holdThread then
		task.cancel(self._holdThread)
		self._holdThread = nil
	end
	self._pressed = nil
	self._pendingBuildingId = nil
	self._pressStartPos = nil
	self._isDragging = false
	self._grabOffset = nil
	self._currentBuildingId = nil
end

function BuildingVisualize:_startDrag()
	self._holdThread = nil
	local buildingId = self._pendingBuildingId
	local building: any = self._BuildingStore:GetBuildingData(buildingId)
	local ground: Vector3? = self._CameraController:ScreenToGround(self._pressStartPos)
	if not building or not building.BuildingModel or not ground then
		return -- ตึกหายไประหว่างกดค้าง
	end
	self._isDragging = true
	self._currentBuildingId = buildingId
	self._grabOffset = building.BuildingModel:GetPivot().Position - ground
	EventBus:Emit(Events.LOCAL_MOVE_BUILDING, buildingId)
end

function BuildingVisualize:SetDependencies(locator)
	self._BuildingStore = locator:Get("BuildingStore")
	self._CameraController = locator:Get("CameraController")
end

function BuildingVisualize:Init()
	self._playerGui = Player:WaitForChild("PlayerGui")
	self._MainDisPlay = self._playerGui:WaitForChild("MainDisPlay")
	self._MainInfoFrame = self._MainDisPlay:WaitForChild("MainInfoFrame")
	self._BuildingInfo = self._MainInfoFrame:WaitForChild("BuildingInfo")
	self._BuildingDataBill = self._playerGui:WaitForChild("BuildingData")

	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.IgnoreWater = true
	self._raycastParams = params
end

function BuildingVisualize:_bindInput()
	-- ออกจาก raid ตั้งแต่ยังไม่เริ่มสู้ = ได้ OwnHome ทั้งที่ยังไม่เคย unbind
	if self._connInputBegan then
		return
	end

	self._connInputBegan = UserInputService.InputBegan:Connect(function(input, gameProcessed)
		if gameProcessed or not Pointer.IsPress(input) then
			return
		end
		local pressed: InputObject? = self._pressed
		if pressed and not Pointer.IsFrom(input, pressed) then
			if not self._isDragging then
				self:_cancelPress() -- นิ้วที่สองมา = จะซูม
			end
			return
		end
		self:_cancelPress()

		local raycastResult = self:_raycastFromInput(input)
		local buildId = raycastResult and self:_resolveBuildingId(raycastResult.Instance)
		self:_show(buildId)
		self:_updateBuildingDataBillVisibility(buildId)
		if not buildId then
			EventBus:Emit(Events.LOCAL_MOVE_BUILDING, nil) -- คลิกไม่โดนไร
			return
		end

		self._pressed = input
		self._pressStartPos = input.Position
		self._pendingBuildingId = buildId
		EventBus:Emit(Events.LOCAL_PLAYER_CLICK_BUILDING, buildId)

		local isTouch = input.UserInputType == Enum.UserInputType.Touch
		self._holdThread = task.delay(if isTouch then CONFIG.TOUCH_HOLD_TIME else CONFIG.HOLD_TIME, function()
			self:_startDrag()
		end)
	end)

	self._connInputChanged = UserInputService.InputChanged:Connect(function(input)
		local pressed: InputObject? = self._pressed
		if not pressed or not Pointer.IsFrom(input, pressed) then
			return
		end

		if not self._isDragging then -- เฟสรอ: เลื่อนไกล = จะเลื่อนจอ ไม่ใช่หยิบตึก
			if (input.Position - self._pressStartPos).Magnitude > CONFIG.MOVE_TOLERANCE then
				self:_cancelPress()
			end
			return
		end

		-- ใช้พื้น ไม่ใช่ raycast: เส้นจากกล้องจะโดนตึกที่กำลังลากอยู่เอง
		local ground: Vector3? = self._CameraController:ScreenToGround(input.Position)
		if ground then
			EventBus:Emit(Events.LOCAL_MOVE_BUILDING_UPDATE, ground + self._grabOffset :: Vector3)
		end
	end)

	self._connInputEnded = UserInputService.InputEnded:Connect(function(input)
		local pressed: InputObject? = self._pressed
		if not pressed or not Pointer.IsPress(input) or not Pointer.IsFrom(input, pressed) then
			return
		end
		if self._isDragging then
			EventBus:Emit(Events.LOCAL_MOVE_BUILDING_CONFIRM)
		end
		self:_cancelPress()
	end)
end

function BuildingVisualize:Start()
	self:_bindInput()

	-- สร้างเสร็จ อัปเกรดเสร็จ หรือถูกเคลียร์ระหว่างที่เลือกอยู่
	EventBus:On(Events.LOCAL_DATA_CHANGED, function(change)
		local shownId: any = self._shownId
		if not shownId or not string.find(change.Key, "^PlayerBuildings") then
			return
		end
		task.defer(function() -- ให้ BuildingController เปลี่ยนโมเดลก่อน
			if self._shownId == shownId then
				self:_show(if self._BuildingStore:GetBuildingData(shownId) then shownId else nil)
			end
		end)
	end)

	EventBus:On(Events.LOCAL_MODE_CHANGED, function(mode)
		self:_show(nil)
		if mode ~= "OwnHome" then
			self:_cancelPress()
			self:_stopConnections()
			return
		end
		self:_bindInput()
	end)
end

return BuildingVisualize.new()
