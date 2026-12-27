# ทดสอบโค้ดนอก Roblox Studio (Lune)

ระบบนี้ให้รันและทดสอบโมดูล Luau ของโปรเจ็ค **โดยไม่ต้องเปิด Roblox Studio**
ผ่าน [Lune](https://lune-org.github.io/docs) (ติดตั้งแล้วใน `aftman.toml`)

## รันเทส

```bash
lune run tests/run                         # รันทุกไฟล์ tests/*.test.luau
lune run tests/BuildingStore.test.luau     # รันไฟล์เดียว
```

exit code = 0 เมื่อผ่านหมด, ≠ 0 เมื่อมีเทสล้มเหลว (ใช้ใน CI ได้)

## ไฟล์ในโฟลเดอร์นี้

| ไฟล์ | หน้าที่ |
|---|---|
| `harness.luau` | สร้าง fake `game` + `require` จาก `sourcemap.json` เพื่อรันโมดูลจริง |
| `world.luau` | ทั้งเกมนอก Studio: บูต server และ client จริง หลายเซิร์ฟเวอร์ หลายผู้เล่น นาฬิกาเดียวกัน |
| `testkit.luau` | assertion จิ๋ว (`eq`, `ok`, `isNil`, `notNil`, `throws`) + ตัวรัน |
| `run.luau` | ค้นหาและรันไฟล์ `*.test.luau` ทุกไฟล์พร้อมกัน (แต่ละไฟล์เป็น subprocess) |
| `*.test.luau` | ไฟล์เทส |
| `Studio.test.luau` | เล่นตามตาราง "play it" ใน `ROADMAP.md`: ผู้เล่นจำลองสองคนแบบ Server & Clients ใน Studio |
| `Monkey.test.luau` | ผู้เล่นสามคนกดมั่ว (คนหนึ่งโกง) เซิร์ฟเวอร์ล่ม เน็ตช้า แล้วเช็คว่าจอกับ server ยังตรงกัน |
| `Balance.test.luau` | กองทัพเก้าแบบบุกฐานของคอมพิวเตอร์ทุก level: ดาวต้องอยู่ในขอบเขต ใส่จำนวน raid ต่อท้ายแล้วได้ตาราง (`lune run tests/Balance.test.luau 20`) |
| `Commands.test.luau` | คำสั่งทุกตัวในแถบ Cmdr (F2) ยังทำงาน และคนที่ไม่ใช่แอดมินใช้ไม่ได้ |

## harness ทำงานยังไง

โมดูล Roblox เรียก `game:GetService(...)` และ `require(game.X.Y)` ซึ่ง Lune ไม่มีให้ตรง ๆ
harness จึง:

1. อ่าน `sourcemap.json` (สร้างด้วย `rojo sourcemap`) → สร้าง tree ของ "fake Instance"
   ที่ map ชื่อ Instance ไปยังไฟล์จริงบนดิสก์
2. รันซอร์สของโมดูลด้วย `luau.load(src, { environment = ..., injectGlobals = true })`
   โดยยัด `game` (fake DataModel) และ `require` (resolver ของเราเอง) เข้าไปใน environment
3. `require(node)` จะ:
   - คืน **mock** ถ้าลงทะเบียนไว้
   - ไม่งั้นอ่านไฟล์ของ node นั้นมารัน (แล้ว cache ผลไว้)

> ⚠️ ก่อนรันเทส ต้องมี `sourcemap.json` — `scripts/analyze.luau` สร้างให้อยู่แล้ว
> ถ้ายังไม่มี/เพิ่มไฟล์ใหม่ ให้รัน `rojo sourcemap default.project.json -o sourcemap.json`

## เทสทั้งเกมด้วย world.luau

ฟีเจอร์ที่ข้ามไปมาระหว่าง server กับ client (วางตึก, raid, ฝึกทหาร) ให้เทสผ่าน `world.luau`
มันรัน `Server.server.luau`, `Client.client.luau`, Zap และ ProfileService ตัวจริง
ของปลอมมีแค่บริการของ Roblox (DataStore, RemoteEvent, Instance, เวลา)

```lua
local me, world = World.solo({ Crystals = 1000 })  -- field ในเซฟที่ต่างจากผู้เล่นใหม่
me:place("ArcaneTurret", 2, 2)                      -- ลากจากร้านแล้วกดยืนยัน
world:step(20)                                      -- เวลาผ่านไป 20 วินาที (ไม่ต้องรอจริง)
testkit.eq(me:data().Crystals, 850)                 -- เซฟฝั่ง server
testkit.ok(me:sees("2/2", "Builders"))              -- ผู้เล่นเห็นคำพวกนี้ในปุ่ม แถว หรือการ์ดเดียวกัน (ไอคอนอ่านเป็นชื่อของมัน)
world:check()                                       -- ไม่มี error ค้างที่ไหนเลย
```

สร้างสถานการณ์แย่ๆ ได้ด้วย:

| เขียน | เกิดอะไรขึ้น |
|---|---|
| `world:save(8, { ... })`, `world:rival(8, { ... })` | คนที่เคยเล่นมาแล้ว: ตีครบ 3 ครั้ง ไม่ใช่มือใหม่ (ใส่ `Raids = 0` ถ้าอยากได้มือใหม่) |
| `server:join({ UserId = 7, Name = "Me" })` โดยไม่มีเซฟ | มือใหม่จริงๆ: เจอแต่ฐานของคอมพิวเตอร์ และไม่มีใครหาเจอ |
| `World.new({ latency = 0.4, storeDelay = 1.5 })` | เน็ตช้า, DataStore ช้า (วินาที) |
| `world.ds = "down"` / `"hang"` / `"unpublished"` / `"ok"` | DataStore ล่ม / ไม่ตอบ / เกมยังไม่เผยแพร่ / กลับมาปกติ |
| `World.new({ studio = true })` | เหมือนกด Play ใน Studio |
| `server:leave(me)`, `server:crash()` | ผู้เล่นออก, เซิร์ฟเวอร์ล่มโดยไม่ได้เซฟ |
| `world:skip(3600)` | ข้ามไปหนึ่งชั่วโมง เร็วกว่า `step` มาก (ขยับแค่ปฏิทิน) |
| `me:forge("C2S_...", { ... })` | คนโกงส่งข้อความเองโดยไม่ผ่านปุ่ม |

สิ่งที่ `world.luau` บอกไม่ได้: หน้าตา, ฟิสิกส์ และแอนิเมชัน → ต้องเล่นจริง

### เมื่อผู้เล่นสุ่มเจอบั๊ก

มันบอกเลขเกม (seed) มาด้วย รันเลขนั้นเลขเดียวจะได้เกมเดิมเป๊ะทุกครั้ง: `lune run tests/Monkey.test.luau 163 163`
หาเจอแล้วเขียนเทสเล็กๆ ของบั๊กนั้นแยกไว้ในไฟล์อื่น เพราะพอแก้เกมหรือแก้ตัวเทส เลขเดิมจะกลายเป็นเกมใหม่

## เขียนเทสใหม่

ตั้งชื่อไฟล์ลงท้าย `.test.luau` แล้ววางในโฟลเดอร์ `tests/`
ราคา, HP และดาเมจให้อ่านจาก config (`World.UnitConfig`, `World.BuildingConfig`) ไม่ใช่เขียนเลขลงในเทส: ปรับสมดุลเกมแล้วเทสจะได้ไม่พัง

```lua
--!strict
local process = require("@lune/process")
local testkit = require("./testkit")
local Harness = require("./harness")

testkit.test("คำอธิบายเทส", function()
    local h = Harness.new()

    -- mock dependency ที่ไม่อยากให้รันจริง (path = ไม่ต้องมี "game." นำหน้า)
    h:mock("ReplicatedStorage.Shared.Events", {})

    -- require โมดูลที่จะทดสอบ
    local Store = h:require("StarterPlayer.StarterPlayerScripts.Core.BuildingStore")

    Store:AddBuilding("n1", 3, 5, 101, 1, 0, 0)
    testkit.eq(Store:GetBuildingData("n1").Gridx, 3)
end)

process.exit(testkit.run())  -- ปิดท้ายไฟล์เสมอ
```

`eq` ใช้กับตารางไม่ได้ เพราะ `==` ถามว่าเป็นตารางใบเดียวกันไหม ไม่ได้ดูของข้างใน: เทียบจำนวน ข้อความ หรือทีละช่องแทน

### mock เมื่อไหร่

- โมดูลที่ทดสอบ `require` ของที่พึ่งพา runtime ของ Roblox (เช่น `EventBus` ที่ connect
  `Players.PlayerRemoving`, หรือ package ที่ใช้ `task`) → **mock มันทิ้ง** เพื่อตัด dependency ออก
- โมดูล logic ล้วน (เช่น `Events`, config) → ปล่อยให้ harness โหลดไฟล์จริงได้เลย ไม่ต้อง mock

### API ของ Harness

- `Harness.new()` → สร้าง instance ใหม่ (state/cache สะอาด — ควรสร้างใหม่ต่อหนึ่งเทสเพื่อ isolate)
- `h:mock(path, value)` → ให้ `require(path)` คืน `value`
- `h:require(target)` → require ด้วย string path หรือ fake Instance node
- `h:getGame()` → fake DataModel root (ไว้สร้าง fake Instance เพิ่มเองได้)

## ข้อจำกัด (รู้ไว้ก่อนเจอ)

- `harness.luau` เดี่ยวๆ เหมาะกับ **โมดูล logic ล้วน** ถ้าต้องมี Instance, เวลา หรือเครือข่าย ใช้ `world.luau`
- `game:GetService("Players")` ฯลฯ ที่ไม่มีใน sourcemap จะได้ node ว่าง (index ลูกที่ไม่มีคืน `nil`)
  ถ้าโมดูลเรียกเมธอด runtime ของมันต่อจะ error — ให้ mock โมดูลที่เรียกใช้แทน
- ทุกครั้งที่ **เพิ่ม/ลบไฟล์** ต้อง regenerate `sourcemap.json` (`lune run tests/run` ทำให้เอง)

## เกี่ยวข้องกัน

ดู `scripts/analyze.luau` สำหรับ **type-check ทั้งโปรเจ็ค** (luau-lsp analyze) — คนละชั้นกับเทสนี้
(เทส = พฤติกรรม runtime, analyze = ความถูกต้องของ type แบบ static)
