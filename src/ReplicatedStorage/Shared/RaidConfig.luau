--!strict
-- กติกาถ้วยและรางวัลของ raid: server ใช้คิดของจริง หน้าจอใช้แสดงเลขเดียวกัน
local RaidConfig = {}

-- เรียงจากต่ำไปสูง; StarBonus = Crystals และ Aethers อย่างละเท่านี้ต่อดาว
export type League = { Name: string, Trophies: number, StarBonus: number }
RaidConfig.LEAGUES = {
	{ Name = "Bronze", Trophies = 0, StarBonus = 100 },
	{ Name = "Silver", Trophies = 200, StarBonus = 200 },
	{ Name = "Gold", Trophies = 500, StarBonus = 400 },
	{ Name = "Crystal", Trophies = 1000, StarBonus = 800 },
	{ Name = "Master", Trophies = 1800, StarBonus = 1500 },
	{ Name = "Champion", Trophies = 3000, StarBonus = 3000 },
} :: { League }

-- คู่ต่อสู้และสิ่งที่เดิมพันกัน server คิดครั้งเดียวตอนหาเจอ แล้วใช้ชุดนี้จนจบ
export type Target = {
	UserId: number,
	Name: string,
	Level: number,
	Trophies: number,
	StarBonus: number,
	Win: number, -- ถ้วยที่ได้เมื่อได้ครบ 3 ดาว
	Lose: number, -- ถ้วยที่เสียเมื่อไม่ได้สักดาว
}

-- league ของถ้วยเท่านี้ และ league ถัดไป (nil = สูงสุดแล้ว)
function RaidConfig.League(trophies: number): (League, League?)
	local index = 1
	for i, league in RaidConfig.LEAGUES do
		if trophies >= league.Trophies then
			index = i
		end
	end
	return RaidConfig.LEAGUES[index], RaidConfig.LEAGUES[index + 1]
end

-- theirs = เซฟของคู่ต่อสู้ (เซฟเก่าอาจขาดบาง field)
function RaidConfig.NewTarget(myTrophies: number, userId: number, theirs: any): Target
	local trophies = theirs.Trophies or 0
	local harder = (trophies - myTrophies) // 20 -- ตีคนที่ถ้วยสูงกว่า ได้มากกว่าและเสียน้อยกว่า
	local league = RaidConfig.League(myTrophies)
	return {
		UserId = userId,
		Name = theirs.Name or "Unknown",
		Level = theirs.Level or 1,
		Trophies = trophies,
		StarBonus = league.StarBonus,
		Win = math.clamp(30 + harder, 6, 60),
		Lose = math.min(myTrophies, math.clamp(15 - harder // 2, 3, 30)),
	}
end

export type Reward = { Loot: { [string]: number }, Trophies: number }
function RaidConfig.Reward(target: Target, stars: number): Reward
	return {
		Loot = {
			Crystals = target.StarBonus * stars,
			Aethers = target.StarBonus * stars,
		},
		Trophies = if stars > 0 then target.Win * stars // 3 else -target.Lose,
	}
end

return RaidConfig
