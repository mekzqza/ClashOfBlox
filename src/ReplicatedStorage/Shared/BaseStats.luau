--!strict
--[[
    ค่าของฐานที่คิดจากตึก: ไม่มีใครเก็บตัวเลขพวกนี้ซ้ำไว้ที่อื่น
    server กับ client เรียกฟังก์ชันเดียวกันจากข้อมูลเดียวกัน จึงเห็นตรงกันเสมอ
]]
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local BuildingConfig = require(ReplicatedStorage.Shared.BuildingConfig)
local GameEnum = require(ReplicatedStorage.Shared.GameEnum)

-- รูปแบบเดียวกับในเซฟ ช่องตาม FIELD
export type Record = { number }
export type Buildings = { [string]: Record }

local BaseStats = {}

BaseStats.FIELD = {
	Gridx = 1,
	Gridz = 2,
	BuildingEnum = 3,
	BuildingLevel = 4, -- 0 = กำลังสร้างครั้งแรก
	EndTime = 5, -- 0 = ว่าง, อื่นๆ = เวลาที่สร้าง/อัปเกรดเสร็จ
	LastCollectedTime = 6,
}
local GRIDX, GRIDZ = BaseStats.FIELD.Gridx, BaseStats.FIELD.Gridz
local ENUM, LEVEL, END_TIME = BaseStats.FIELD.BuildingEnum, BaseStats.FIELD.BuildingLevel, BaseStats.FIELD.EndTime
local LAST_COLLECTED = BaseStats.FIELD.LastCollectedTime

local SECONDS_PER_GEM = 60
-- ตึกที่เก็บทรัพยากรแต่ละอย่าง นอกจาก Nexus ที่เก็บได้ทุกอย่าง
local STORAGE_OF: { [string]: string } = { Crystals = "CrystalVault", Aethers = "AetherWell" }

-- เหมืองชนิดนี้ผลิตทรัพยากรอะไร
BaseStats.RESOURCE_OF = {
	CrystalCollector = "Crystals",
	AetherCollector = "Aethers",
	GemCollector = "Gems",
} :: { [string]: string }

-- ── ตึกชนิดหนึ่งในฐาน ────────────────────────────────────────────
function BaseStats.Count(buildings: Buildings, buildingType: string): number
	local count, buildingEnum = 0, GameEnum:GetBuildingTypeIdByName(buildingType)
	for _, record in buildings do
		if record[ENUM] == buildingEnum then
			count += 1
		end
	end
	return count
end

-- level สูงสุดของตึกชนิดนี้; 0 = ยังไม่มีหลังที่สร้างเสร็จ
function BaseStats.LevelOf(buildings: Buildings, buildingType: string): number
	local level, buildingEnum = 0, GameEnum:GetBuildingTypeIdByName(buildingType)
	for _, record in buildings do
		if record[ENUM] == buildingEnum then
			level = math.max(level, record[LEVEL])
		end
	end
	return level
end

-- ผลรวมของค่าหนึ่งใน BuildingConfig จากตึกชนิดนี้ทุกหลังที่สร้างเสร็จแล้ว
function BaseStats.Sum(buildings: Buildings, buildingType: string, key: string): number
	local total, buildingEnum = 0, GameEnum:GetBuildingTypeIdByName(buildingType)
	for _, record in buildings do
		if record[ENUM] == buildingEnum then -- เช็คชนิดก่อน: หน้าจอถามบ่อย และฐานหนึ่งมีเกือบ 200 หลัง
			local data = BuildingConfig:GetBuildingDataByEnum(buildingEnum, record[LEVEL])
			total += data and data[key] or 0
		end
	end
	return total
end

function BaseStats.ArmySpace(buildings: Buildings): number
	return BaseStats.Sum(buildings, "HeroCamp", "ArmySpace") + BaseStats.Sum(buildings, "ArmyCamp", "ArmySpace")
end

-- ตึกหลังนี้เก็บทรัพยากรนี้ได้เท่าไหร่ (คลังที่กำลังอัปเกรดยังเก็บของได้)
function BaseStats.Capacity(record: Record, resource: string): number
	local buildingType = GameEnum:GetBuildingTypeById(record[ENUM])
	if buildingType ~= "Nexus" and buildingType ~= STORAGE_OF[resource] then
		return 0
	end
	local data = BuildingConfig:GetBuildingDataByEnum(record[ENUM], record[LEVEL])
	return if data then data.Capacity or 0 else 0
end

-- ความจุคลังรวม แยกตามทรัพยากร (Gems ไม่มีคลัง: เก็บได้ไม่จำกัด)
function BaseStats.Storage(buildings: Buildings): { [string]: number }
	local storage = {}
	for resource in STORAGE_OF do
		storage[resource] = 0
		for _, record in buildings do
			storage[resource] += BaseStats.Capacity(record, resource)
		end
	end
	return storage
end

-- ── กำแพง ────────────────────────────────────────────────────────

