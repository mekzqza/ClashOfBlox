--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local GuiService = game:GetService("GuiService")
local Events = require(ReplicatedStorage.Shared.Events)
local EventBus = require(ReplicatedStorage.SystemsShared.EventBus)
local Pointer = require(ReplicatedStorage.Utils.Pointer)
local Ui = require(ReplicatedStorage.Utils.Ui)

local CONFIG = {
	ZOOM_MAX = 130,
	ZOOM_MIN = 30,
	CENTER_PART = "Center",

	FRICTION = 5, --
	ZOOM_DECAY = 10,
	EPSILON = 0.01,

	WHEEL_SENSITIVITY = 5,
	DRAG_SENSITIVITY = 10,
}

type Held = { Input: InputObject, Position: Vector3 }
type Pinch = { Distance: number, Zoom: number }

local CameraController = {}
CameraController.__index = CameraController
function CameraController.new()
	local self = setmetatable({}, CameraController)

	--state
	-- นิ้วหรือปุ่มเมาส์ที่กดค้างอยู่ ตามลำดับที่กด: หนึ่ง = เลื่อน, สอง = ซูม
	self._pointers = {} :: { Held }
	self._pressedAt = nil :: Vector3? -- nil = ไม่ใช่การแตะแล้ว (มีนิ้วที่สอง)
	self._pinch = nil :: Pinch?
	self._isMoveBuildingMode = false

	--references
	self._focus = Vector3.new(0, 0, 0)
	self._lastFocus = Vector3.new(0, 0, 0)

	self._grabPoint = nil :: Vector3? -- จุดบนพื้นที่จับลากอยู่
	self._velocity = Vector3.new(0, 0, 0)
	self._PlayerFolder = nil
	self._pitch = math.rad(61)
	self._yaw = math.rad(225)
	self._zoom = 60
	self._currentZoom = 60
	self._Camera = Workspace.CurrentCamera

	--Connections
	self._ChangeConn = nil
	self._BeginConn = nil
	self._EndConn = nil

	return self
end

function CameraController:SetAngles(key: string, value: number)
	if key == "Pitch" then
		self._pitch = math.rad(value)
	elseif key == "Yaw" then
		self._yaw = math.rad(value)
	end
	warn(`[CameraController] SetAngles: {key} = {value}`)
end

-- จุดบนพื้นที่กล้องมองอยู่ = กลางจอ
function CameraController:GetFocus(): Vector3
	return self._focus
end

-- จุดบนพื้นที่อยู่ใต้ InputObject.Position ซึ่งนับจากใต้แถบบนของ Roblox
-- (ViewportPointToRay นับจากขอบจอจริง จะเพี้ยนไปเท่าความสูงของแถบ)
function CameraController:ScreenToGround(screenPos: Vector3): Vector3?
	local ray = self._Camera:ScreenPointToRay(screenPos.X, screenPos.Y)
	local groundY = self._focus.Y -- ระดับพื้น
	if math.abs(ray.Direction.Y) < 1e-6 then
		return nil
	end
	local t = (groundY - ray.Origin.Y) / ray.Direction.Y
	return ray.Origin + ray.Direction * t
end

function CameraController:OnCameraChanged()
	local horizontal = math.cos(self._pitch)
	local dir = Vector3.new(math.sin(self._yaw) * horizontal, math.sin(self._pitch), math.cos(self._yaw) * horizontal)
	local distance: number = self._currentZoom
	local camPos = self._focus + dir * distance
	self._Camera.CFrame = CFrame.lookAt(camPos, self._focus)
	Ui.setZoom(distance)
end

-- จับใหม่ทุกครั้งที่จำนวนนิ้วเปลี่ยน ภาพจะได้ไม่กระโดด
function CameraController:_grab()
	local first: Held?, second: Held? = self._pointers[1], self._pointers[2]
	self._grabPoint = nil :: Vector3?
	self._pinch = nil :: Pinch?
	if first and second then
		self._pinch = { Distance = (first.Position - second.Position).Magnitude, Zoom = self._zoom }
	elseif first and not self._isMoveBuildingMode then
		self._grabPoint = self:ScreenToGround(first.Position)
	end
end

function CameraController:_drag()
	local first: Held?, second: Held? = self._pointers[1], self._pointers[2]
	local pinch: Pinch?, grabPoint: Vector3? = self._pinch, self._grabPoint
	if self._isMoveBuildingMode or not first then
		return
	elseif pinch and second then
		local distance = math.max((first.Position - second.Position).Magnitude, 1)
		self._zoom = math.clamp(pinch.Zoom * pinch.Distance / distance, CONFIG.ZOOM_MIN, CONFIG.ZOOM_MAX)
	elseif grabPoint then
		local hitNow = self:ScreenToGround(first.Position)
		if hitNow then
			local focus: Vector3 = self._focus
			self._focus = focus + (grabPoint - hitNow)
		end
	end
end

