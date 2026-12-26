--!strict
-- ตัวเลขและกติกาของคลันที่ server กับหน้าจอต้องเห็นตรงกัน
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local BaseStats = require(ReplicatedStorage.Shared.BaseStats)

export type Role = "Leader" | "Elder" | "Member"
export type Member = {
	Name: string,
	Role: Role,
	Trophies: number,
	JoinedAt: number,
	Donated: number, -- ที่ในกองทัพของทหารที่ให้เพื่อนไปแล้วทั้งหมด
}
export type LogEntry = { Time: number, Text: string }
export type Clan = {
	Id: string, -- ชื่อคลัน ใช้เป็น key ใน DataStore ด้วย จึงไม่มีทางซ้ำกัน
	Version: number, -- บวกทุกครั้งที่มีอะไรเปลี่ยน
	Members: { [string]: Member }, -- key = tostring(UserId); ไม่มีใครเลย = คลันนี้เลิกไปแล้ว
	Log: { LogEntry }, -- แชทและเหตุการณ์ ล่าสุดอยู่หน้า
	Requests: { [string]: { At: number, Space: number } }, -- ใครขอทหารเมื่อไหร่ และยังรับได้อีกกี่ที่
	Wins: number, -- ชนะสงครามกี่ครั้ง
	WarNews: string, -- ข่าวสงครามล่าสุดที่ประกาศในแชทไปแล้ว ดู WarService
}

local RANK: { [Role]: number } = { Member = 1, Elder = 2, Leader = 3 }

local ClanConfig = {
	MAX_MEMBERS = 30,
	CREATE_COST = { Resource = "Crystals", Amount = 500 },
	NAME_MIN = 3,
	NAME_MAX = 20,
	LOG_SIZE = 30,
	GIFT_SPACE = 10, -- รับทหารจากคลันได้เกินค่ายตัวเองกี่ที่ ถ้ายังไม่มี Alliance Hall
	ASK_SECONDS = 600, -- ขอทหารได้ครั้งละกี่วินาที

	-- แชทของผู้เล่นใน Roblox ต้องผ่าน TextChatService ซึ่งไปไม่ถึงคนที่อยู่คนละเซิร์ฟเวอร์
	-- จึงให้เลือกจากประโยคที่เตรียมไว้: ผู้เล่นส่งมาแค่เลขข้อ
	PHRASES = {
		"Hello!",
		"Thank you!",
		"Good job!",
		"Nice base!",
		"Please send troops",
		"Let's start a war!",
		"Attack now!",
		"See you later!",
	},
}

function ClanConfig.GiftSpace(buildings: BaseStats.Buildings): number
	return ClanConfig.GIFT_SPACE + BaseStats.Sum(buildings, "AllianceHall", "GiftSpace")
end

-- ข้อความเดิมซ้ำติดกันเหลือบรรทัดเดียว
function ClanConfig.AddLog(clan: Clan, text: string)
	if clan.Log[1] and clan.Log[1].Text == text then
		table.remove(clan.Log, 1)
	end
	table.insert(clan.Log, 1, { Time = os.time(), Text = text })
	clan.Log[ClanConfig.LOG_SIZE + 1] = nil
end

-- คนที่ตำแหน่งสูงกว่าเท่านั้นที่จัดการอีกคนได้
function ClanConfig.IsAbove(role: Role, other: Role): boolean
	return RANK[role] > RANK[other]
end

-- สมาชิกเรียงจากถ้วยมากสุด
function ClanConfig.Ranking(clan: Clan): { { UserId: number, Member: Member } }
	local list = {}
	for userId, member in clan.Members do
		table.insert(list, { UserId = tonumber(userId) :: number, Member = member })
	end
	table.sort(list, function(a, b)
		if a.Member.Trophies ~= b.Member.Trophies then
			return a.Member.Trophies > b.Member.Trophies
		end
		return a.UserId < b.UserId
	end)
	return list
end

function ClanConfig.Trophies(clan: Clan): number
	local total = 0
	for _, member in clan.Members do
		total += member.Trophies
	end
	return total
end

-- "  dragon   RIDERS " → "Dragon Riders": พิมพ์แบบไหนก็ได้ชื่อเดียวกัน; nil = สั้นหรือยาวไป
function ClanConfig.NormalName(text: string): string?
	local name = text:lower():gsub("%s+", " "):gsub("^ ", ""):gsub(" $", "")
	name = name:gsub("^%l", string.upper):gsub(" %l", string.upper)
	local length = utf8.len(name)
	-- key ของ DataStore ยาวได้ 50 byte
	if not length or length < ClanConfig.NAME_MIN or length > ClanConfig.NAME_MAX or #name > 50 or name:find("%c") then
		return nil
	end
	return name
end

return ClanConfig
