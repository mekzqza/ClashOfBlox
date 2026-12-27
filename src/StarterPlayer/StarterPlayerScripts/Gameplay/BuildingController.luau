--!strict
--[[
    ฐานของเราบนจอ: วาดตึกตามข้อมูลในเซฟ และส่งคำขอวาง/ย้ายไปให้ server
    จอเปลี่ยนตามเซฟเท่านั้น (Apply) ไม่เดาผลล่วงหน้า: ถ้า server ไม่ทำตามคำขอ ตึกจะกลับไปอยู่ตามเซฟเอง
]]
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")

local Events = require(ReplicatedStorage.Shared.Events)
local EventBus = require(ReplicatedStorage.SystemsShared.EventBus)
local BaseStats = require(ReplicatedStorage.Shared.BaseStats)
local BuildingConfig = require(ReplicatedStorage.Shared.BuildingConfig)
local GameEnum = require(ReplicatedStorage.Shared.GameEnum)
local CombatEffects = require(ReplicatedStorage.Utils.CombatEffects)
local Effects = require(ReplicatedStorage.Utils.Effects)
local Motion = require(ReplicatedStorage.Utils.Motion)
local Placeholder = require(ReplicatedStorage.Utils.Placeholder)
local Sounds = require(ReplicatedStorage.Utils.Sounds)
local TownHallConfig = require(ReplicatedStorage.Shared.TownHallConfig)
local Ui = require(ReplicatedStorage.Utils.Ui)
local Player = Players.LocalPlayer

local FIELD = BaseStats.FIELD

local CONFIG = {
	FOOTPRINTS_TEMPLATE = "FootPrints",
	CREATE_BUILDING_TEMPLATE = "CreatingBuilding",
	UPGRADE_BUILDING_TEMPLATE = "UpgradingBuilding",
	MOVE_INDICATOR_TEMPLATE = "MoveIndicator",

	CELL_SIZE = 4,
	HEIGHT = 0.5,
	DEFAULT_FOOTPRINT_COLOR = Color3.fromRGB(117, 161, 37),
	GRID_KEY = {
		[1] = "1*1Grid",
		[4] = "2*2Grid",
		[9] = "3*3Grid",
		[16] = "4*4Grid",
	},

	ATTACHMENT = "Attachment",
	PREVIEW_ID = "fake_building_id_for_preview",
	PREVIEW_LEVEL = 1,

	COLLECT_SECONDS = 3, -- เหมืองที่เปลี่ยนไปหลังกดเก็บไม่เกินเท่านี้ = เราเก็บเอง ไม่ใช่โดนปล้น
	CLEARED_COLOR = Color3.fromRGB(110, 90, 60),
	ROW_COLOR = Color3.fromRGB(255, 200, 61), -- กรอบของกำแพงแถวที่เลือก
}

-- GridController:GetFootPrintStart ปัดลงเสมอ: บวกครึ่งช่องก่อน = ได้ช่องที่ใกล้สุด
local HALF_CELL = Vector3.new(CONFIG.CELL_SIZE / 2, 0, CONFIG.CELL_SIZE / 2)

-- ตึกที่กำลังลากอยู่ หรือตึกใหม่ที่กำลังเลือกที่วาง (BuildingId = PREVIEW_ID)
type Session = {
	BuildingId: string, -- หลังที่จับอยู่ Gridx, Gridz คือที่ของหลังนี้
	BuildingEnum: number,
	Size: BuildingConfig.Dimensions,
	Gridx: number,
	Gridz: number,
	CanPlace: boolean,
	Parts: { Part }, -- ทุกหลังที่ขยับไปด้วยกัน (กำแพงทั้งแถว) หลังที่จับอยู่เป็นตัวแรก
	IgnoreCells: { [string]: true }?, -- ช่องที่ตัวเองยืนอยู่ ย้ายทับได้
	IsTurned: boolean?, -- ทั้งแถวหมุน 90 องศารอบหลังที่จับอยู่
}
type Part = { BuildingId: string, Model: Model, X: number, Z: number } -- X, Z = ห่างจากหลังที่จับกี่ช่อง

-- กำแพงชิ้นล่าสุดที่ขอวาง และทิศที่กำลังวางต่อกันเป็นแถว
type LastWall = { Gridx: number, Gridz: number, StepX: number, StepZ: number }