-- รวมถึงนิ้วที่หายไปโดยไม่มี InputEnded เช่นสลับแอปทั้งที่ยังแตะจออยู่ ไม่งั้นจะค้างเป็นสองนิ้วตลอด
function CameraController:_release(input: InputObject)
	for index = #self._pointers, 1, -1 do
		local pressed: InputObject = self._pointers[index].Input
		local state = pressed.UserInputState
		if
			Pointer.IsFrom(input, pressed)
			or state == Enum.UserInputState.End
			or state == Enum.UserInputState.Cancel
		then
			table.remove(self._pointers, index)
		end
	end
end

function CameraController:BlindInput()
	RunService:BindToRenderStep("CameraController", Enum.RenderPriority.Camera.Value, function(dt)
		local zAlpha = 1 - math.exp(-CONFIG.ZOOM_DECAY * dt)
		self._currentZoom += (self._zoom - self._currentZoom) * zAlpha

		if self._grabPoint then
			self._velocity = (self._focus - self._lastFocus) / dt
		else
			self._focus += self._velocity * dt
			self._velocity *= math.exp(-CONFIG.FRICTION * dt)
			if self._velocity.Magnitude < CONFIG.EPSILON then
				self._velocity = Vector3.zero
			end
		end

		self._lastFocus = self._focus

		self:OnCameraChanged()
	end)

	self._ChangeConn = UserInputService.InputChanged:Connect(function(input, gameProcessed)
		if input.UserInputType == Enum.UserInputType.MouseWheel then
			if not gameProcessed then
				self._zoom = math.clamp(
					self._zoom - (input.Position.Z * CONFIG.WHEEL_SENSITIVITY),
					CONFIG.ZOOM_MIN,
					CONFIG.ZOOM_MAX
				)
			end
			return
		end
		-- เริ่มกดบนพื้นแล้ว ลากผ่านปุ่มก็ยังลากต่อ จึงไม่สน gameProcessed
		for _, pointer in self._pointers do
			if Pointer.IsFrom(input, pointer.Input) then
				pointer.Position = input.Position
				self:_drag()
			end
		end
	end)

	self._BeginConn = UserInputService.InputBegan:Connect(function(input, gameProcessed)
		if gameProcessed or not Pointer.IsPress(input) then
			return
		end
		self:_release(input)
		table.insert(self._pointers, { Input = input, Position = input.Position })
		self._pressedAt = if #self._pointers == 1 then input.Position else nil
		self:_grab()
	end)

	self._EndConn = UserInputService.InputEnded:Connect(function(input, gameProcessed)
		if not Pointer.IsPress(input) then
			return -- ปุ่มคีย์บอร์ดก็ยิง InputEnded
		end
		local first: Held?, pressedAt: Vector3? = self._pointers[1], self._pressedAt
		local isTap = not gameProcessed
			and first ~= nil
			and pressedAt ~= nil
			and Pointer.IsFrom(input, first.Input)
			and (first.Position - pressedAt).Magnitude < CONFIG.DRAG_SENSITIVITY
		self:_release(input)
		self:_grab()

		local hit = if isTap and first then self:ScreenToGround(first.Position) else nil
		if hit then
			EventBus:Emit(Events.LOCAL_GROUND_TAP, hit)
		end
	end)
end

function CameraController:Disconnect()
	if self._ChangeConn then
		self._ChangeConn:Disconnect()
		self._ChangeConn = nil
	end
	if self._BeginConn then
		self._BeginConn:Disconnect()
		self._BeginConn = nil
	end
	if self._EndConn then
		self._EndConn:Disconnect()
		self._EndConn = nil
	end
	RunService:UnbindFromRenderStep("CameraController")
end

function CameraController:Init() end

function CameraController:Start()
	self._Camera.CameraType = Enum.CameraType.Scriptable
	-- จอยเดินของตัวละครบังจอซ้ายล่าง และแย่งนิ้วที่จะเลื่อนกล้อง
	GuiService.TouchControlsEnabled = false

	EventBus:On(Events.LOCAL_FOLDER_READY, function(data)
		self._PlayerFolder = data.Folder
		if not self._PlayerFolder then
			warn("[CameraController] No PlayerFolder found, camera will not function properly.")
			return
		end

		local centerPart = self._PlayerFolder:FindFirstChild(CONFIG.CENTER_PART, true)
		if not centerPart then
			warn("[CameraController] No Center part found in PlayerFolder, camera will not function properly.")
			return
		end
		self._focus = centerPart.Position
		self:OnCameraChanged()
	end)

	self:BlindInput()

	EventBus:On(Events.LOCAL_MOVE_BUILDING, function(data)
		self._isMoveBuildingMode = data ~= nil
		if self._isMoveBuildingMode then
			self._grabPoint = nil
			self._velocity = Vector3.zero
		end
	end)
	-- raid เริ่มทั้งที่ยังจับตึกอยู่
	EventBus:On(Events.LOCAL_MODE_CHANGED, function()
		self._isMoveBuildingMode = false
	end)

	EventBus:On(Events.LOCAL_MOVE_BUILDING_CONFIRM, function()
		self._isMoveBuildingMode = false
	end)
end

return CameraController.new()
