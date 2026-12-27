--!strict
--[[
    ของขวัญรายวัน: วันละชิ้น ครบสัปดาห์แล้วเริ่มใหม่ ขาดไปวันไหนไม่เสียอะไร ชิ้นถัดไปรออยู่
    ให้เฉพาะของที่ไม่มีคลัง (Gems, Moonstones): คลังเต็มแล้วของขวัญต้องไม่หาย
    วันใหม่เริ่มพร้อมกันทั้งโลก เที่ยงคืน UTC = 7 โมงเช้าไทย
]]
local DAY = 24 * 3600

local DailyConfig = {}

export type Daily = { Claimed: number, Day: number } -- ในเซฟ: รับไปแล้วกี่ชิ้น และรับครั้งล่าสุดวันที่เท่าไหร่ (นับจาก 1970)
export type Reward = { Resource: "Gems" | "Moonstones", Amount: number }

DailyConfig.WEEK = {
	{ Resource = "Gems", Amount = 5 },
	{ Resource = "Moonstones", Amount = 3 },
	{ Resource = "Gems", Amount = 10 },
	{ Resource = "Moonstones", Amount = 6 },
	{ Resource = "Gems", Amount = 15 },
	{ Resource = "Moonstones", Amount = 9 },
	{ Resource = "Gems", Amount = 50 },
} :: { Reward }

function DailyConfig.Today(now: number): number
	return now // DAY
end

function DailyConfig.IsReady(daily: Daily, now: number): boolean
	return daily.Day < DailyConfig.Today(now)
end

-- อีกกี่วินาทีจะเป็นวันใหม่
function DailyConfig.SecondsLeft(now: number): number
	return DAY - now % DAY
end

-- ชิ้นถัดไปที่จะได้ คือวันที่เท่าไหร่ของสัปดาห์
function DailyConfig.Next(daily: Daily): number
	return daily.Claimed % #DailyConfig.WEEK + 1
end

return DailyConfig
