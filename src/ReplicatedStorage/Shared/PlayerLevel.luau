--!strict
-- XP และ level ของผู้เล่น: server กับหน้าจอใช้ตัวเลขเดียวกัน
local PlayerLevel = {
	MAX = 100,
	GEMS_PER_LEVEL = 10,
	XP_PER_STAR = 10,
	XP_PER_OBSTACLE = 5,
}

-- XP จาก level นี้ไป level ถัดไป (Experience ในเซฟ = ที่สะสมได้ใน level ปัจจุบัน)
function PlayerLevel.XpNeeded(level: number): number
	return level * 50
end

-- รากที่สองของวินาที: งาน 2 ชั่วโมงได้ 84 งาน 10 วินาทีได้ 3
function PlayerLevel.XpForWork(seconds: number): number
	return math.max(1, math.sqrt(seconds) // 1)
end

return PlayerLevel
