--!strict
-- ทหารที่ฝึกเสร็จแล้วยืนล้อมกองไฟของ Army Camp ตอนเราอยู่บ้าน เป็นแค่ภาพ: กองทัพจริงคือ Troops ในเซฟ
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Army = require(ReplicatedStorage.Shared.Army)
local BaseStats = require(ReplicatedStorage.Shared.BaseStats)
local Events = require(ReplicatedStorage.Shared.Events)
local GameEnum = require(ReplicatedStorage.Shared.GameEnum)
local Simulation = require(ReplicatedStorage.Shared.Simulation)
local UnitConfig = require(ReplicatedStorage.Shared.UnitConfig)
local EventBus = require(ReplicatedStorage.SystemsShared.EventBus)
local CombatEffects = require(ReplicatedStorage.Utils.CombatEffects)
local Sounds = require(ReplicatedStorage.Utils.Sounds)

local FIELD = BaseStats.FIELD

-- โมเดลของค่ายเว้นวงรอบกองไฟไว้ให้ และปูเสื่อไว้ตรงที่เหล่านี้
local SEATS = 8
local SEAT_ANGLE = 360 / SEATS
local RADIUS = 4.6 --stud
local FLOOR = 0.3 --stud
local FLY_HEIGHT = 5 --stud
local FIRST_ANGLE = 45 -- คนแรกหันหน้าเข้าหากล้อง คนต่อไปต่อออกไปสองข้างสลับกัน

type Arc = { Left: number, Right: number } -- องศาที่มีคนยืนแล้ว
type Seat = { Camp: number, UnitEnum: number, Angle: number }
type Camper = { Kind: string, Model: Model, Offset: CFrame }
type Camp = { Place: CFrame?, Campers: { Camper } }

local CampTroopController = {}
CampTroopController.__index = CampTroopController
function CampTroopController.new()
	local self = setmetatable({}, CampTroopController)
	self._PlayerDataController = nil
	self._GridController = nil
	self._BuildingStore = nil
	self._UnitController = nil
	self._home = nil :: Folder? -- nil = ไม่ได้อยู่บ้าน
	self._camps = {} :: { [string]: Camp } -- key = BuildingId
	self._arrival = nil :: any -- เธรดที่รอตัวถัดไปฝึกเสร็จ
	return self
end

function CampTroopController:SetDependencies(locator)
	self._PlayerDataController = locator:Get("PlayerDataController")
	self._GridController = locator:Get("GridController")
	self._BuildingStore = locator:Get("BuildingStore")
	self._UnitController = locator:Get("UnitController")
end

-- ตัวใหญ่หรือมีปีกกินที่หลายเสื่อ
local function widthOf(unitData: any): number
	local space = unitData.Space or 1
	return if space >= 10 then 3 elseif space >= 5 or unitData.IsFlying then 2 else 1
end

local function sit(arc: Arc, width: number): number
	local half = width * SEAT_ANGLE / 2
	if arc.Left == arc.Right then
		arc.Left, arc.Right = FIRST_ANGLE - half, FIRST_ANGLE + half
		return FIRST_ANGLE
	elseif FIRST_ANGLE - arc.Left <= arc.Right - FIRST_ANGLE then
		arc.Left -= half * 2
		return arc.Left + half
	end
	arc.Right += half * 2
	return arc.Right - half
end

-- ใครยืนตรงไหน: ชนิดละตัววนไปจนเต็มหรือหมด จะได้เห็นครบทุกชนิด ค่ายที่ว่างกว่าได้ก่อน
local function seatAll(ready: { [number]: number }, camps: number): { Seat }
	local seats: { Seat } = {}
	local arcs: { Arc } = {}
	for index = 1, camps do
		arcs[index] = { Left = FIRST_ANGLE, Right = FIRST_ANGLE }
	end
	local isAnySeated = camps > 0
	while isAnySeated do
		isAnySeated = false
		for _, unitEnum in UnitConfig.ALL do
			local unitData: any = UnitConfig:GetUnitData(GameEnum:GetUnitTypeById(unitEnum))
			if (ready[unitEnum] or 0) == 0 or unitData.Spell then
				continue
			end
			local camp = 1
			for index, arc in arcs do
				if arc.Right - arc.Left < arcs[camp].Right - arcs[camp].Left then
					camp = index
				end
			end
			local arc, width = arcs[camp], widthOf(unitData)
			if arc.Right - arc.Left + width * SEAT_ANGLE <= 360 then
				ready[unitEnum] -= 1
				table.insert(seats, { Camp = camp, UnitEnum = unitEnum, Angle = sit(arc, width) })
				isAnySeated = true
			end
		end
	end
	return seats
end

