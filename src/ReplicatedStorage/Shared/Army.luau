--!strict
-- กติกากองทัพที่ server กับ client ต้องเห็นตรงกัน
-- (ราคาและเวลาฝึกอยู่ใน UnitConfig, จำนวนสูงสุดรวมตัวที่กำลังฝึกคือ BaseStats.ArmySpace)
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local BaseStats = require(ReplicatedStorage.Shared.BaseStats)
local GameEnum = require(ReplicatedStorage.Shared.GameEnum)
local UnitConfig = require(ReplicatedStorage.Shared.UnitConfig)

local Army = {
	RESOURCE = "Aethers",
}

-- DoneAt = os.time ที่ฝึกเสร็จ; เรียงตามคิว ตัวที่ฝึกเสร็จก่อนอยู่หน้า
-- IsGift = เพื่อนในคลันให้มา: ไม่กินที่ในค่าย อยู่หน้าแถวเสมอ (ท้ายแถวคือคิวฝึก) จึงถูกใช้ก่อน
-- Paid = ราคาตอนสั่งฝึก ได้คืนเท่านี้ถ้ายกเลิก (ราคาตอนนี้อาจแพงขึ้นแล้วเพราะอัปเกรด)
export type Troop = { UnitEnum: number, DoneAt: number, IsGift: boolean?, Paid: number? }

-- key = ชื่อทหาร; Level มีผลเมื่อถึง DoneAt ก่อนหน้านั้นยังเป็น Level - 1 จึงไม่ต้องมีใครคอยปิดงาน
export type TroopLevels = { [string]: { Level: number, DoneAt: number } }

-- จำนวนที่พร้อมรบแล้ว แยกตาม UnitEnum (ชนิดที่ไม่มีเลยจะไม่มี key)
function Army.CountReady(troops: { Troop }, now: number): { [number]: number }
	local ready: { [number]: number } = {}
	for _, troop in troops do
		if troop.DoneAt <= now then
			ready[troop.UnitEnum] = (ready[troop.UnitEnum] or 0) + 1
		end
	end
	return ready
end

-- ที่ที่ใช้ไปในค่าย รวมตัวที่กำลังฝึก; ค่าที่สองคือที่ของทหารที่คลันให้มา
function Army.Space(troops: { Troop }): (number, number)
	local own, gifts = 0, 0
	for _, troop in troops do
		if troop.IsGift then
			gifts += UnitConfig.SpaceOf(troop.UnitEnum)
		else
			own += UnitConfig.SpaceOf(troop.UnitEnum)
		end
	end
	return own, gifts
end

function Army.LevelOf(levels: TroopLevels, unitEnum: number, now: number): number
	local entry = levels[GameEnum:GetUnitTypeById(unitEnum)]
	if not entry then
		return 1
	end
	return if entry.DoneAt <= now then entry.Level else entry.Level - 1
end

-- เวลาที่ทหารชนิดนี้จะอัปเกรดเสร็จ; 0 = ไม่ได้อัปเกรดอยู่
function Army.UpgradeDoneAt(levels: TroopLevels, unitEnum: number, now: number): number
	local entry = levels[GameEnum:GetUnitTypeById(unitEnum)]
	return if entry and entry.DoneAt > now then entry.DoneAt else 0
end

-- ตึกที่ต้องมี และ level ต่ำสุดของมัน ที่ให้ทหารชนิดนี้อยู่ที่ level นี้ได้
function Army.Needs(unitEnum: number, level: number): (string, number)
	local unitData = UnitConfig:GetUnitData(GameEnum:GetUnitTypeById(unitEnum))
	return if UnitConfig.IsHero(unitEnum) then "HeroCamp" else "SummonAltar",
		math.max(if unitData then unitData.UnlockLevel else math.huge, if level > 1 then level else 0)
end

-- ฮีโร่ที่เฝ้าฐานนี้ตอนโดนบุก: ทุกตัวที่ค่ายสูงพอ แม้กำลังพักฟื้นจากการไปบุกคนอื่น
function Army.Guards(
	buildings: BaseStats.Buildings,
	levels: TroopLevels,
	now: number
): { { UnitEnum: number, UnitLevel: number } }
	local guards = {}
	for _, unitEnum in UnitConfig.ALL do
		local buildingType, needed = Army.Needs(unitEnum, 1)
		if UnitConfig.IsHero(unitEnum) and needed <= BaseStats.LevelOf(buildings, buildingType) then
			table.insert(guards, { UnitEnum = unitEnum, UnitLevel = Army.LevelOf(levels, unitEnum, now) })
		end
	end
	return guards
end

return Army
