--!strict
-- กติกากองทัพที่ server กับ client ต้องเห็นตรงกัน
-- (ราคาและเวลาฝึกอยู่ใน UnitConfig, จำนวนสูงสุดรวมตัวที่กำลังฝึกคือ BaseStats.ArmySpace)
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local BaseStats = require(ReplicatedStorage.Shared.BaseStats)
local GameEnum = require(ReplicatedStorage.Shared.GameEnum)
local Kit = require(ReplicatedStorage.Shared.Kit)
local Simulation = require(ReplicatedStorage.Shared.Simulation)
local UnitConfig = require(ReplicatedStorage.Shared.UnitConfig)

local Army = {
	RESOURCE = "Aethers",
	SLOTS = 3, -- เก็บสูตรกองทัพได้กี่ชุด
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

-- จำนวนแยกตาม UnitEnum: ที่ฝึกเองและพร้อมรบแล้ว ที่กำลังฝึก และที่คลันให้มา
export type Counts = { [number]: number }
function Army.Count(troops: { Troop }, now: number): { Ready: Counts, Training: Counts, Gifts: Counts }
	local counts = { Ready = {} :: Counts, Training = {} :: Counts, Gifts = {} :: Counts }
	for _, troop in troops do
		local group = if troop.DoneAt > now then "Training" elseif troop.IsGift then "Gifts" else "Ready"
		counts[group][troop.UnitEnum] = (counts[group][troop.UnitEnum] or 0) + 1
	end
	return counts
end

-- กองทัพที่บันทึกไว้: ชื่อทหาร → จำนวน; ไม่เก็บ level กับราคา จึงฝึกตามที่เป็นตอนกดเสมอ
export type SavedArmy = { [string]: number }

-- ทหารที่ฝึกเอง รวมที่ยังฝึกอยู่ (ของที่คลันให้มาไม่นับ: ฝึกเองไม่ได้)
function Army.ToSave(troops: { Troop }): SavedArmy
	local saved: SavedArmy = {}
	for unitEnum, count in Army.Count(troops, math.huge).Ready do
		saved[GameEnum:GetUnitTypeById(unitEnum)] = count
	end
	return saved
end

-- ต้องฝึกใครเพิ่มถึงจะครบตามที่บันทึกไว้ หนึ่งช่องต่อหนึ่งตัว
function Army.Missing(saved: SavedArmy, troops: { Troop }): { number }
	local has, missing = Army.ToSave(troops), {}
	for _, unitEnum in UnitConfig.ALL do
		local unitType = GameEnum:GetUnitTypeById(unitEnum)
		for _ = (has[unitType] or 0) + 1, saved[unitType] or 0 do
			table.insert(missing, unitEnum)
		end
	end
	return missing
end

-- ที่ที่ใช้ไป รวมตัวที่กำลังฝึก: ทหารในค่าย, เวทมนตร์ใน Spell Forge, และทหารที่คลันให้มา ไม่ยืมที่กัน
export type Space = { Camp: number, Spells: number, Gifts: number }
function Army.Space(troops: { Troop }): Space
	local used = { Camp = 0, Spells = 0, Gifts = 0 }
	for _, troop in troops do
		local place = if troop.IsGift then "Gifts" elseif UnitConfig.SpellOf(troop.UnitEnum) then "Spells" else "Camp"
		used[place] += UnitConfig.SpaceOf(troop.UnitEnum)
	end
	return used
end

function Army.SpellSpace(buildings: BaseStats.Buildings): number
	return BaseStats.Sum(buildings, "SpellForge", "SpellSpace")
end

-- ทำไมถึงไม่มีที่ให้ทหารหรือเวทมนตร์ชนิดนี้อีกตัว; nil = มีที่
function Army.NoRoom(troops: { Troop }, buildings: BaseStats.Buildings, unitEnum: number): string?
	local used, needed = Army.Space(troops), UnitConfig.SpaceOf(unitEnum)
	if not UnitConfig.SpellOf(unitEnum) then
		return if used.Camp + needed > BaseStats.ArmySpace(buildings) then "Your army is full" else nil
	end
	local space = Army.SpellSpace(buildings)
	if used.Spells + needed <= space then
		return nil
	end
	return if space == 0 then "Build a Spell Forge first" else "Your Spell Forge is full"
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

-- Summon Altar ให้ฝึกทหารได้ (level 1) Rune Lab อัปเกรดให้สูงกว่าตัวมันหนึ่ง level ส่วนฮีโร่ดูที่ค่ายอย่างเดียว
local function needs(unitEnum: number, level: number): (string, number)
	local unitData = UnitConfig:GetUnitData(GameEnum:GetUnitTypeById(unitEnum))
	local unlockLevel = if unitData then unitData.UnlockLevel else math.huge
	if UnitConfig.IsHero(unitEnum) then
		return "HeroCamp", if level == 1 then unlockLevel else math.max(unlockLevel, level)
	elseif level == 1 then
		return "SummonAltar", unlockLevel
	end
	return "RuneLab", level - 1
end

-- ตึกที่ยังต่ำไปที่จะมีทหารชนิดนี้ หรือที่จะอัปเกรดมาถึง level นี้ และ level ที่ตึกต้องถึง; nil = ไม่ขาดอะไร
-- ตัวที่อัปเกรดมาแล้วฝึกได้เสมอ จึงถามที่ level 1
function Army.Lacks(buildings: BaseStats.Buildings, unitEnum: number, level: number): (string?, number)
	for _, wanted in { 1, level } do
		local buildingType, needed = needs(unitEnum, wanted)
		if needed > BaseStats.LevelOf(buildings, buildingType) then
			return buildingType, needed
		end
	end
	return nil, 0
end

-- ตัวเลขของ level นี้; nil = ไม่มี level นี้ (UpgradeTime คิด Rune Lab ของฐานนี้แล้ว)
function Army.LevelData(unitEnum: number, level: number, buildings: BaseStats.Buildings): UnitConfig.UnitLevelData?
	local data = UnitConfig:GetUnitLevelDataByEnum(unitEnum, level)
	if data then
		data = table.clone(data)
		data.UpgradeTime = math.ceil(data.UpgradeTime * (100 - BaseStats.Sum(buildings, "RuneLab", "Faster")) / 100)
	end
	return data
end

-- ฮีโร่ที่เฝ้าฐานนี้ตอนโดนบุก: ทุกตัวที่ค่ายสูงพอ แม้กำลังพักฟื้นจากการไปบุกคนอื่น
-- owner = เซฟของเจ้าของฐาน (เซฟเก่าอาจขาดบาง field); IsComputer = ไม่มีเจ้าของ จึงไม่มีแม่ทัพ
function Army.Guards(buildings: BaseStats.Buildings, owner: any, now: number): { Simulation.Guard }
	local guards: { Simulation.Guard } = {}
	for _, unitEnum in UnitConfig.ALL do
		local unitType = GameEnum:GetUnitTypeById(unitEnum)
		local unitData: any = UnitConfig:GetUnitData(unitType)
		local isHere = unitData.IsHero and not (unitData.IsPlayer and owner.IsComputer)
		if isHere and not Army.Lacks(buildings, unitEnum, 1) then
			table.insert(guards, {
				UnitEnum = unitEnum,
				UnitLevel = Army.LevelOf(owner.TroopLevels or {}, unitEnum, now),
				Bonus = Kit.Of(owner, unitType).Bonus, -- ไม่มีสกิล: ตัวที่เฝ้าฐานไม่มีใครกดให้
			})
		end
	end
	return guards
end

return Army
