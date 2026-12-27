return {
    Name = "setdata",
    Aliases = { "setstats", "give" },
    Description = "ตั้งค่าข้อมูลผู้เล่น (Crystals, Aethers, Gems, Level, Attributes.Endurance)",
    Group = "Admin",
    Args = {
        {
            Type = "player",
            Name = "ผู้เล่น",
            Description = "ผู้เล่นที่ต้องการตั้งค่าข้อมูล",
        },
        {
            Type = "string",
            Name = "ฟิลด์",
            Description = "ฟิลด์ข้อมูล: Crystals, Aethers, Gems, Level, Experience, Trophies, ShieldUntil, Raids, Moonstones, Daily.Day",
        },
        {
            Type = "number", -- ✅ เปลี่ยนจาก string เป็น number
            Name = "จำนวน",
            Description = "จำนวนที่ต้องการเพิ่ม/ลด (ใช้ค่าลบเพื่อลด)",
        },
    },
}