local BuildingController = {}
BuildingController.__index = BuildingController
function BuildingController.new()
	local self = setmetatable({}, BuildingController)
	self._session = nil :: Session?
	self._row = {} :: { [string]: true } -- กำแพงแถวที่เลือกไว้: จับหลังไหนก็ไปทั้งแถว
	self._lastWall = nil :: LastWall?
	self._isPreviewPressed = false -- การกดครั้งล่าสุดโดนตึกใหม่ที่กำลังเลือกที่วาง ไม่ใช่พื้น
	self._collectedAt = -math.huge -- กดเก็บของจากเหมืองครั้งล่าสุดเมื่อไหร่
	self._moveIndicator = nil :: any -- ลูกศรเขียวรอบสิ่งที่เลือกอยู่: ลากได้
	self._indicatorOf = nil :: string? -- ลูกศรอยู่กับหลังนี้
	self._BuildingFolder = nil :: Folder? -- ตึกของเราทุกหลัง ถอดออกจากโลกทั้งโฟลเดอร์ตอน raid
	self._PlayerFolder = nil

	self._BuildingTemplate = nil
	self._GridController = nil
	self._PlayerDataController = nil
	self._BuilderHutController = nil
	self._BuildingStore = nil
	self._CameraController = nil

	self._placeButtons = nil :: Instance? -- ปุ่ม ✔ กับ ✖ เหนือตึกที่กำลังเลือกที่วาง
	self._confirmButton = nil :: TextButton?
	return self
end

function BuildingController:SetDependencies(locator)
	self._PlayerDataController = locator:Get("PlayerDataController")
	self._GridController = locator:Get("GridController")
	self._BuilderHutController = locator:Get("BuilderHutController")
	self._BuildingStore = locator:Get("BuildingStore")
	self._CameraController = locator:Get("CameraController")
end

-- ซ่อนทั้งโฟลเดอร์ ไม่ขยับทีละตึก: ตึกที่วางหรือสร้างเสร็จระหว่าง raid จะถูกซ่อนไปด้วย และเรียกซ้ำได้
function BuildingController:HideAllBuilding()
	self._BuildingFolder.Parent = nil
end

function BuildingController:ShowAllBuilding()
	self._BuildingFolder.Parent = self._PlayerFolder
end

-- ── โมเดล ────────────────────────────────────────────────────────

-- วางให้ก้นของ PrimaryPart (ไม่ได้ตั้งไว้ = ก้นของทั้งโมเดล) อยู่บนพื้น
local function standOn(model: Model, position: Vector3, rotation: CFrame?)
	local height = if model.PrimaryPart then model.PrimaryPart.Size.Y else model:GetExtentsSize().Y
	local y = position.Y + height / 2 + CONFIG.HEIGHT
	model:PivotTo(CFrame.new(position.X, y, position.Z) * (rotation or CFrame.identity))
end

function BuildingController:_template(folderName: string, name: string): Instance?
	local folder = self._BuildingTemplate:FindFirstChild(folderName, true)
	return folder and folder:FindFirstChild(name, true)
end

-- นั่งร้าน หรือลูกศรรอบตึก เลือกตามจำนวนช่อง
function BuildingController:_createGridModel(templateName: string, position: Vector3, cells: number): Model?
	local template = self:_template(templateName, CONFIG.GRID_KEY[cells])
	if not template then
		return nil
	end
	local model = template:Clone() :: Model
	standOn(model, position)
	return model
end

function BuildingController:_createFootPrints(position: Vector3, size: BuildingConfig.Dimensions): BasePart
	local template = self:_template(CONFIG.FOOTPRINTS_TEMPLATE, CONFIG.GRID_KEY[size.Length * size.Width])
	local footPrint: BasePart
	if template then
		footPrint = template:Clone() :: BasePart
	else
		footPrint = Instance.new("Part")
		footPrint.Anchored = true
		footPrint.CanCollide = false
		footPrint.Size = Vector3.new(size.Length * CONFIG.CELL_SIZE, 0.2, size.Width * CONFIG.CELL_SIZE)
		footPrint.Color = CONFIG.DEFAULT_FOOTPRINT_COLOR
	end
	footPrint.CFrame = CFrame.new(position.X, position.Y + footPrint.Size.Y / 2 + CONFIG.HEIGHT, position.Z)
	return footPrint
end

function BuildingController:_createBuilding(
	buildingType: string,
	position: Vector3,
	level: number,
	size: BuildingConfig.Dimensions
): Model
	local fill = if size.Length == 1 then 1 else 0.7 -- กำแพงต้องต่อกันสนิท
	local isTrap = BuildingConfig:GetCategoryByEnum(GameEnum:GetBuildingTypeIdByName(buildingType)) == "Trap"
	local height = if isTrap then 1 else 4 + level
	local building = Placeholder.forLevel(
		self._BuildingTemplate:FindFirstChild(buildingType, true),
		buildingType,
		level,
		Vector3.new(size.Length * CONFIG.CELL_SIZE * fill, height, size.Width * CONFIG.CELL_SIZE * fill)
	)
	building.Name = tostring(level)
	standOn(building, position, building:GetPivot().Rotation)
	return building
end

