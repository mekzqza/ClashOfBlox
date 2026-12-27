opt server_output = "src/ServerScriptService/Services/Core/ZapServer.lua"
opt client_output = "src/ReplicatedStorage/Shared/ZapClient.lua"

-- ชื่อ event ในไฟล์นี้ต้องตรงกับใน Events.luau: ตัวจัดการทั้งสองฝั่งจับคู่กันจากชื่อ

-- ── ผู้เล่น → server ─────────────────────────────────────────────
-- ระบุชนิดของทุกช่อง: Zap ทิ้งข้อความที่ผิดรูปให้ก่อนถึง service

event C2S_CLIENT_READY = {
    from: Client,
    type: Reliable,
    call: SingleAsync,
}

event C2S_PLAYER_REQUEST_PLACE = {
    from: Client,
    type: Reliable,
    call: SingleAsync,
    data: struct {
        Gridx: u16,
        Gridz: u16,
        BuildingEnum: u8,
        -- กำแพงทั้งแถว: ช่องสุดท้ายของแถว
        ToX: u16?,
        ToZ: u16?,
    }
}

event C2S_UPDATE_BUILDING_POSITION = {
    from: Client,
    type: Reliable,
    call: SingleAsync,
    data: struct {
        BuildingId: string.utf8,
        Gridx: u16,
        Gridz: u16,
        Others: string.utf8(..40)[..49]?,
        IsTurned: boolean?,
    }
}

event C2S_BUILDING_ACTION = {
    from: Client,
    type: Reliable,
    call: SingleAsync,
    data: struct {
        BuildingId: string.utf8,
        Action: enum { Upgrade, FinishNow, Clear },
        Others: string.utf8(..40)[..124]?,
    }
}

event C2S_PLAYER_CLICK_COLLECTOR = {
    from: Client,
    type: Reliable,
    call: SingleAsync,
    data: struct {
        CollectorType: string.utf8,
    }
}

event C2S_BUY_WITH_GEMS = {
    from: Client,
    type: Reliable,
    call: SingleAsync,
    data: struct {
        Offer: enum { Crystals, Aethers, Shield },
    }
}

event C2S_COLLECT_DAILY = {
    from: Client,
    type: Reliable,
    call: SingleAsync,
}

event C2S_TROOP_ACTION = {
    from: Client,
    type: Reliable,
    call: SingleAsync,
    data: struct {
        UnitEnum: u8,
        Action: enum { Train, Upgrade, FinishNow, Recover, Cancel, Dismiss },
    }
}

event C2S_ARMY_ACTION = {
    from: Client,
    type: Reliable,
    call: SingleAsync,
    data: struct {
        Slot: u8,
        Action: enum { Save, Train },
    }
}

event C2S_WEAR_ITEM = {
    from: Client,
    type: Reliable,
    call: SingleAsync,
    data: struct {
        Item: string.utf8(..40),
        UnitEnum: u8,
    }
}

event C2S_SKILL_ACTION = {
    from: Client,
    type: Reliable,
    call: SingleAsync,
    data: struct {
        Action: enum { Roll, Upgrade, Carry },
        Skill: string.utf8(..40),
    }
}

event C2S_RAID_LOG_ACTION = {
    from: Client,
    type: Reliable,
    call: SingleAsync,
    data: struct {
        Id: string.utf8(..40),
        Action: enum { Replay, Revenge },
    }
}

event C2S_REQUEST_LEADERBOARD = {
    from: Client,
    type: Reliable,
    call: SingleAsync,
}

event C2S_REQUEST_FINDING_RAID = {
    from: Client,
    type: Reliable,
    call: SingleAsync,
}

event C2S_RAID_TARGET_ARRIVED = {
    from: Client,
    type: Reliable,
    call: SingleAsync,
}

event C2S_DEPLOY_TROOP = {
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

event C2S_USE_SKILL = {
    from: Client,
    type: Reliable,
    call: SingleAsync,
    data: struct {
        Skill: string.utf8(..40),
        Tick: u16,
    }
}

event C2S_RAID_ENDED = {
    from: Client,
    type: Reliable,
    call: SingleAsync,
    data: struct {
        Tick: u16,
    }
}

event C2S_REQUEST_TOP_CLANS = {
    from: Client,
    type: Reliable,
    call: SingleAsync,
}

event C2S_CLAN_ACTION = {
    from: Client,
    type: Reliable,
    call: SingleAsync,
    data: struct {
        Action: enum { Search, Create, Join, Leave, Kick, Promote, Demote, MakeLeader, Say, AskTroops, Give },
        Text: string.utf8(..60)?,
        UserId: f64?,
        Number: u8?,
        Count: u8?,
    }
}

event C2S_WAR_ACTION = {
    from: Client,
    type: Reliable,
    call: SingleAsync,
    data: struct {
        Action: enum { Show, Start, Attack, Collect },
        UserId: f64?,
    }
}

-- ── server → ผู้เล่น ─────────────────────────────────────────────
-- Events.S2C_* ทุกตัวใช้ช่องนี้ร่วมกัน เพิ่มข้อความใหม่จึงไม่ต้องแก้ไฟล์นี้

event ServerMessage = {
    from: Server,
    type: Reliable,
    call: SingleAsync,
    data: struct {
        Event: string.utf8,
        Data: unknown,
    }
}
