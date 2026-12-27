--!strict
-- ฮีโร่ของเราเดินเล่นรอบค่ายตอนเราอยู่บ้าน (ตัวเดียวกับที่ออกมาสู้ตอนโดนบุก: Army.Guards)
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Army = require(ReplicatedStorage.Shared.Army)
local BaseStats = require(ReplicatedStorage.Shared.BaseStats)
local Events = require(ReplicatedStorage.Shared.Events)
local GameEnum = require(ReplicatedStorage.Shared.GameEnum)
local Pathfinding = require(ReplicatedStorage.Shared.Pathfinding)
local Simulation = require(ReplicatedStorage.Shared.Simulation)
local EventBus = require(ReplicatedStorage.SystemsShared.EventBus)

local ROAM = 6 -- เดินห่างจากที่ยืนประจำได้กี่ช่อง
local REST = NumberRange.new(1, 5) -- วินาทีที่ยืนพักก่อนเดินต่อ
local MAX_STEPS = 6 -- ช่องต่อการเดินหนึ่งครั้ง
local DIRECTIONS = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } } -- ไม่เดินเฉียง จะได้ไม่ตัดมุมกำแพง

type Cell = Pathfinding.GridPosition
type Hero = {
	Model: Model,
	Level: number,
	StepTime: number, -- วินาทีต่อช่อง
	Post: Cell, -- ที่ยืนประจำข้างค่าย
	Cell: Cell,
	Thread: thread?,
}

local HomeHeroController = {}
HomeHeroController.__index = HomeHeroController
function HomeHeroController.new()
	local self = setmetatable({}, HomeHeroController)
	self._PlayerDataController = nil
	self._GridController = nil
	self._UnitController = nil
	self._home = nil :: Folder? -- nil = ไม่ได้อยู่บ้าน หรือยังไม่รู้ว่าฐานเราอยู่ตรงไหน
	self._occupied = {} :: Pathfinding.Occupied
	self._heroes = {} :: { [number]: Hero } -- key = UnitEnum
	return self
end

function HomeHeroController:SetDependencies(locator)
	self._PlayerDataController = locator:Get("PlayerDataController")
	self._GridController = locator:Get("GridController")
	self._UnitController = locator:Get("UnitController")
end

function HomeHeroController:_canStand(cell: Cell, post: Cell): boolean
	local bounds = Simulation.BOUNDS
	return math.abs(cell.GridX - post.GridX) <= ROAM
		and math.abs(cell.GridZ - post.GridZ) <= ROAM
		and math.clamp(cell.GridX, bounds.MinX, bounds.MaxX) == cell.GridX
		and math.clamp(cell.GridZ, bounds.MinZ, bounds.MaxZ) == cell.GridZ
		and not self._occupied[Pathfinding.key(cell.GridX, cell.GridZ)]
end

function HomeHeroController:_step(hero: Hero, cell: Cell)
	local from = hero.Model:GetPivot()
	local position: Vector3 = self._GridController:GridCoordsToWorld(cell.GridX, cell.GridZ, 1, 1)
	local to = CFrame.lookAt(position, position + (position - from.Position) * Vector3.new(1, 0, 1))
	hero.Cell = cell
	local startedAt = os.clock()
	local alpha = 0
	while alpha < 1 do
		task.wait()
		alpha = math.min((os.clock() - startedAt) / hero.StepTime, 1)
		hero.Model:PivotTo(from:Lerp(to, alpha) * self._UnitController:Motion(hero.Model, alpha))
	end
end

