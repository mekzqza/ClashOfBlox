--!strict
-- กติกาถ้วย ของที่ปล้นได้ และโล่: server ใช้คิดของจริง หน้าจอใช้แสดงเลขเดียวกัน
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local BaseStats = require(ReplicatedStorage.Shared.BaseStats)
local Simulation = require(ReplicatedStorage.Shared.Simulation)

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

-- UserId ของฐานที่คอมพิวเตอร์สร้าง: มีของให้ปล้น แต่ไม่มีถ้วยเดิมพัน อันดับจะได้มาจากการตีคนจริงเท่านั้น
RaidConfig.COMPUTER = 0

-- มือใหม่ = ยังตีไม่ครบเท่านี้ครั้ง: เจอแต่ฐานของคอมพิวเตอร์ และไม่มีใครตีเขาได้
-- นับครั้ง ไม่นับเวลา: โล่ตามเวลาหายไปตั้งแต่ raid แรก หรือถ้าไม่หาย เพื่อนที่เริ่มพร้อมกันก็ตีกันไม่ได้ทั้งวัน
RaidConfig.BEGINNER_RAIDS = 3

RaidConfig.STORAGE_SHARE = 0.2 -- ส่วนของในคลังที่เสี่ยงโดนปล้น แบ่งไปตามตึกที่เก็บ ตามความจุ
RaidConfig.MINE_SHARE = 0.5 -- ส่วนของที่ยังไม่ได้เก็บจากเหมือง
RaidConfig.SHIELD_SECONDS = { 4 * 3600, 8 * 3600, 12 * 3600 } -- โล่ที่ได้หลังโดนตี 1, 2, 3 ดาว

export type Bag = { Crystals: number, Aethers: number }
export type WarRef = { Id: string, ClanId: string } -- ClanId = คลันของคนตี

-- คู่ต่อสู้และสิ่งที่เดิมพันกัน server คิดครั้งเดียวตอนหาเจอ แล้วใช้ชุดนี้จนจบ
export type Target = {
	UserId: number, -- RaidConfig.COMPUTER = ไม่ใช่คน
	Name: string,
	Level: number,
	Trophies: number,
	StarBonus: number,
	Win: number, -- ถ้วยที่ได้เมื่อได้ครบ 3 ดาว
	Lose: number, -- ถ้วยที่เสียเมื่อไม่ได้สักดาว
	Loot: { [string]: Bag }, -- key = id ตึก: พังหลังไหนได้ของในหลังนั้น
	RevengeId: string?, -- แก้แค้นรายการไหนใน RaidLog
	War: WarRef?, -- ตีในสงครามคลัน: ไม่มีของหรือถ้วยเดิมพัน ได้ดาวให้คลันแทน
	Item: string?, -- ไอเทมที่จะเจอถ้าได้ดาว ดู ItemConfig.Find
}

-- raids = Raids ในเซฟ (เซฟเก่าอาจไม่มี)
function RaidConfig.IsBeginner(raids: number?): boolean
	return (raids or 0) < RaidConfig.BEGINNER_RAIDS
end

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

-- owner = เซฟของเจ้าของฐาน, buildings = ฐาน ณ เวลา now
function RaidConfig.LootIn(buildings: BaseStats.Buildings, owner: any, now: number): { [string]: Bag }
	local storage: any = BaseStats.Storage(buildings)
	local loot: { [string]: Bag } = {}
	for buildingId, record in buildings do
		local bag: any = { Crystals = 0, Aethers = 0 }
		for resource in bag do
			local capacity = BaseStats.Capacity(record, resource)
			if capacity > 0 then
				local atRisk = (owner[resource] or 0) * RaidConfig.STORAGE_SHARE
				bag[resource] = atRisk * capacity // storage[resource]
			end
		end
		local mine = BaseStats.Mine(record, now)
		if mine and bag[mine.Resource] then
			bag[mine.Resource] += mine.Amount * RaidConfig.MINE_SHARE // 1
		end
		if bag.Crystals + bag.Aethers > 0 then
			loot[buildingId] = bag
		end
	end
	return loot
end

-- รวมของในตึกที่พัง; ไม่ระบุตึก = ทั้งฐาน
function RaidConfig.Sum(loot: { [string]: Bag }, buildingIds: { string }?): Bag
	local total = { Crystals = 0, Aethers = 0 }
	for buildingId, bag in loot do
		if not buildingIds or table.find(buildingIds, buildingId) then
			total.Crystals += bag.Crystals
			total.Aethers += bag.Aethers
		end
	end
	return total
end

-- owner = เซฟของคู่ต่อสู้ (เซฟเก่าอาจขาดบาง field)
function RaidConfig.NewTarget(
	myTrophies: number,
	userId: number,
	owner: any,
	buildings: BaseStats.Buildings,
	now: number,
	war: WarRef?
): Target
	local trophies = owner.Trophies or 0
	local harder = (trophies - myTrophies) // 20 -- ตีคนที่ถ้วยสูงกว่า ได้มากกว่าและเสียน้อยกว่า
	local league = RaidConfig.League(myTrophies)
	local hasStake = not war and userId ~= RaidConfig.COMPUTER
	return {
		UserId = userId,
		Name = owner.Name or "Unknown",
		Level = owner.Level or 1,
		Trophies = trophies,
		StarBonus = if war then 0 else league.StarBonus,
		Win = if hasStake then math.clamp(30 + harder, 6, 60) else 0,
		Lose = if hasStake then math.min(myTrophies, math.clamp(15 - harder // 2, 3, 30)) else 0,
		Loot = if war then {} else RaidConfig.LootIn(buildings, owner, now),
		War = war,
	}
end

-- สิ่งที่คนตีได้; Trophies ติดลบ = แพ้; Moonstones ไว้สุ่มสกิล
export type Reward = { Stolen: Bag, Total: Bag, Trophies: number, Moonstones: number, Item: string? }
function RaidConfig.Reward(target: Target, result: Simulation.Result): Reward
	local stolen = RaidConfig.Sum(target.Loot, result.Destroyed)
	local bonus = target.StarBonus * result.Stars
	return {
		Stolen = stolen,
		Total = { Crystals = stolen.Crystals + bonus, Aethers = stolen.Aethers + bonus },
		Trophies = if result.Stars > 0 then target.Win * result.Stars // 3 else -target.Lose,
		Moonstones = if target.War then 0 else result.Stars,
		Item = if result.Stars > 0 then target.Item else nil,
	}
end

return RaidConfig
