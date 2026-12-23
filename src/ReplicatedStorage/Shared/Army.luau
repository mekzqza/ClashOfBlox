--!strict
-- กติกากองทัพที่ server กับ client ต้องเห็นตรงกัน (ราคาและเวลาฝึกอยู่ใน UnitConfig)
local Army = {
	MAX_TROOPS = 35, -- รวมตัวที่กำลังฝึกอยู่
	RESOURCE = "Aethers",
	TROOP_LEVEL = 1, -- @TODO ใช้ level จริงเมื่อมีระบบอัพเกรดทหาร
}

-- DoneAt = os.time ที่ฝึกเสร็จ; เรียงตามคิว ตัวที่ฝึกเสร็จก่อนอยู่หน้า
export type Troop = { UnitEnum: number, DoneAt: number }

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

return Army