-- ตึกครบชุด: ลายพื้น + ตัวตึก + นั่งร้านถ้ากำลังสร้าง
-- ใช้วาดฐานคู่ต่อสู้ตอน raid ด้วย
function BuildingController:CreateModel(record: BaseStats.Record): Model?
	local buildingEnum, level = record[FIELD.BuildingEnum], record[FIELD.BuildingLevel]
	local size = BuildingConfig:GetBuildingDimensionByEnum(buildingEnum)
	if not size then
		return nil
	end
	local cells = size.Length * size.Width
	local position =
		self._GridController:GridCoordsToWorld(record[FIELD.Gridx], record[FIELD.Gridz], size.Length, size.Width)

	local footPrint: BasePart = self:_createFootPrints(position, size)
	local model = Instance.new("Model")
	footPrint.Parent = model
	model.PrimaryPart = footPrint
	local building: Model? = if level > 0
		then self:_createBuilding(GameEnum:GetBuildingTypeById(buildingEnum), position, level, size)
		else self:_createGridModel(CONFIG.CREATE_BUILDING_TEMPLATE, position, cells)
	if building then
		building.Parent = model
	end
	if (record[FIELD.EndTime] or 0) ~= 0 then
		local scaffold: Model? = self:_createGridModel(CONFIG.UPGRADE_BUILDING_TEMPLATE, position, cells)
		if scaffold then
			scaffold.Parent = model
		end
	end
	Motion.add(model)
	return model
end

-- ── เซฟ → จอ ─────────────────────────────────────────────────────

function BuildingController:_moveModel(model: Model, gridx: number, gridz: number, size: BuildingConfig.Dimensions)
	standOn(model, self._GridController:GridCoordsToWorld(gridx, gridz, size.Length, size.Width))
end

-- ทำให้ตึกบนจอตรงกับ record (nil = ไม่มีตึกนี้แล้ว) เรียกซ้ำด้วยข้อมูลเดิมได้
function BuildingController:Apply(buildingId: string, record: BaseStats.Record?)
	local old = self._BuildingStore:GetBuildingData(buildingId)
	local keepsModel, keepsPlace = false, false
	if old and record then
		keepsModel = old.BuildingLevel == record[FIELD.BuildingLevel] and old.EndTime == record[FIELD.EndTime]
		keepsPlace = old.Gridx == record[FIELD.Gridx] and old.Gridz == record[FIELD.Gridz]
	end

	local isDragged = self:_isDragged(buildingId)
	if isDragged and not (keepsModel and keepsPlace) then
		self:_cancelMove()
		isDragged = false
	end

	local model: Model? = nil
	if old then
		local size = BuildingConfig:GetBuildingDimensionByEnum(old.BuildingEnum)
		if size then
			self._GridController:SetOccupied(old.Gridx, old.Gridz, size.Length, size.Width, false)
		end
		self._BuildingStore:RemoveBuilding(buildingId)
		if keepsModel then
			model = old.BuildingModel
		elseif old.BuildingModel then
			self._BuilderHutController:BuildingComplated(old.BuildingModel)
			old.BuildingModel:Destroy()
		end
	end
	if not record then
		self._row[buildingId] = nil
		return
	end

	local gridx, gridz, buildingEnum = record[FIELD.Gridx], record[FIELD.Gridz], record[FIELD.BuildingEnum]
	local level, endTime = record[FIELD.BuildingLevel], record[FIELD.EndTime]
	local size = BuildingConfig:GetBuildingDimensionByEnum(buildingEnum)
	if not size then
		warn(`[BuildingController] {buildingId} has unknown building enum {buildingEnum}`)
		return
	end

	self._GridController:SetOccupied(gridx, gridz, size.Length, size.Width, true)
	if model then
		if not isDragged then
			self:_moveModel(model, gridx, gridz, size)
		end
	else
		model = self:CreateModel(record)
		if model then
			model.Name = buildingId
			model.Parent = self._BuildingFolder
			if level > 0 and model.PrimaryPart and GameEnum:GetBuildingTypeById(buildingEnum) == "ArmyCamp" then
				Sounds.campfire(model.PrimaryPart)
			end
			if endTime ~= 0 then
				local nextLevel = BuildingConfig:GetBuildingDataByEnum(buildingEnum, level + 1)
				local duration = if nextLevel then nextLevel.UpgradeTime else 0
				self._BuilderHutController:RegisterBuildingProgressBar(model, endTime, endTime - duration)
			end
		end
	end
	self._BuildingStore:AddBuilding(
		buildingId,
		gridx,
		gridz,
		buildingEnum,
		level,
		endTime,
		record[FIELD.LastCollectedTime],
		model
	)

	-- กรอบกับลูกศรหายไปกับโมเดลเก่าแล้ว
	if self._row[buildingId] and not keepsModel then
		self:_frameWall(buildingId)
	end
	if self._indicatorOf == buildingId and not keepsModel then
		self:_createMoveIndicator(buildingId)
	end

	-- กำแพงที่เพิ่งขอไปขึ้นแล้ว: ให้วางชิ้นถัดไปต่อเลย
	local last = self._lastWall
	local isHome = self._BuildingFolder.Parent ~= nil
	if isHome and not old and last and last.Gridx == gridx and last.Gridz == gridz and not self._session then
		EventBus:Emit(Events.LOCAL_WALL_PLACED, GameEnum:GetBuildingTypeById(buildingEnum))
	end