-- กำแพงที่ยืนติดกันเป็นเส้นตรงผ่านหลังนี้ รวมตัวมันเอง; อยู่ทั้งแถวนอนและแถวตั้ง = เอาแถวที่ยาวกว่า
function BaseStats.WallRow(buildings: Buildings, buildingId: string): { string }
	local wallAt: { [string]: string } = {}
	for id, record in buildings do
		if BuildingConfig:GetCategoryByEnum(record[ENUM]) == "Wall" then
			wallAt[`{record[GRIDX]},{record[GRIDZ]}`] = id
		end
	end
	local start = buildings[buildingId]
	local longest = { buildingId }
	for _, step in { Vector2.new(1, 0), Vector2.new(0, 1) } do
		local row = { buildingId }
		for direction = -1, 1, 2 do
			local x, z = start[GRIDX], start[GRIDZ]
			while wallAt[`{x},{z}`] do
				x += step.X * direction
				z += step.Y * direction
				table.insert(row, wallAt[`{x},{z}`])
			end
		end
		if #row > #longest then
			longest = row
		end
	end
	return longest
end

-- ── งานก่อสร้าง ──────────────────────────────────────────────────

-- ช่างประจำ Nexus หนึ่งคน + กระท่อมละหนึ่งคน
function BaseStats.Builders(buildings: Buildings): number
	local builders = 1
	for _, record in buildings do
		if record[LEVEL] > 0 and GameEnum:GetBuildingTypeById(record[ENUM]) == "ArtificerHut" then
			builders += 1
		end
	end
	return builders
end

function BaseStats.BusyBuilders(buildings: Buildings): number
	local busy = 0
	for _, record in buildings do
		if record[END_TIME] ~= 0 then
			busy += 1
		end
	end
	return busy
end

-- งานที่ครบเวลาแล้วคืน record ใหม่; nil = ไม่มีอะไรเปลี่ยน
function BaseStats.Finish(record: Record, now: number): Record?
	local endTime = record[END_TIME] or 0
	if endTime == 0 or now < endTime then
		return nil
	end
	local finished = table.clone(record)
	finished[LEVEL] = record[LEVEL] + 1
	finished[END_TIME] = 0
	finished[LAST_COLLECTED] = endTime -- เริ่มผลิตตั้งแต่วินาทีที่เสร็จ
	return finished
end

-- ฐานแบบที่คนบุกเจอ: ไม่มีต้นไม้ หิน กับของตกแต่ง และงานที่ครบเวลาแล้วถือว่าเสร็จ แม้เจ้าของไม่ได้เข้าเกมมานาน
function BaseStats.AsRaided(buildings: Buildings, now: number): Buildings
	local raided: Buildings = {}
	for buildingId, record in buildings do
		local category = BuildingConfig:GetCategoryByEnum(record[ENUM])
		if category ~= "Obstacle" and category ~= "Decoration" then
			raided[buildingId] = BaseStats.Finish(record, now) or record
		end
	end
	return raided
end

-- ราคา (Gems) ที่จ่ายเพื่อให้งานเสร็จทันที
function BaseStats.FinishPrice(secondsLeft: number): number
	return math.max(1, math.ceil(secondsLeft / SECONDS_PER_GEM))
end

-- ── เหมือง ───────────────────────────────────────────────────────

-- เหมืองที่กำลังผลิต: มีของรอเก็บเท่าไหร่; nil = ไม่ใช่เหมือง หรือกำลังสร้าง/อัปเกรดอยู่
export type Mine = {
	CollectorType: string,
	Resource: string,
	Stored: number, -- รวมเศษที่ยังไม่ครบหนึ่ง
	Amount: number, -- ที่เก็บได้ตอนนี้
	Capacity: number,
	PerSecond: number,
}
function BaseStats.Mine(record: Record, now: number): Mine?
	local collectorType = BuildingConfig:GetCollectorType(GameEnum:GetBuildingTypeById(record[ENUM]))
	local data = BuildingConfig:GetBuildingDataByEnum(record[ENUM], record[LEVEL])
	if not collectorType or not data or not data.ProductionRate or record[END_TIME] ~= 0 then
		return nil
	end
	local capacity = data.Capacity or 0
	local perSecond = data.ProductionRate / 3600
	local stored = math.clamp((now - record[LAST_COLLECTED]) * perSecond, 0, capacity)
	return {
		CollectorType = collectorType,
		Resource = BaseStats.RESOURCE_OF[collectorType],
		Stored = stored,
		Amount = stored // 1,
		Capacity = capacity,
		PerSecond = perSecond,
	}
end

-- ทรัพยากรในตึกหลังนี้ที่คนบุกเอาไปได้ ไม่ว่าจะเป็นเหมืองหรือคลัง (Gems ไม่มีใครเอาไปได้)
function BaseStats.Holds(record: Record): { string }
	local mine = BaseStats.Mine(record, 0)
	local held = if mine and STORAGE_OF[mine.Resource] then { mine.Resource } else {}
	for resource in STORAGE_OF do
		if BaseStats.Capacity(record, resource) > 0 then
			table.insert(held, resource)
		end
	end
	return held
end

return BaseStats
