--!strict
-- กลับไปเริ่มใหม่ทั้งหมดเหมือนเพิ่งเข้าเกมครั้งแรก ต่างจาก resetdata ตรงที่ออกจากคลันและอันดับถ้วยด้วย
-- ใบเสร็จ Robux ไม่ได้อยู่ในข้อมูลที่ล้าง ของที่เคยซื้อจึงไม่ถูกให้ซ้ำ
local ServerScriptService = game:GetService("ServerScriptService")
local ServiceLocator = require(ServerScriptService.Utils.ServiceLocator)

local function service(name: string): any
	return ServiceLocator:Get(name)
end

return function(_, player: Player): string
	if service("BattleService"):IsRaiding(player) then
		return `❌ {player.Name} is in a raid. Try again when they are home`
	end
	local problem = service("ClanService"):Leave(player) -- ก่อนล้าง: หลังจากนั้นไม่มีใครรู้ว่าอยู่คลันไหน
	if problem then
		return `❌ Nothing was changed: {problem}`
	elseif not service("PlayerDataService"):ResetAllData(player) then
		return `❌ The save of {player.Name} is not open`
	end
	service("TrophyService"):Submit(player.UserId, 0)
	return `✅ {player.Name} starts again from zero`
end
