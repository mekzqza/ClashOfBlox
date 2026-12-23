opt server_output = "src/ServerScriptService/Services/Core/ZapServer.lua"
opt client_output = "src/ReplicatedStorage/Shared/ZapClient.lua"

type BuildingEntry = struct {
    BuildingId: string.utf8,
    Gridx: u16,
    Gridz: u16,

    BuildingEnum: u8,
    BuildingLevel: u8,
    EndTime: u32,
    LastCollectedTime : u32,
}

type DataKey = enum {
    Crystals,
    Aethers,
    Gems,
    Level,
    Experience,
    BuildingCount,
    BuilderHutSlot,
    MapSkin,
    Troops
}

type CollectorData = struct {
   Timestamp: u32,
    ProductionRate: u32,
    Capacity: u32,
}

type Collector = struct {
    CrystalCollector: CollectorData,
    AetherCollector: CollectorData,
}

type TrainedTroop = struct {
    UnitEnum: u8,
    DoneAt: u32,
}

event LoadSnapshot = {
    from: Server,
    type: Reliable,
    call: SingleAsync,
    data: struct {
        Crystals: u32,
        Aethers: u32,
        Gems: u32,
        Level: u32,
        Experience: u32,
        Buildings: BuildingEntry[],
        BuildingCount: u32,
        BuilderHutSlot: u8,
        MapSkin: u8,
        Troops: TrainedTroop[],
    }
}

event PlayerRequestPalceBulidings = {
    from: Client,
    type: Reliable,
    call: SingleAsync,
    data: struct {
        Gridx: u16,
        Gridz: u16,
        BuildingEnum: u8,
        Position: Vector3
    }
}

type TroopEntry = struct {
    UnitEnum: u8,
    TroopCount: u16,
    TroopLevel: u8,
}

event TrainTroop = {
    from: Client,
    type: Reliable,
    call: SingleAsync,
    data: struct {
        UnitEnum: u8,
    }
}

event FoundRaid = {
    from: Server,
    type: Reliable,
    call: SingleAsync,
    data: struct {
        MapSkin: u8,
        Buildings: BuildingEntry[],
        Troops: TroopEntry[],
        IsPractice: boolean,
    }
}

event DeployTroop = {
    from: Client,
    type: Reliable,
    call: SingleAsync,
    data: struct {
        UnitEnum: u8,
        Gridx: u8,
        Gridz: u8,
        Tick: u16,
    }
}

event RaidEnded = {
    from: Client,
    type: Reliable,
    call: SingleAsync,
    data: struct {
        Tick: u16,
    }
}

event PlayerRquestRaid = {
    from: Client,
    type: Reliable,
    call: SingleAsync,
}

event PlayersCreateBuilding = {
    from: Server,
    type: Reliable,
    call: ManyAsync,
    data: struct {
        BuildingTypeEnum: u8,
        Position: Vector3
    }
}

event AssingZoneOwner = {
    from: Server,
    type: Reliable,
    call: SingleAsync,
    data: struct {
        FolderName:string.utf8 ,
    }
}

event ClientReady = {
    from: Client,
    type: Reliable,
    call: SingleAsync,
}

event PlayerDataUpdate = {
    from: Server,
    type: Reliable,
    call: ManyAsync,
    data: struct {
        Key: DataKey,
        Value: unknown
    }
}

event PlayerClickCollector = {
    from: Client,
    type: Reliable,
    call: SingleAsync,
    data: struct {
        CollectorType: string.utf8,
    }
}

event ConstructionComplete = {
    from:Client,
    type: Reliable,
    call: SingleAsync,
    data: struct {
    BuildingId: string.utf8,
    }
}

event UpdateBuildingPosition = {
    from: Client,
    type: Reliable,
    call: SingleAsync,
    data: struct {
        BuildingId: string.utf8,
        Gridx: u16,
        Gridz: u16,
        Position: Vector3
    }
}
