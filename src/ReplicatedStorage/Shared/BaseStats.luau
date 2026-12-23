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
local ENUM, LEVEL, END_TIME = BaseStats.FIELD.BuildingEnum, BaseStats.FIELD.BuildingLevel, BaseStats.FIELD.EndTime

-- ตึกไหนเพิ่มความจุของทรัพยากรอะไร
local STORES: { [string]: { string } } = {
	Nexus = { "Crystals", "Aethers" },
	CrystalVault = { "Crystals" },
	AetherWell = { "Aethers" },
}

function BaseStats.BusyBuilders(buildings: Buildings): number
	local busy = 0
	for _, record in buildings do
		if record[END_TIME] ~= 0 then
			busy += 1
		end
	end
	return busy
end

-- ความจุคลังรวม แยกตามทรัพยากร (คลังที่กำลังอัปเกรดยังเก็บของได้)
function BaseStats.Storage(buildings: Buildings): { [string]: number }
	local storage: { [string]: number } = { Crystals = 0, Aethers = 0 }
	for _, record in buildings do
		local resources = STORES[GameEnum:GetBuildingTypeById(record[ENUM])]
		local data = if resources then BuildingConfig:GetBuildingDataByEnum(record[ENUM], record[LEVEL]) else nil
		if resources and data then
			for _, resource in resources do
				storage[resource] += data.Capacity or 0
			end
		end
	end
	return storage
end

-- เหมืองที่กำลังผลิต: มีของรอเก็บเท่าไหร่; nil = ไม่ใช่เหมือง หรือกำลังสร้าง/อัปเกรดอยู่
export type Mine = { CollectorType: string, Amount: number, Capacity: number, ProductionRate: number }
function BaseStats.Mine(record: Record, now: number): Mine?
	local collectorType = BuildingConfig:GetCollectorType(GameEnum:GetBuildingTypeById(record[ENUM]))
	local data = BuildingConfig:GetBuildingDataByEnum(record[ENUM], record[LEVEL])
	if not collectorType or not data or not data.ProductionRate or record[END_TIME] ~= 0 then
		return nil
	end
	local capacity = data.Capacity or 0
	return {
		CollectorType = collectorType,
		Amount = math.clamp((now - record[BaseStats.FIELD.LastCollectedTime]) * data.ProductionRate, 0, capacity) // 1,
		Capacity = capacity,
		ProductionRate = data.ProductionRate,
	}
end

return BaseStats