end

-- ตึกหลังหนึ่งเปลี่ยนไปต่อหน้าผู้เล่น: แสงและเสียงบอกว่าเกิดอะไรขึ้น (record = nil: เก็บกวาดไปแล้ว)
function BuildingController:_announce(buildingId: string, old: any, record: BaseStats.Record?)
	if not self._BuildingFolder.Parent then
		return -- ไม่อยู่บ้าน
	end
	local current: any = record
		or { old.Gridx, old.Gridz, old.BuildingEnum, old.BuildingLevel, old.EndTime, old.LastCollectedTime }
	local gridx, gridz = current[FIELD.Gridx], current[FIELD.Gridz]
	local size = BuildingConfig:GetBuildingDimensionByEnum(current[FIELD.BuildingEnum])
	if not size then
		return
	end

	if not record then
		local center = self._GridController:GridCoordsToWorld(gridx, gridz, size.Length, size.Width)
		Effects.burst(self._BuildingFolder, center, size.Length * CONFIG.CELL_SIZE, CONFIG.CLEARED_COLOR)
		if BuildingConfig:GetBuildingDataByEnum(current[FIELD.BuildingEnum], 1).Moonstones then
			CombatEffects.loot("Moonstones", center)
			Sounds.play("Dig")
		else
			Sounds.play("Clear")
		end
	elseif not old or old.Gridx ~= gridx or old.Gridz ~= gridz then
		Sounds.play("Place")
	elseif old.BuildingLevel < record[FIELD.BuildingLevel] then
		CombatEffects.levelUp(self._BuildingStore:GetBuildingData(buildingId).BuildingModel)
		Sounds.play("Done")
	elseif
		old.LastCollectedTime ~= record[FIELD.LastCollectedTime]
		and os.clock() - self._collectedAt < CONFIG.COLLECT_SECONDS
	then
		local mine = BaseStats.Mine(record, 0)
		if mine then
			CombatEffects.loot(mine.Resource, self._BuildingStore:GetBuildingData(buildingId).BuildingModel)
		end
		Sounds.play("Collect")
	end
end

-- ต้องรู้ทั้งเซฟและที่ตั้งของฐานจึงจะวาดได้ ไม่แน่ว่าอะไรมาก่อน จึงเรียกจากทั้งสองทาง
function BuildingController:_applyAll()
	local buildings: BaseStats.Buildings? = self._PlayerDataController:Get("PlayerBuildings")
	if not buildings or not self._PlayerFolder then
		return
	end
	for buildingId: any in table.clone(self._BuildingStore:GetBuildings()) do
		if not buildings[buildingId] and buildingId ~= CONFIG.PREVIEW_ID then
			self:Apply(buildingId, nil :: any)
		end
	end
	for buildingId, record in buildings do
		self:Apply(buildingId, record)
	end
end

-- ── วางและย้าย ───────────────────────────────────────────────────

function BuildingController:_removeMoveIndicator()
	if self._moveIndicator then
		self._moveIndicator:Destroy()
		self._moveIndicator = nil
	end
	self._indicatorOf = nil :: string?
end

-- ลูกศรรอบทุกหลังที่ไปด้วยกันกับหลังนี้ (กำแพงทั้งแถว) อยู่ในโมเดลของหลังนี้ ลากไปไหนก็ตาม
function BuildingController:_createMoveIndicator(buildingId: string)
	self:_removeMoveIndicator()
	local building = self._BuildingStore:GetBuildingData(buildingId)
	local size = building and BuildingConfig:GetBuildingDimensionByEnum(building.BuildingEnum)
	local model = building and building.BuildingModel
	if not size or not model or BuildingConfig:GetCategoryByEnum(building.BuildingEnum) == "Obstacle" then
		return
	end

	local low, high = model:GetPivot().Position, model:GetPivot().Position
	local session: Session? = self._session
	local function include(other: Model)
		low, high = low:Min(other:GetPivot().Position), high:Max(other:GetPivot().Position)
	end
	if session and self:_isDragged(buildingId) then
		for _, part in session.Parts do
			include(part.Model)
		end
	elseif self._row[buildingId] then
		for id in self._row do
			include(self._BuildingStore:GetBuildingData(id).BuildingModel)
		end
	end

	local center = (low + high) / 2
	local indicator = self:_createGridModel(CONFIG.MOVE_INDICATOR_TEMPLATE, center, size.Length * size.Width)
	if not indicator then
		return
	end
	-- แม่แบบมีลูกศรสี่ทิศรอบหนึ่งหลัง: ดันแต่ละอันออกไปที่ปลายแถวฝั่งของมัน
	local reach = (high - low) / 2
	for _, arrow in indicator:GetChildren() do
		if arrow:IsA("BasePart") then
			local x, z = arrow.Position.X - center.X, arrow.Position.Z - center.Z
			arrow.CFrame += if math.abs(x) > math.abs(z)
				then Vector3.new(reach.X * math.sign(x), 0, 0)
				else Vector3.new(0, 0, reach.Z * math.sign(z))
		end
	end
	indicator.Parent = model
	self._moveIndicator = indicator
	self._indicatorOf = buildingId
