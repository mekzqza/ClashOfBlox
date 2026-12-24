--!strict
-- กติกาสงครามคลัน: server ใช้ตัดสิน หน้าจอใช้แสดงเลขเดียวกัน
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RaidConfig = require(ReplicatedStorage.Shared.RaidConfig)

-- คลันหนึ่งในรายชื่อสงคราม; ยังไม่มี WarId = กำลังรอคู่
export type Entry = { Trophies: number, Since: number, WarId: string?, Opponent: string?, EndsAt: number? }

-- คนหนึ่งคนในสงคราม เป็นทั้งคนตีและฐานที่โดนตี
export type Fighter = {
	Name: string,
	Attacks: number, -- ตีได้อีกกี่ครั้ง
	Earned: number, -- ดาวที่ตีได้รวมทุกครั้ง ใช้คิดรางวัล
	Stars: number, -- ผลที่ดีที่สุดที่ฝั่งตรงข้ามทำได้กับฐานนี้
	Percent: number,
	By: string?, -- ใครทำไว้
	IsPaid: boolean?,
}
export type War = {
	Id: string,
	Version: number,
	EndsAt: number,
	Sides: { [string]: { [string]: Fighter } }, -- ชื่อคลัน → tostring(UserId)
}
export type Outcome = "Won" | "Lost" | "Draw"

local WarConfig = {
	SECONDS = 24 * 3600,
	GRACE_SECONDS = 180, -- ตีค้างอยู่ตอนหมดเวลา ยังนับผลให้
	ATTACKS = 2,
	STAR_BONUS = 3, -- ดาวในสงครามมีค่ากี่เท่าของดาวใน raid ธรรมดา
	SHARE = { Won = 1, Draw = 0.6, Lost = 0.4 } :: { [Outcome]: number },
}

-- ผลไม่เปลี่ยนแล้ว
function WarConfig.IsOver(endsAt: number, now: number): boolean
	return now > endsAt + WarConfig.GRACE_SECONDS
end

function WarConfig.Enemies(war: War, clanId: string): (string, { [string]: Fighter })
	for otherId, fighters in war.Sides do
		if otherId ~= clanId then
			return otherId, fighters
		end
	end
	return "", {}
end

-- ดาวและ % ที่คลันนี้ทำได้
function WarConfig.Score(war: War, clanId: string): (number, number)
	local stars, percent = 0, 0
	local _, enemies = WarConfig.Enemies(war, clanId)
	for _, fighter in enemies do
		stars += fighter.Stars
		percent += fighter.Percent
	end
	return stars, percent
end

-- ดาวมากกว่าชนะ เท่ากันดู %
function WarConfig.Outcome(war: War, clanId: string): Outcome
	local stars, percent = WarConfig.Score(war, clanId)
	local theirStars, theirPercent = WarConfig.Score(war, (WarConfig.Enemies(war, clanId)))
	if stars == theirStars and percent == theirPercent then
		return "Draw"
	end
	return if stars > theirStars or (stars == theirStars and percent > theirPercent) then "Won" else "Lost"
end

-- Crystals และ Aethers อย่างละเท่านี้
function WarConfig.Reward(outcome: Outcome, earned: number, trophies: number): number
	return RaidConfig.League(trophies).StarBonus * WarConfig.STAR_BONUS * earned * WarConfig.SHARE[outcome] // 1
end

return WarConfig