-- พัก เลือกทิศที่ว่าง เดินไปจนกว่าจะครบระยะหรือมีอะไรขวาง แล้วเริ่มใหม่ จนกว่า _remove จะหยุดให้
function HomeHeroController:_live(hero: Hero)
	while true do
		self._UnitController:PlayAnimation(hero.Model, Simulation.UNIT_STATE.IDLE)
		task.wait(REST.Min + math.random() * (REST.Max - REST.Min))

		local function ahead(direction: { number }): Cell?
			local cell = { GridX = hero.Cell.GridX + direction[1], GridZ = hero.Cell.GridZ + direction[2] }
			return if self:_canStand(cell, hero.Post) then cell else nil
		end
		local free = {}
		for _, direction in DIRECTIONS do
			if ahead(direction) then
				table.insert(free, direction)
			end
		end
		if #free == 0 then
			continue
		end
		self._UnitController:PlayAnimation(hero.Model, Simulation.UNIT_STATE.MOVING)
		local direction = free[math.random(#free)]
		for _ = 1, math.random(MAX_STEPS) do
			local cell = ahead(direction) -- ถามใหม่ทุกก้าว ระหว่างเดินอาจมีตึกมาวางขวาง
			if not cell then
				break
			end
			self:_step(hero, cell)
		end
	end
end

function HomeHeroController:_remove(unitEnum: number)
	local hero: Hero? = self._heroes[unitEnum]
	if hero then
		self._heroes[unitEnum] = nil
		task.cancel(hero.Thread :: thread)
		self._UnitController:RecycleUnit(hero.Model)
	end
end

function HomeHeroController:_add(unit: Simulation.UnitState, post: Cell)
	local model: Model = self._UnitController:GetUnit(GameEnum:GetUnitTypeById(unit.UnitEnum), unit.UnitLevel)
	model.Name = "Hero"
	model.Parent = self._home
	model:PivotTo(CFrame.new(self._GridController:GridCoordsToWorld(post.GridX, post.GridZ, 1, 1)))
	local hero: Hero = {
		Model = model,
		Level = unit.UnitLevel,
		StepTime = Simulation.STEP / Simulation.Pace(unit) / Simulation.TICKS_PER_SECOND,
		Post = post,
		Cell = post,
	}
	self._heroes[unit.UnitEnum] = hero
	hero.Thread = task.spawn(function()
		self:_live(hero)
	end)
end

-- ให้ตรงกับเซฟ: ตัวที่ยังยืนที่เดิมได้เดินต่อไป นอกนั้นเริ่มใหม่ที่ค่าย (เพิ่งปลดล็อก อัปเกรด ย้ายค่าย มีตึกมาวางทับ)
function HomeHeroController:_refresh()
	local save: any = self._PlayerDataController:GetAll()
	if not save or not self._home then
		return
	end
	local buildings: BaseStats.Buildings, now = save.PlayerBuildings, workspace:GetServerTimeNow()
	local state = Simulation.Load(buildings, Army.Guards(buildings, save, now))
	self._occupied = state.Occupied
	for _, unit in state.Guards do
		local doneAt = Army.UpgradeDoneAt(save.TroopLevels, unit.UnitEnum, now)
		if doneAt > 0 then -- อัปเกรดเสร็จตามเวลา ไม่มีใครส่งข่าวมาบอก
			task.delay(doneAt - now, function()
				self:_refreshSoon()
			end)
		end
		local hero: Hero? = self._heroes[unit.UnitEnum]
		local post = unit.Post :: Cell
		if hero and hero.Level == unit.UnitLevel and self:_canStand(hero.Cell, post) then
			hero.Post = post
		else
			self:_remove(unit.UnitEnum)
			self:_add(unit, post)
		end
	end
end

-- เปลี่ยนหลายอย่างพร้อมกัน (กำแพงทั้งแถว): ทำครั้งเดียว
function HomeHeroController:_refreshSoon()
	if not self._isWaiting then
		self._isWaiting = true
		task.defer(function()
			self._isWaiting = false
			self:_refresh()
		end)
	end
end

function HomeHeroController:Start()
	EventBus:On(Events.LOCAL_FOLDER_READY, function(data)
		self._home = data.Folder
		self:_refresh()
	end)
	EventBus:On(Events.LOCAL_DATA_CHANGED, function(change)
		if string.find(change.Key, "^PlayerBuildings") or string.find(change.Key, "^TroopLevels") then
			self:_refreshSoon()
		end
	end)
	EventBus:On(Events.LOCAL_MODE_CHANGED, function(mode)
		self._home = if mode == "OwnHome" then self._GridController:GetPlayerFolder() else nil
		for unitEnum in table.clone(self._heroes) do
			self:_remove(unitEnum)
		end
		self:_refresh()
	end)
end

return HomeHeroController.new()