end

-- สีลายพื้น (และกรอบของแถวที่เลือก): เขียว = วางได้, แดง = วางไม่ได้, nil = สีปกติ
local function paint(parts: { Part }, canPlace: boolean?)
	local color = if canPlace then Color3.new(0, 1, 0) else Color3.new(1, 0, 0)
	for _, part in parts do
		local footPrint = part.Model.PrimaryPart :: BasePart
		local ground = if canPlace == nil then CONFIG.DEFAULT_FOOTPRINT_COLOR else color
		local texture = footPrint:FindFirstChild("Texture") :: Texture?
		if texture then
			texture.Color3 = ground
		else
			footPrint.Color = ground
		end
		local frame = part.Model:FindFirstChildOfClass("SelectionBox")
		if frame then
			frame.Color3 = if canPlace == nil then CONFIG.ROW_COLOR else color
		end
	end
end

function BuildingController:_startPlacement(buildingType: string)
	self:_stopPlacement()
	self:SelectRow(nil)
	local size = BuildingConfig:GetBuildingDimensions(buildingType)
	if not size then
		warn(`[BuildingController] Building config with id {buildingType} not found in BuildingConfig`)
		return
	end

	-- เริ่มที่ช่องว่างใกล้กลางจอ จากนี้ผู้เล่นลากเอง
	local buildingEnum = GameEnum:GetBuildingTypeIdByName(buildingType)
	local near = self._CameraController:GetFocus()
	local last: LastWall? = self._lastWall
	if last and BuildingConfig:GetCategoryByEnum(buildingEnum) == "Wall" then
		near = self._GridController:GridCoordsToWorld(last.Gridx + last.StepX, last.Gridz + last.StepZ, 1, 1)
	end
	local gridx, gridz = self._GridController:FindFreeSpot(near, size.Length, size.Width)
	local model = self:CreateModel({ gridx, gridz, buildingEnum, CONFIG.PREVIEW_LEVEL, 0, 0 })
	if not model then
		warn(`[BuildingController] Failed to build placement preview for {buildingType}`)
		return
	end
	model.Name = CONFIG.PREVIEW_ID
	model.Parent = self._BuildingFolder
	Effects.range(model, buildingEnum, CONFIG.PREVIEW_LEVEL)

	-- อยู่ใน store ด้วย จะได้จับลากได้เหมือนตึกจริง
	self._BuildingStore:AddBuilding(CONFIG.PREVIEW_ID, gridx, gridz, buildingEnum, CONFIG.PREVIEW_LEVEL, 0, 0, model)
	self._session = {
		BuildingId = CONFIG.PREVIEW_ID,
		BuildingEnum = buildingEnum,
		Size = size,
		Gridx = gridx,
		Gridz = gridz,
		CanPlace = false,
		Parts = { { BuildingId = CONFIG.PREVIEW_ID, Model = model, X = 0, Z = 0 } },
	}
	self:_createPlaceButtons(model)
	self:_moveTo(gridx, gridz)
end

function BuildingController:_createPlaceButtons(model: Model)
	local canvas = Ui.billboard(
		Player:WaitForChild("PlayerGui"), -- อยู่ที่อื่นจะกดไม่ได้
		"PlaceButtons",
		model:FindFirstChild(CONFIG.ATTACHMENT, true) or model.PrimaryPart,
		Vector2.new(146, 66)
	)
	local function create(name: string, icon: string, color: Color3, x: number, onClick: () -> ()): TextButton
		local button, face = Ui.button(canvas, color, 16, {
			Name = name,
			Position = UDim2.fromOffset(x, 2),
			Size = UDim2.fromOffset(66, 62),
		})
		Ui.icon(face, icon, 38, { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5) })
		Ui.pop(button, 0.6)
		button.Activated:Connect(onClick)
		return button
	end
	self._placeButtons = canvas.Parent
	create("CancelBnt", "No", Ui.COLORS.Red, 2, function()
		self:_stopPlacement()
	end)
	self._confirmButton = create("ConfirmBnt", "Yes", Ui.COLORS.Green, 78, function()
		self:_confirmPlacement()
	end)
end

