--!strict
--[[
    จดหมายถึงเซฟของผู้เล่นคนอื่น: เขาอาจออฟไลน์หรือเล่นอยู่เซิร์ฟเวอร์อื่น จึงเขียนเซฟเขาตรงๆ ไม่ได้
    ส่งด้วย PlayerDataService:SendMail(userId, { Kind = "Raid", ... })

    ไฟล์นี้บอกว่าจดหมายแต่ละชนิดเปลี่ยนอะไร: ฟังก์ชันอ่าน save อย่างเดียว แล้วคืน key -> ค่าใหม่
    ใช้ทั้งตอนเจ้าของเปิดจดหมาย และตอนคนอื่นดูเซฟที่ยังมีจดหมายค้างอยู่
]]
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local BaseStats = require(ReplicatedStorage.Shared.BaseStats)
local RaidConfig = require(ReplicatedStorage.Shared.RaidConfig)

local MAX_RAID_LOG = 10

local Mail = {} :: { [string]: (save: any, letter: any) -> { [string]: any } }

-- โดนปล้น
export type RaidLetter = {
	Kind: "Raid",
	Time: number,
	UserId: number, -- คนตี
	Name: string,
	Stars: number,
	Percent: number,
	Loot: { [string]: RaidConfig.Bag }, -- ของที่หายจากตึกแต่ละหลัง
	Trophies: number, -- ติดลบ = เสียถ้วย
	Replay: any, -- ดู BattleService:_settle
}
function Mail.Raid(save, letter: RaidLetter)
	local changes: { [string]: any } = {
		Trophies = math.max((save.Trophies or 0) + letter.Trophies, 0),
	}
	local shield = RaidConfig.SHIELD_SECONDS[letter.Stars] -- nil = กันไว้ได้ ไม่ได้โล่
	if shield then
		changes.ShieldUntil = math.max(save.ShieldUntil or 0, letter.Time + shield)
	end

	local balance: any = { Crystals = save.Crystals or 0, Aethers = save.Aethers or 0 }
	for buildingId, bag: any in letter.Loot do
		local record = save.PlayerBuildings[buildingId]
		local mine = if record then BaseStats.Mine(record, letter.Time) else nil
		if mine and mine.Amount > 0 then
			record = table.clone(record)
			record[BaseStats.FIELD.LastCollectedTime] = letter.Time
				- math.max(mine.Stored - bag[mine.Resource], 0) // mine.ProductionRate
			changes[`PlayerBuildings.{buildingId}`] = record
		else
			-- คลัง หรือเหมืองที่เจ้าของเก็บไปแล้วก่อนจดหมายถึง
			for resource in balance do
				balance[resource] = math.max(balance[resource] - bag[resource], 0)
			end
		end
	end
	for resource, amount in balance do
		changes[resource] = amount
	end

	local log = table.clone(save.RaidLog or {})
	local id = `{letter.Time}_{letter.UserId}`
	table.insert(log, 1, {
		Id = id,
		Version = if letter.Replay then letter.Replay.Version else nil,
		Time = letter.Time,
		UserId = letter.UserId,
		Name = letter.Name,
		Stars = letter.Stars,
		Percent = letter.Percent,
		Stolen = RaidConfig.Sum(letter.Loot),
		Trophies = letter.Trophies,
	})
	log[MAX_RAID_LOG + 1] = nil
	changes.RaidLog = log

	-- แยกจาก RaidLog เพราะก้อนใหญ่: ส่งให้เจ้าของเฉพาะตอนกดดู
	local replays = {}
	for _, entry in log do
		replays[entry.Id] = if entry.Id == id then letter.Replay else (save._Replays or {})[entry.Id]
	end
	changes._Replays = replays
	return changes
end

-- ทหารจากเพื่อนในคลัน พร้อมรบทันที
function Mail.Gift(save, letter: { Kind: "Gift", UnitEnum: number, Count: number })
	local troops = table.clone(save.Troops or {})
	for _ = 1, letter.Count do
		table.insert(troops, 1, { UnitEnum = letter.UnitEnum, DoneAt = 0, IsGift = true })
	end
	return { Troops = troops }
end

return Mail