-- ตัวที่ยืนอยู่แล้วใช้ต่อ ท่าจะได้ไม่เริ่มใหม่ทั้งค่ายทุกครั้งที่มีคนมาเพิ่ม
function CampTroopController:_draw(save: any, now: number): { Camper }
	local standing: { [string]: { Model } } = {}
	for _, camp: Camp in self._camps do
		for _, camper in camp.Campers do
			standing[camper.Kind] = standing[camper.Kind] or {}
			table.insert(standing[camper.Kind], camper.Model)
		end
	end
	self._camps = {}

	local ids: { string } = {}
	local buildings: BaseStats.Buildings = if save and self._home then save.PlayerBuildings else {}
	for buildingId, record in buildings do
		local buildingType = GameEnum:GetBuildingTypeById(record[FIELD.BuildingEnum])
		if buildingType == "ArmyCamp" and record[FIELD.BuildingLevel] > 0 then
			table.insert(ids, buildingId)
			self._camps[buildingId] = { Place = nil, Campers = {} }
		end
	end
	table.sort(ids)

	local newcomers: { Camper } = {}
	local ready = if save then Army.CountReady(save.Troops, now) else {}
	for _, seat in seatAll(ready, #ids) do
		local unitType = GameEnum:GetUnitTypeById(seat.UnitEnum)
		local level = Army.LevelOf(save.TroopLevels, seat.UnitEnum, now)
		local kind = `{unitType} {level}`
		local model: Model? = if standing[kind] then table.remove(standing[kind], 1) else nil
		local height = if (UnitConfig:GetUnitData(unitType) :: any).IsFlying then FLY_HEIGHT else FLOOR
		local camper: Camper = {
			Kind = kind,
			Model = model or self._UnitController:GetUnit(unitType, level),
			Offset = CFrame.Angles(0, math.rad(seat.Angle), 0) * CFrame.new(0, height, RADIUS),
		}
		if not model then
			camper.Model.Name = "Camper"
			camper.Model.Parent = self._home
			self._UnitController:PlayAnimation(camper.Model, Simulation.UNIT_STATE.IDLE)
			table.insert(newcomers, camper)
		end
		table.insert(self._camps[ids[seat.Camp]].Campers, camper)
	end
	for _, models in standing do
		for _, model in models do
			self._UnitController:RecycleUnit(model)
		end
	end
	return newcomers
end

-- ทุกเฟรม: ลากค่ายไปไหน คนรอบกองไฟไปด้วย
function CampTroopController:_follow()
	for buildingId, camp: Camp in self._camps do
		local building = self._BuildingStore:GetBuildingData(buildingId)
		local model: Model? = if building then building.BuildingModel else nil
		local base = if model then model.PrimaryPart else nil
		local place = if model and base then model:GetPivot() * CFrame.new(0, -base.Size.Y / 2, 0) else camp.Place
		if place and place ~= camp.Place then
			camp.Place = place
			for _, camper in camp.Campers do
				camper.Model:PivotTo(place * camper.Offset)
			end
		end
	end
end

function CampTroopController:_refresh(isArrival: boolean?)
	local save: any, now = self._PlayerDataController:GetAll(), workspace:GetServerTimeNow()
	local newcomers = self:_draw(save, now)
	self:_follow()

	local waiting: any = self._arrival
	if waiting then
		task.cancel(waiting)
	end
	local nextAt = math.huge -- ฝึกเสร็จเองตามเวลา ไม่มีใครส่งข่าวมาบอก
	for _, troop in if save then save.Troops else {} do
		if troop.DoneAt > now then
			nextAt = math.min(nextAt, troop.DoneAt)
		end
	end
	self._arrival = if self._home and nextAt < math.huge
		then task.delay(nextAt - now, function()
			self._arrival = nil
			self:_refresh(true)
		end)
		else nil
	if isArrival and self._home then
		for _, camper in newcomers do
			CombatEffects.deploy(camper.Model)
		end
		if nextAt == math.huge then
			Sounds.play("ArmyReady")
		end
	end
end

-- เปลี่ยนหลายอย่างพร้อมกัน: ทำครั้งเดียว และหลังจาก BuildingController วาดค่ายใหม่แล้ว
function CampTroopController:_refreshSoon()
	if not self._isWaiting then
		self._isWaiting = true
		task.defer(function()
			self._isWaiting = false
			self:_refresh()
		end)
	end
end

function CampTroopController:Start()
	EventBus:On(Events.LOCAL_FOLDER_READY, function(data)
		self._home = data.Folder
		self:_refreshSoon()
	end)
	EventBus:On(Events.LOCAL_DATA_CHANGED, function(change)
		if string.find(change.Key, "^PlayerBuildings") or string.find(change.Key, "^Troop") then
			self:_refreshSoon()
		end
	end)
	EventBus:On(Events.LOCAL_MODE_CHANGED, function(mode)
		self._home = if mode == "OwnHome" then self._GridController:GetPlayerFolder() else nil
		self:_refresh()
	end)
	RunService.PreRender:Connect(function()
		self:_follow()
	end)
end

return CampTroopController.new()