-- ตึกจริงขึ้นเมื่อ server ตอบกลับมาเป็นตึกใหม่ในเซฟ ถ้าไม่ได้จะมีข้อความบอกเหตุผล
function BuildingController:_confirmPlacement()
	local session: Session? = self._session
	if not session or session.BuildingId ~= CONFIG.PREVIEW_ID then
		return
	end
	if not session.CanPlace then
		Ui.toast("You can't build there")
		return
	end
	local last = session.Parts[#session.Parts]
	local toX, toZ = session.Gridx + last.X, session.Gridz + last.Z
	EventBus:Emit(Events.C2S_PLAYER_REQUEST_PLACE, {
		Gridx = session.Gridx,
		Gridz = session.Gridz,
		BuildingEnum = session.BuildingEnum,
		ToX = toX,
		ToZ = toZ,
	})
	self:_stopPlacement()

	if BuildingConfig:GetCategoryByEnum(session.BuildingEnum) == "Wall" then
		local stepX, stepZ = math.sign(last.X), math.sign(last.Z)
		if #session.Parts == 1 then
			stepX, stepZ = 1, 0
			local before = self._lastWall
			if before and math.abs(toX - before.Gridx) + math.abs(toZ - before.Gridz) == 1 then
				stepX, stepZ = toX - before.Gridx, toZ - before.Gridz -- ไปต่อทางเดิม
			end
		end
		self._lastWall = { Gridx = toX, Gridz = toZ, StepX = stepX, StepZ = stepZ }
	end
end

function BuildingController:_stopPlacement()
	local session: Session? = self._session
	if not session then
		return
	end
	if session.BuildingId ~= CONFIG.PREVIEW_ID then
		self:_cancelMove()
		return
	end
	self._session = nil
	local buttons: Instance? = self._placeButtons
	if buttons then
		buttons:Destroy()
	end
	self._placeButtons, self._confirmButton = nil, nil
	self:_removeMoveIndicator()
	self._BuildingStore:RemoveBuilding(CONFIG.PREVIEW_ID)
	for _, part in session.Parts do
		part.Model:Destroy()
	end
	Ui.refreshSoon()
end

-- ── กำแพงทั้งแถว ─────────────────────────────────────────────────

-- กำแพงใหม่ที่กำลังเลือกที่วางมีกี่ชิ้น; 0 = ไม่ได้กำลังวางกำแพง
function BuildingController:CountNewWalls(): number
	local session: Session? = self._session
	local isNewWall = session
		and session.BuildingId == CONFIG.PREVIEW_ID
		and BuildingConfig:GetCategoryByEnum(session.BuildingEnum) == "Wall"
	return if session and isNewWall then #session.Parts else 0
end

-- กำแพงใหม่ยาวจากชิ้นแรกไปถึงช่องนี้ ตามแนวที่ไกลกว่า เท่าที่จำนวนกับเงินพอ
function BuildingController:_stretchTo(gridx: number, gridz: number)
	local session: Session? = self._session
	if not session or self:CountNewWalls() == 0 then
		return
	end
	local x, z = gridx - session.Gridx, gridz - session.Gridz
	if math.abs(x) >= math.abs(z) then
		z = 0
	else
		x = 0
	end

	local buildings: BaseStats.Buildings = self._PlayerDataController:Get("PlayerBuildings")
	local buildingType = GameEnum:GetBuildingTypeById(session.BuildingEnum)
	local cost: any = BuildingConfig:GetUpgradeCost(session.BuildingEnum, CONFIG.PREVIEW_LEVEL)
	local room = TownHallConfig.MaxCount(buildingType, BaseStats.LevelOf(buildings, "Nexus"))
		- BaseStats.Count(buildings, buildingType)
	local most = math.max(1, math.min(room, Ui.money[cost.Resource] // cost.Amount))
	local count = math.abs(x + z) + 1
	if count > most then
		Ui.toast(`You can build {most} more now`)
		count = most
	end

	self:_removeMoveIndicator() -- อยู่ในชิ้นแรก ไม่งั้นโคลนติดไปด้วย
	for index = #session.Parts, count + 1, -1 do
		session.Parts[index].Model:Destroy()
		session.Parts[index] = nil
	end
	for index = 1, count do
		if not session.Parts[index] then
			local model = session.Parts[1].Model:Clone()
			model.Parent = self._BuildingFolder
			session.Parts[index] = { BuildingId = CONFIG.PREVIEW_ID, Model = model, X = 0, Z = 0 }
		end
		local part = session.Parts[index]
		part.X, part.Z = (index - 1) * math.sign(x), (index - 1) * math.sign(z)
	end
	self:_moveTo(session.Gridx, session.Gridz)
	self:_createMoveIndicator(CONFIG.PREVIEW_ID)
	local last = session.Parts[count].Model
	local buttons: any = self._placeButtons
	buttons.Adornee = last:FindFirstChild(CONFIG.ATTACHMENT, true) or last.PrimaryPart
	Ui.refreshSoon()
end

function BuildingController:_isDragged(buildingId: string): boolean
	local session: Session? = self._session
	for _, part in (if session then session.Parts else {}) :: { Part } do
		if part.BuildingId == buildingId then
			return true
		end
	end
	return false
end

-- กำแพงในแถวที่เลือกไว้; ว่าง = ไม่ได้เลือกแถว
function BuildingController:GetRow(): { [string]: true }
	return self._row
end

function BuildingController:_frameWall(buildingId: string)
	local building: any = self._BuildingStore:GetBuildingData(buildingId)
	Ui.new("SelectionBox", building.BuildingModel, {
		-- ไม่ใช่ทั้งโมเดล: ลูกศรตอนลากอยู่ในนั้นด้วย กรอบจะโตตาม
		Adornee = building.BuildingModel:FindFirstChild(tostring(building.BuildingLevel)),
		Color3 = CONFIG.ROW_COLOR,
		LineThickness = 0.12,
	})
end

-- เลือกทั้งแถวที่กำแพงหลังนี้อยู่; nil = เลิกเลือก
function BuildingController:SelectRow(buildingId: string?)
	for id in self._row do
		local building = self._BuildingStore:GetBuildingData(id)
		local model = building and building.BuildingModel
		local frame = model and model:FindFirstChildOfClass("SelectionBox")
		if frame then
			frame:Destroy()
		end
	end
	self._row = {}
	if not buildingId then
		return
	end

	for _, id in BaseStats.WallRow(self._PlayerDataController:Get("PlayerBuildings"), buildingId) do
		self._row[id] = true
		self:_frameWall(id)
	end
	self:_createMoveIndicator(buildingId)
	Ui.toast("Hold the row and drag it")
	Ui.refreshSoon()
end

-- หมุนแถวที่เลือกไว้ 90 องศารอบหลังนี้
function BuildingController:TurnRow(buildingId: string)
	self:MoveBuilding(buildingId)
	local session: Session? = self._session
	if not session then
		return
	end
	session.IsTurned = true
	for _, part in session.Parts do
		part.X, part.Z = -part.Z, part.X
	end
	self:_moveTo(session.Gridx, session.Gridz)
	if session.CanPlace then
		self:_confirmMove()
		self:_createMoveIndicator(buildingId)
	else
		self:_cancelMove()
		Ui.toast("There is no room to turn it here")
	end
end

function BuildingController:MoveBuilding(buildingId: string)
	self:_stopPlacement()
	local building = self._BuildingStore:GetBuildingData(buildingId)
	local size = building and BuildingConfig:GetBuildingDimensionByEnum(building.BuildingEnum)
	if not building or not size or not building.BuildingModel then
		warn(`[BuildingController] {buildingId} cannot be moved`)
		return
	end
	if BuildingConfig:GetCategoryByEnum(building.BuildingEnum) == "Obstacle" then
		return
	end

	local parts: { Part } = {}
	local ignoreCells: { [string]: true } = {}
	local ids: { [string]: true } = if self._row[buildingId] then self._row else { [buildingId] = true }
	for id in ids do
		local other: any = self._BuildingStore:GetBuildingData(id)
		table.insert(parts, if id == buildingId then 1 else #parts + 1, {
			BuildingId = id,
			Model = other.BuildingModel,
			X = other.Gridx - building.Gridx,
			Z = other.Gridz - building.Gridz,
		})
		for cell in self._GridController:GetCells(other.Gridx, other.Gridz, size.Length, size.Width) do
			ignoreCells[cell] = true
		end
	end
	self._session = {
		BuildingId = buildingId,
		BuildingEnum = building.BuildingEnum,
		Size = size,
		Gridx = building.Gridx,
		Gridz = building.Gridz,
		CanPlace = true,
		Parts = parts,
		IgnoreCells = ignoreCells,
	}
end

function BuildingController:_moveTo(gridx: number, gridz: number)
	local session: Session? = self._session
	if not session then
		return
	end
	local size = session.Size
	session.Gridx, session.Gridz = gridx, gridz
	session.CanPlace = true
	for _, part in session.Parts do
		local x, z = gridx + part.X, gridz + part.Z
		session.CanPlace = session.CanPlace
			and self._GridController:CanPlaceAt(x, z, size.Length, size.Width, session.IgnoreCells)
		self:_moveModel(part.Model, x, z, size)
	end
	paint(session.Parts, session.CanPlace)
	local confirm: TextButton? = self._confirmButton
	if confirm then
		Ui.paint(confirm, if session.CanPlace then Ui.COLORS.Green else Ui.COLORS.Off)
	end
end

-- center = กลางตึกที่อยากให้อยู่
function BuildingController:_updateMovePreview(center: Vector3)
	local session: Session? = self._session
	if session then
		self:_moveTo(
			self._GridController:GetFootPrintStart(center + HALF_CELL, session.Size.Length, session.Size.Width)
		)
	end
end

-- ปล่อยมือจากตึกที่ลาก; โมเดลรออยู่ที่ใหม่จนกว่า server จะตอบตำแหน่งจริงกลับมา
function BuildingController:_confirmMove()
	local session: Session? = self._session
	if not session or session.BuildingId == CONFIG.PREVIEW_ID then
		return
	end
	local building = self._BuildingStore:GetBuildingData(session.BuildingId)
	local hasMoved = building
		and (building.Gridx ~= session.Gridx or building.Gridz ~= session.Gridz or session.IsTurned)
	if not hasMoved or not session.CanPlace then
		self:_cancelMove()
		return
	end
	self._session = nil
	paint(session.Parts, nil)
	local others = {}
	for index = 2, #session.Parts do
		table.insert(others, session.Parts[index].BuildingId)
	end
	EventBus:Emit(Events.C2S_UPDATE_BUILDING_POSITION, {
		BuildingId = session.BuildingId,
		Gridx = session.Gridx,
		Gridz = session.Gridz,
		Others = others,
		IsTurned = session.IsTurned,
	})
end

function BuildingController:_cancelMove()
	local session: Session? = self._session
	if not session or session.BuildingId == CONFIG.PREVIEW_ID then
		return
	end
	self._session = nil
	paint(session.Parts, nil)
	for _, part in session.Parts do
		local building = self._BuildingStore:GetBuildingData(part.BuildingId)
		if building then
			self:_moveModel(part.Model, building.Gridx, building.Gridz, session.Size)
		end
	end
end

function BuildingController:Init()
	self._BuildingFolder = Instance.new("Folder")
	self._BuildingFolder.Name = "Buildings"
	self._BuildingTemplate = ReplicatedStorage:WaitForChild("Assets"):WaitForChild("Structure")
end

function BuildingController:Start()
	EventBus:On(Events.LOCAL_FOLDER_READY, function(data)
		self._PlayerFolder = data.Folder
		self:ShowAllBuilding()
		self:_applyAll()
	end)

	EventBus:On(Events.LOCAL_TEST_BUILDING, function(building: string?)
		self:_stopPlacement()
		self:_removeMoveIndicator()
		if building and building ~= "" then
			self:_startPlacement(building)
			self:_createMoveIndicator(CONFIG.PREVIEW_ID)
		end
	end)

	EventBus:On(Events.LOCAL_PLAYER_CLICK_BUILDING, function(buildingId: string)
		self._isPreviewPressed = buildingId == CONFIG.PREVIEW_ID
		if not self._row[buildingId] then
			self:SelectRow(nil)
		end
		self:_createMoveIndicator(buildingId)
	end)

	EventBus:On(Events.LOCAL_GROUND_TAP, function(position: Vector3)
		if not self._isPreviewPressed then -- แตะกำแพงใหม่เอง: จุดนี้คือพื้นข้างหลังมัน
			self:_stretchTo(self._GridController:GetFootPrintStart(position + HALF_CELL))
		end
	end)

	EventBus:On(Events.C2S_PLAYER_CLICK_COLLECTOR, function()
		self._collectedAt = os.clock()
	end)

	EventBus:On(Events.LOCAL_MOVE_BUILDING, function(buildingId: string?)
		if buildingId == CONFIG.PREVIEW_ID then
			return
		end
		self._isPreviewPressed = false
		self:_cancelMove()
		if buildingId == nil or buildingId == "" then
			self:SelectRow(nil)
			if not self._session then
				self:_removeMoveIndicator()
			end
			return
		end
		self:MoveBuilding(buildingId)
		if self._session then
			self:_createMoveIndicator(buildingId)
		end
	end)

	EventBus:On(Events.LOCAL_MOVE_BUILDING_UPDATE, function(center: Vector3)
		self:_updateMovePreview(center)
	end)

	EventBus:On(Events.LOCAL_MOVE_BUILDING_CONFIRM, function()
		self:_confirmMove()
	end)

	EventBus:On(Events.LOCAL_MODE_CHANGED, function(mode)
		if mode == "OwnHome" then
			self:ShowAllBuilding()
		else
			self:_stopPlacement()
			self:SelectRow(nil)
			self:_removeMoveIndicator()
			self:HideAllBuilding()
		end
	end)

	EventBus:On(Events.LOCAL_DATA_CHANGED, function(change)
		local buildingId = string.match(change.Key, "^PlayerBuildings%.(.+)$")
		if buildingId and self._PlayerFolder then
			local old = self._BuildingStore:GetBuildingData(buildingId)
			self:Apply(buildingId, change.Value)
			if old or change.Value then
				self:_announce(buildingId, old, change.Value)
			end
		elseif change.Key == "PlayerBuildings" then
			self:_applyAll()
		end
	end)
end

return BuildingController.new()
