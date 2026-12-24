--!strict
--[[
    ลบทุกอย่างที่เกมบันทึกเกี่ยวกับผู้เล่นหนึ่งคน: Roblox ส่ง UserId มาให้เจ้าของเกมเมื่อเขาขอให้ลบ
    DataStore ใหม่ที่มี UserId หรือชื่อผู้เล่นต้องมาเพิ่มการลบที่นี่ด้วย (เทสใน Wars.test ค้นให้ทุก store)
    ตัวเซฟลบหลังสุด: พังกลางทางแล้วสั่งซ้ำได้ เพราะยังรู้ว่าเขาอยู่คลันไหน
]]
local DataStoreService = game:GetService("DataStoreService")
local ServerScriptService = game:GetService("ServerScriptService")
local ServiceLocator = require(ServerScriptService.Utils.ServiceLocator)

-- key = UserId; COB_RaidTargets_v1 เลิกใช้แล้ว แต่ของเก่ายังค้างอยู่
local RANKINGS = { "COB_Trophies_v1", "COB_RaidTargets_v1" }
local DEAD_SESSION_SECONDS = 30 * 60 -- เท่ากับ AssumeDeadSessionLock ใน ProfileService

local function service(name: string): any
	return ServiceLocator:Get(name)
end

return function(_, userId: number): string
	local saves = DataStoreService:GetDataStore(service("PlayerDataService")._PROFILE_STORE_NAME)
	local key, id = `Player_{userId}`, tostring(userId)

	local ok, answer = pcall(function(): string
		local saved: any = saves:GetAsync(key) or {}
		local session, save = saved.MetaData or {}, saved.Data or {}
		if session.ActiveSession and os.time() - session.LastUpdate < DEAD_SESSION_SECONDS then
			return `❌ {save.Name} is in the game right now. Nothing was deleted, try again after they leave`
		end

		local name, clanId = save.Name or "", save.ClanId or ""
		if clanId ~= "" then
			service("ClanService"):Forget(clanId, id, name)
			service("WarService"):Forget(clanId, id, name)
		end
		for _, ranking in RANKINGS do
			DataStoreService:GetOrderedDataStore(ranking):RemoveAsync(id)
		end
		saves:RemoveAsync(key)
		return if saved.Data then `✅ Deleted everything about {name} ({id})` else `✅ Player {id} has no save`
	end)
	return if ok then answer else `❌ Not finished, please run it again: {answer}`
end
