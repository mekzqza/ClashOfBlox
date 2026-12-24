return {
    Name = "testpathfinding",
    Aliases = { "path" },
    Description = "Drops a Goblin and a Barbarian on the base you are raiding, to watch how they walk",
    Group = "Debug",
    Args = {
        {
            Type = "integer",
            Name = "gridX",
            Description = "Cell (default 5)",
            Optional = true,
        },
        {
            Type = "integer",
            Name = "gridZ",
            Description = "Cell (default 5)",
            Optional = true,
        },
    },

    ClientRun = function(context, gridX, gridZ)
        local ReplicatedStorage = game:GetService("ReplicatedStorage")
        local EventBus = require(ReplicatedStorage.SystemsShared.EventBus)
        local Events = require(ReplicatedStorage.Shared.Events)

        local BattleController = _G.ControllerLocator:Get("BattleController")
        if not BattleController then
            return "❌ BattleController not found"
        end
        if not BattleController:GetRaid() then
            return "❌ Start a raid first, then run this again"
        end

        gridX, gridZ = gridX or 5, gridZ or 5
        for unitEnum = 1, 2 do
            EventBus:Emit(Events.LOCAL_DEPLOY_UNIT, {
                UnitEnum = unitEnum,
                UnitLevel = 1,
                GirdPosition = { GridX = gridX, GridZ = gridZ },
            })
        end
        return `✅ Dropped two troops at {gridX},{gridZ}. The server doesn't know them, so the result won't match`
    end,
}
