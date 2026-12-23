local ServerScriptService = game:GetService("ServerScriptService")
local ServiceLocator = require(ServerScriptService.Utils.ServiceLocator)

return function(context, targetPlayer: Player, fieldsString: string)
    local PlayerDataService = ServiceLocator:Get("PlayerDataService")


        if  fieldsString == "RESET_ALL_FIELD" then
        PlayerDataService:ResetAllData(targetPlayer)
        return "✅ All data reset for player: " .. targetPlayer.Name
    end

    local fieldList = {}
    for field in string.gmatch(fieldsString, "[^,]+") do
        local trimmed = string.gsub(field, "^%s*(.-)%s*$", "%1") -- Trim whitespace
        if trimmed ~= "" then
            table.insert(fieldList, trimmed)
        end
    end


    local defaults = PlayerDataService._DEFAULT_DATA
    for _, field in fieldList do
        if defaults[field] == nil then
            return "❌ Unknown field: " .. field
        end
        PlayerDataService:Set(targetPlayer, field, PlayerDataService:_deepClone(defaults[field]))
    end

    return "✅ Reset " .. #fieldList .. " field(s) for player: " .. targetPlayer.Name
end
