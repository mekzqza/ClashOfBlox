--[[
    ชื่อ event ทั้งหมดของ EventBus
    - C2S_*  ผู้เล่น → server: emit ฝั่งผู้เล่น, ฟังฝั่ง server (มี data.Player) — ต้องประกาศใน network.zap ชื่อเดียวกันด้วย
    - S2C_*  server → ผู้เล่น: emit ฝั่ง server พร้อม Player, ฟังฝั่งผู้เล่น — ประกาศแค่ที่นี่
    - LOCAL_* ใช้ภายในเครื่องเดียว
]]
local names = {
	-- ข้อมูลผู้เล่น
	"C2S_CLIENT_READY",
	"S2C_PLAYER_DATA_FIRST_LOAD",
	"S2C_PLAYER_DATA_UPDATE",
	"LOCAL_DATA_CHANGED",
	"LOCAL_SAVE_CLOSING", -- (server) ผู้เล่นคนนี้ออกแล้ว เซฟกำลังจะปิด: ใครมีอะไรต้องเขียนลงไป เขียนเดี๋ยวนี้

	-- ฐานและตึก
	"S2C_ASSING_ZONE_OWNER",
	"LOCAL_FOLDER_READY",
	"LOCAL_GRIDCELL_UPDATE",
	"C2S_PLAYER_REQUEST_PLACE",
	"C2S_UPDATE_BUILDING_POSITION", -- Others = ตึกอื่นที่ขยับไปเท่ากันพร้อมกัน (กำแพงทั้งแถว)
	"C2S_BUILDING_ACTION", -- { BuildingId, Action = "Upgrade" | "FinishNow" | "Clear" }
	"C2S_PLAYER_CLICK_COLLECTOR",
	"C2S_BUY_WITH_GEMS", -- { Offer } ดู Offers ใน GemService
	"C2S_COLLECT_DAILY", -- รับของขวัญวันนี้
	"LOCAL_TEST_BUILDING", -- ชื่อตึก = เริ่มเลือกที่วาง
	"LOCAL_WALL_PLACED", -- กำแพงที่เพิ่งวางขึ้นแล้ว วางต่อได้
	"LOCAL_PLAYER_CLICK_BUILDING",
	"LOCAL_MOVE_BUILDING",
	"LOCAL_MOVE_BUILDING_UPDATE",
	"LOCAL_MOVE_BUILDING_CONFIRM",

	-- ทหารและ raid
	"C2S_TROOP_ACTION", -- { UnitEnum, Action = "Train" | "Cancel" | "Dismiss" | "Upgrade" | "FinishNow" | "Recover" }
	"C2S_ARMY_ACTION", -- { Slot, Action = "Save" | "Train" } จำกองทัพตอนนี้ไว้ หรือฝึกตัวที่ขาดให้ครบ
	"C2S_WEAR_ITEM", -- { Item, UnitEnum } ใส่ไอเทมให้ทหารชนิดนี้; 0 = ถอดเก็บ
	"C2S_SKILL_ACTION", -- { Action = "Roll" | "Upgrade" | "Carry", Skill } (Roll ไม่อ่าน Skill)
	"S2C_SKILL_ROLLED", -- { Skill, Level } สุ่มได้อะไร
	"C2S_REQUEST_FINDING_RAID",
	"S2C_FOUND_RAID_TARGET",
	"C2S_RAID_TARGET_ARRIVED", -- ได้ฐานข้างบนแล้ว ขอฐานใหม่ได้
	"C2S_DEPLOY_TROOP",
	"C2S_USE_SKILL", -- { Skill, Tick } ฮีโร่ที่วางไปแล้วใช้สกิล
	"C2S_RAID_ENDED",
	"LOCAL_DEPLOY_UNIT",
	"LOCAL_USE_SKILL", -- ชื่อสกิล
	"LOCAL_RAID_FOUND", -- ฐานคู่ต่อสู้มาแล้วและเรายังรออยู่; ข้อมูลเดียวกับ S2C_FOUND_RAID_TARGET
	"LOCAL_RAID_ENDED",
	"C2S_RAID_LOG_ACTION", -- ดูย้อนหลัง หรือแก้แค้น รายการใน RaidLog
	"S2C_REPLAY", -- { Replay, Attacker = UserId คนตี } ดู BattleService
	"C2S_REQUEST_LEADERBOARD",
	"S2C_LEADERBOARD", -- { Entries = { { UserId, Name, Trophies } } }

	-- คลัน
	"C2S_CLAN_ACTION", -- ดู Actions ใน ClanService
	"S2C_CLAN", -- { Clan } ดู ClanConfig.Clan; nil = ไม่ได้อยู่ในคลันไหน
	"C2S_REQUEST_TOP_CLANS",
	"S2C_CLAN_LIST", -- { Entries = { { Name, Members, Trophies } } }

	"C2S_WAR_ACTION", -- "Show" = ขอ S2C_WAR, นอกนั้นดู Actions ใน WarService
	"S2C_WAR", -- { Entry, War } ดู WarConfig; Entry = nil คือคลันไม่ได้หาคู่และไม่มีสงคราม

	-- หน้าจอ
	"S2C_NOTICE", -- { Text } ข้อความสั้นๆ บอกผู้เล่น เช่นเหตุผลที่ server ไม่ทำตามคำขอ
	"LOCAL_TOGGLE_UI",
	"LOCAL_MODE_CHANGED", -- "Raid" = ออกจากบ้านไปดูฐานคนอื่น, "OwnHome" = กลับบ้าน
	"LOCAL_GROUND_TAP",
}

local Events: { [string]: string } = {}
for _, name in names do
	Events[name] = name
end
return Events
