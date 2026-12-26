--!strict
--[[
    ตึกของผู้เล่น: วาง ย้าย อัปเกรด ก่อสร้างเสร็จ รวมถึงต้นไม้กับหินที่งอกเองและเก็บกวาดได้
    server เป็นคนตัดสินทุกอย่างแล้วเขียนลงเซฟ PlayerDataService ส่งส่วนที่เปลี่ยนไปให้ client วาดตาม
]]
local Players = game:GetService("Players")
local ServerScriptService = game:GetService("ServerScriptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServiceLocator = require(ServerScriptService.Utils.ServiceLocator)
local Events = require(ReplicatedStorage.Shared.Events)
local EventBus = require(ReplicatedStorage.SystemsShared.EventBus)
local BaseStats = require(ReplicatedStorage.Shared.BaseStats)
local BuildingConfig = require(ReplicatedStorage.Shared.BuildingConfig)
local GameEnum = require(ReplicatedStorage.Shared.GameEnum)
local PlayerLevel = require(ReplicatedStorage.Shared.PlayerLevel)
local TownHallConfig = require(ReplicatedStorage.Shared.TownHallConfig)

local IdempotentGuard = require(ServerScriptService.Utils.IdempotentGuard)
local guard = IdempotentGuard.new("BuildingService")

local FIELD = BaseStats.FIELD

local CONFIG = {
	OBSTACLE_SECONDS = 1800, -- งอกใหม่หนึ่งอย่างทุกกี่วินาที แม้เจ้าของออฟไลน์
	MAX_OBSTACLES = 10,
	GROW_TRIES = 20, -- สุ่มหาที่ว่างกี่ครั้งต่ออย่าง
	ROCK_SECONDS = 4 * 3600, -- Moon Rock ก้อนใหม่ทุกเท่านี้ ถ้าก้อนเก่าขุดไปแล้ว
	MAX_OBSTACLE_GEMS = 3, -- เก็บกวาดแล้วได้ 0 ถึงเท่านี้
	ZONE_CELLS = 50, -- สุ่มที่งอกในช่องเท่านี้
}

-- สิ่งที่งอกแบบสุ่ม: ทุกอย่างในหมวด Obstacle ยกเว้น Moon Rock ที่มีเวลาของตัวเอง
local MOON_ROCK = GameEnum:GetBuildingTypeIdByName("MoonRock")
local OBSTACLES: { number } = {}
for buildingEnum = 1, GameEnum.BUILDINGS do
	if BuildingConfig:GetCategoryByEnum(buildingEnum) == "Obstacle" and buildingEnum ~= MOON_ROCK then
		table.insert(OBSTACLES, buildingEnum)
	end
end

local BuildingService = {}
BuildingService.__index = BuildingService
function BuildingService.new()
	local self = setmetatable({}, BuildingService)
	self._PlayerDataService = nil
	self._GridService = nil
	self._ResourceService = nil
	self._ExperienceService = nil
	return self
end

-- ตารางจริงในเซฟ อ่านได้อย่างเดียว แก้ผ่าน _save เท่านั้น client จะได้รู้ด้วย
function BuildingService:_buildings(player: Player): BaseStats.Buildings
	return self._PlayerDataService:Get(player, "PlayerBuildings") or {}
end

function BuildingService:_save(player: Player, buildingId: string, record: BaseStats.Record?)
	self._PlayerDataService:Set(player, `PlayerBuildings.{buildingId}`, record)
end

function BuildingService:_tell(player: Player, text: string)
	EventBus:Emit(Events.S2C_NOTICE, { Player = player, Text = text })
end

-- อยู่ในเขตและไม่ทับตึกอื่น (moving = ตึกที่กำลังย้ายไปพร้อมกัน ที่เดิมของพวกมันถือว่าว่าง)
function BuildingService:_canOccupy(
	player: Player,
	gridx: number,
	gridz: number,
	buildingEnum: number,
	moving: { [string]: true }?
): boolean
	local size = BuildingConfig:GetBuildingDimensionByEnum(buildingEnum)
	if not size or not self._GridService:IsInZone(player, gridx, gridz, size.Length, size.Width) then
		return false
	end

	for id, other in self:_buildings(player) do
		local otherSize = BuildingConfig:GetBuildingDimensionByEnum(other[FIELD.BuildingEnum])
		if
			not (moving and moving[id])
			and otherSize
			and gridx < other[FIELD.Gridx] + otherSize.Length
			and other[FIELD.Gridx] < gridx + size.Length
			and gridz < other[FIELD.Gridz] + otherSize.Width
			and other[FIELD.Gridz] < gridz + size.Width
		then
			return false
		end
	end
	return true
end

-- กติการ่วมของการสร้างและอัปเกรด: Nexus, ช่าง, เงิน (หักเป็นขั้นสุดท้าย หลังผ่านทุกเงื่อนไขแล้ว)
-- count = จำนวนตึกชนิดนี้ที่จะมี; คืนเวลาที่จะเสร็จ, nil = ไม่ได้ และบอกผู้เล่นแล้ว
function BuildingService:_startWork(player: Player, buildingEnum: number, count: number, level: number): number?
	local buildings = self:_buildings(player)
	local data = BuildingConfig:GetBuildingDataByEnum(buildingEnum, level)
	local cost = BuildingConfig:GetUpgradeCost(buildingEnum, level)
	local nexusNeeded = TownHallConfig.NexusNeeded(GameEnum:GetBuildingTypeById(buildingEnum), count, level)
	if not data or not cost or not nexusNeeded then
		self:_tell(player, "That's the limit")
		return nil
	end
	if nexusNeeded > BaseStats.LevelOf(buildings, "Nexus") then
		self:_tell(player, `You need a level {nexusNeeded} Nexus first`)
		return nil
	end
	-- งานที่เสร็จทันที (กำแพง) ไม่ใช้ช่าง
	if data.UpgradeTime > 0 and BaseStats.BusyBuilders(buildings) >= BaseStats.Builders(buildings) then
		self:_tell(player, "All builders are busy")
		return nil
	end
	if not self._PlayerDataService:Spend(player, cost.Resource, cost.Amount) then
		return nil
	end
	return os.time() + data.UpgradeTime
end

-- คืน true ถ้าวางแล้ว
function BuildingService:Place(player: Player, gridx: number, gridz: number, buildingEnum: number): boolean
	self:FinishDue(player)
	if not self:_canOccupy(player, gridx, gridz, buildingEnum) then
		self:_tell(player, "You can't build there")
		return false
	end
	local count = BaseStats.Count(self:_buildings(player), GameEnum:GetBuildingTypeById(buildingEnum))
	local endTime = self:_startWork(player, buildingEnum, count + 1, 1)
	if not endTime then
		return false
	end

	local record = { gridx, gridz, buildingEnum, 0, endTime, 0 }
	self:_add(player, BaseStats.Finish(record, os.time()) or record)
	return true
end

-- กำแพงทั้งแถว: วางทีละชิ้นจากช่องแรกไปถึงช่องสุดท้าย ชิ้นไหนวางไม่ได้ก็จบที่ตรงนั้น
function BuildingService:PlaceRow(
	player: Player,
	gridx: number,
	gridz: number,
	toX: number,
	toZ: number,
	buildingEnum: number
)
	local stepX, stepZ = math.sign(toX - gridx), math.sign(toZ - gridz)
	if stepX ~= 0 and stepZ ~= 0 then
		return -- ไม่ใช่เส้นตรง
	end
	for index = 0, math.abs(toX - gridx) + math.abs(toZ - gridz) do
		if not self:Place(player, gridx + index * stepX, gridz + index * stepZ, buildingEnum) then
			return
		end
	end
end

function BuildingService:_add(player: Player, record: BaseStats.Record)
	-- BuildingCount เดินหน้าอย่างเดียว id จึงไม่ซ้ำแม้ตึกเก่าถูกเอาออก
	local number = (self._PlayerDataService:Get(player, "BuildingCount") :: any) + 1
	self._PlayerDataService:Set(player, "BuildingCount", number)
	self:_save(player, `n{number}`, record)
end

-- ระหว่างอัปเกรดตึกยังเป็น level เดิม แต่ป้อมไม่ยิงและเหมืองไม่ผลิต; คืน true ถ้าเริ่มแล้ว
function BuildingService:Upgrade(player: Player, buildingId: string): boolean
	self:FinishDue(player)
	local record: BaseStats.Record? = self:_buildings(player)[buildingId]
	if not record or record[FIELD.EndTime] ~= 0 then
		return false
	end
	local endTime = self:_startWork(player, record[FIELD.BuildingEnum], 1, record[FIELD.BuildingLevel] + 1)
	if not endTime then
		return false
	end

	local mine = BaseStats.Mine(record, os.time())
	if mine then
		self._ResourceService:Collect(player, mine.CollectorType) -- ของที่ค้างอยู่จะได้ไม่หาย
	end
	local upgrading: BaseStats.Record = table.clone(self:_buildings(player)[buildingId] :: any)
	upgrading[FIELD.EndTime] = endTime
	self:_save(player, buildingId, BaseStats.Finish(upgrading, os.time()) or upgrading)
	return true
end

function BuildingService:FinishNow(player: Player, buildingId: string)
	local record: BaseStats.Record? = self:_buildings(player)[buildingId]
	if not record or record[FIELD.EndTime] == 0 then
		return
	end
	local now = os.time()
	if self._PlayerDataService:Spend(player, "Gems", BaseStats.FinishPrice(record[FIELD.EndTime] - now)) then
		local due = table.clone(record)
		due[FIELD.EndTime] = now
		self:_complete(player, buildingId, BaseStats.Finish(due, now) :: any)
	end
end

function BuildingService:_complete(player: Player, buildingId: string, finished: BaseStats.Record)
	self:_save(player, buildingId, finished)
	local data = BuildingConfig:GetBuildingDataByEnum(finished[FIELD.BuildingEnum], finished[FIELD.BuildingLevel])
	if data then
		self._ExperienceService:Add(player, PlayerLevel.XpForWork(data.UpgradeTime))
	end
end

local function isObstacle(record: BaseStats.Record): boolean
	return BuildingConfig:GetCategoryByEnum(record[FIELD.BuildingEnum]) == "Obstacle"
end

-- เอาต้นไม้/หินออก เสร็จทันที ไม่ใช้ช่าง
function BuildingService:Clear(player: Player, buildingId: string)
	local record = self:_buildings(player)[buildingId]
	if not record or not isObstacle(record) then
		return
	end
	local cost = BuildingConfig:GetUpgradeCost(record[FIELD.BuildingEnum], 1)
	if not cost or not self._PlayerDataService:Spend(player, cost.Resource, cost.Amount) then
		return
	end
	self:_save(player, buildingId, nil)

	local moonstones: number? = BuildingConfig:GetBuildingDataByEnum(record[FIELD.BuildingEnum], 1).Moonstones
	local resource = if moonstones then "Moonstones" else "Gems"
	local amount = moonstones or math.random(0, CONFIG.MAX_OBSTACLE_GEMS)
	if amount > 0 then
		self._PlayerDataService:Increment(player, resource, amount)
		self:_tell(player, `You found {amount} {resource}!`)
	end
	self._ExperienceService:Add(player, PlayerLevel.XP_PER_OBSTACLE)
end

-- งอกในที่ว่างที่สุ่มได้; หาไม่เจอก็ไม่งอก
function BuildingService:_grow(player: Player, buildingEnum: number)
	for _ = 1, CONFIG.GROW_TRIES do
		local gridx, gridz = math.random(0, CONFIG.ZONE_CELLS - 1), math.random(0, CONFIG.ZONE_CELLS - 1)
		if self:_canOccupy(player, gridx, gridz, buildingEnum) then
			self:_add(player, { gridx, gridz, buildingEnum, 1, 0, os.time() })
			return
		end
	end
end

-- งอกตามเวลาที่ผ่านไปตั้งแต่ครั้งก่อน
function BuildingService:GrowObstacles(player: Player)
	local now, grownAt = os.time(), self._PlayerDataService:Get(player, "ObstacleAt") or os.time()
	local due = (now - grownAt) // CONFIG.OBSTACLE_SECONDS
	if due <= 0 or not self._GridService:IsInZone(player, 0, 0, 1, 1) then
		return -- ยังไม่ถึงเวลา หรือยังไม่ได้ที่ดิน
	end
	self._PlayerDataService:Set(player, "ObstacleAt", now)

	local buildings: BaseStats.Buildings = self:_buildings(player)
	-- แบ่งวันเป็นช่วงละ ROCK_SECONDS: ช่วงใหม่ = ก้อนใหม่ จึงไม่ต้องจำเวลาของมันแยก
	if now // CONFIG.ROCK_SECONDS > grownAt // CONFIG.ROCK_SECONDS and BaseStats.Count(buildings, "MoonRock") == 0 then
		self:_grow(player, MOON_ROCK)
	end
	local count = 0
	for _, record in buildings do
		count += if isObstacle(record) then 1 else 0
	end
	for _ = 1, math.min(due, CONFIG.MAX_OBSTACLES - count) do
		self:_grow(player, OBSTACLES[math.random(#OBSTACLES)])
	end
end

-- others: ตึกอื่นที่ไปด้วยกัน (กำแพงทั้งแถว) ไปได้ทุกหลังหรือไม่ไปเลย; isTurned = ทั้งแถวหมุน 90 องศารอบหลังแรก
function BuildingService:Move(
	player: Player,
	buildingId: string,
	gridx: number,
	gridz: number,
	others: { string }?,
	isTurned: boolean?
)
	local buildings = self:_buildings(player)
	local record = buildings[buildingId]
	if not record then
		return
	end
	local moving: { [string]: true } = { [buildingId] = true }
	for _, id in (others or {}) :: { string } do
		if buildings[id] then
			moving[id] = true
		end
	end

	local canMove = true
	local moved: { [string]: BaseStats.Record } = {}
	for id in moving do
		local old: BaseStats.Record = buildings[id]
		local x, z = old[FIELD.Gridx] - record[FIELD.Gridx], old[FIELD.Gridz] - record[FIELD.Gridz]
		if isTurned then
			x, z = -z, x
			-- ตึกใหญ่กว่าหนึ่งช่องหมุนแล้วอาจทับพวกเดียวกันเอง
			canMove = canMove and BuildingConfig:GetCategoryByEnum(old[FIELD.BuildingEnum]) == "Wall"
		end
		moved[id] = table.clone(old)
		moved[id][FIELD.Gridx], moved[id][FIELD.Gridz] = gridx + x, gridz + z
		canMove = canMove
			and not isObstacle(old)
			and self:_canOccupy(player, gridx + x, gridz + z, old[FIELD.BuildingEnum], moving)
	end
	if not canMove then
		self:_tell(player, "You can't move it there")
	end
	-- เซฟแม้ไม่ได้ย้าย: client ได้ตำแหน่งจริงกลับไป ตึกที่ลากไปแล้วจะเด้งกลับ
	for id in moving do
		self:_save(player, id, if canMove then moved[id] else table.clone(buildings[id]))
	end
end

-- จบงานก่อสร้างที่ครบเวลาแล้ว รวมที่เสร็จระหว่างเจ้าของออฟไลน์
function BuildingService:FinishDue(player: Player)
	local now = os.time()
	for buildingId, record in self:_buildings(player) :: BaseStats.Buildings do
		local finished = BaseStats.Finish(record, now)
		if finished then
			self:_complete(player, buildingId, finished)
		elseif (record[FIELD.EndTime] or 0) == 0 and (record[FIELD.LastCollectedTime] or 0) == 0 then
			-- ตึกตั้งต้นของผู้เล่นใหม่ (หรือเซฟเก่าที่ยังไม่มีสองช่องนี้): เริ่มนับการผลิตตั้งแต่ตอนนี้
			local started = table.clone(record)
			started[FIELD.EndTime] = 0
			started[FIELD.LastCollectedTime] = now
			self:_save(player, buildingId, started)
		end
	end
end

function BuildingService:Init()
	if not guard:MarkInitialized() then
		return
	end

	self._PlayerDataService = ServiceLocator:Get("PlayerDataService")
	self._GridService = ServiceLocator:Get("GridService")
	self._ResourceService = ServiceLocator:Get("ResourceService")
	self._ExperienceService = ServiceLocator:Get("ExperienceService")
end

function BuildingService:Start()
	if not guard:MarkStarted() then
		return
	end

	EventBus:On(Events.C2S_PLAYER_REQUEST_PLACE, function(data)
		local toX, toZ = data.ToX or data.Gridx, data.ToZ or data.Gridz
		self:PlaceRow(data.Player, data.Gridx, data.Gridz, toX, toZ, data.BuildingEnum)
	end)

	EventBus:On(Events.C2S_UPDATE_BUILDING_POSITION, function(data)
		self:Move(data.Player, data.BuildingId, data.Gridx, data.Gridz, data.Others, data.IsTurned)
	end)

	EventBus:On(Events.C2S_BUILDING_ACTION, function(data)
		if data.Action == "Upgrade" then
			-- Others = กำแพงหลายชิ้นในครั้งเดียว จบที่ชิ้นแรกที่อัปไม่ได้: ผู้เล่นเห็นเหตุผลครั้งเดียว
			local isDone = self:Upgrade(data.Player, data.BuildingId)
			for _, id in (data.Others or {}) :: { string } do
				isDone = isDone and self:Upgrade(data.Player, id)
			end
		elseif data.Action == "FinishNow" then
			self:FinishNow(data.Player, data.BuildingId)
		elseif data.Action == "Clear" then
			self:Clear(data.Player, data.BuildingId)
		end
	end)

	task.spawn(function()
		while true do
			task.wait(1)
			for _, player in Players:GetPlayers() do
				-- แยกเธรด: เซฟหนึ่งเสียต้องไม่หยุดงานของคนอื่น
				task.spawn(function()
					self:FinishDue(player)
					self:GrowObstacles(player)
				end)
			end
		end
	end)
end

return BuildingService
