# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

ClashOfBlox is a Roblox game (Clash of Clans-inspired base builder) written in **Luau** (strict mode). The project uses **Rojo** to sync source files into Roblox Studio.

## Commands

All tools are managed via `aftman` (see `aftman.toml`).

```bash
rojo serve                      # Start dev server (sync to Roblox Studio)
rojo build -o "Game.rbxlx"     # Build to place file

wally install                   # Install Lua packages into Packages/

zap network.zap                 # Regenerate ZapServer.lua and ZapClient.lua from network.zap schema

selene src/                     # Lint
stylua src/                     # Format
``` 

### Testing / Type-checking outside Roblox Studio (Lune + luau-lsp)

โปรเจ็คนี้รัน/เช็คโค้ดได้โดย **ไม่ต้องเปิด Roblox Studio**:

```bash
lune run tests/run        # รัน unit test ทุกไฟล์ (tests/*.test.luau)
lune run scripts/analyze  # type-check ทั้งโปรเจ็ค (regenerate sourcemap + luau-lsp analyze)
```

- `tests/harness.luau` สร้าง fake `game`/`require` จาก `sourcemap.json` แล้วรันโมดูลจริงด้วย `luau.load`
  (custom environment) — เขียนเทสได้ทั้งแบบ mock dependency และ require โมดูลจริง ดู `tests/README.md`
- `scripts/analyze.luau` ดาวน์โหลด `globalTypes.d.luau` ให้อัตโนมัติ และกรอง noise (`[INFO]`,
  บรรทัดรายงานซ้ำ `[game/...]`) — exit code = 1 เมื่อพบ TypeError
- รันไฟล์เทสเดี่ยว: `lune run tests/<ชื่อ>.test.luau`
- หลังแก้เรื่องใหญ่ ให้ผู้เล่นสุ่มช่วยหาบั๊ก: `lune run tests/Monkey.test.luau 100 119` (เลขเดิม = เกมเดิมเสมอ)
- `sourcemap.json` และ `globalTypes.d.luau` ถูก gitignore (สร้าง/ดาวน์โหลดใหม่ได้เสมอ)

## Architecture

### Boot Lifecycle

Both server and client follow the same **Init → Start** two-phase lifecycle with timeout protection.

**Server** (`Server.server.luau`): Services are instantiated and booted in layers via `Promise.all`. Layers execute sequentially; services within a layer execute in parallel.

```
Layer 1 (Core):     CmdrService, ServerNetWorkHandler
Layer 2 (Data):     PlayerDataService, FirstLoadService
Layer 3 (GamePlay): BattleService, RaidService, TroopService, TrophyService, GridService, BuildingService,
                    ClanService, WarService
Layer 4 (Economy):  ResourceService, ExperienceService, GemService
```

To add a service, add one line to `LAYERS` in `Server.server.luau`.

**Client** (`Client.client.luau`): Same pattern but called "controllers". Categories: Core → Inputs → Gameplay → UI → Visuals → Dev (Dev skipped in production).

### Dependency Injection

- **Server**: `ServiceLocator` (ServerScriptService/Utils) — call `ServiceLocator:Get("ServiceName")` to fetch a service instance.
- **Client**: `ControllerLocator` (StarterPlayerScripts/Core) — same pattern client-side.
- Services/controllers must not call each other during `Init()`, only during `Start()` (dependencies are guaranteed ready by then).

### Networking (Zap)

`network.zap` is the **source of truth** for all remote calls. Never edit `ZapServer.lua` or `ZapClient.lua` directly — regenerate them with `zap network.zap`.

Messages are wired **by name**, so `ServerNetWorkHandler` and `ClientNetworkController` never need editing:

- `C2S_*` (player → server): declare it in `network.zap` with every field typed (Zap drops malformed messages) and add the same name to `Events.luau`. The client emits it, the server listens to it and finds the sender in `data.Player`.
- `S2C_*` (server → player): add the name to `Events.luau` only. The server emits it with `Player = <who gets it>`, the client listens to the same name.
- `LOCAL_*`: stays on one machine.

```lua
EventBus:Emit(Events.C2S_TRAIN_TROOP, { UnitEnum = 1 })                       -- client
EventBus:On(Events.C2S_TRAIN_TROOP, function(data) ... data.Player ... end)   -- server
```

### EventBus

`ReplicatedStorage/SystemsShared/EventBus.luau` is the internal pub/sub bus. All event names are pre-registered in `ReplicatedStorage/Shared/Events.luau` — emitting an unregistered event throws an error (strict mode).

```lua
-- Emit
EventBus:Emit(Events.SOME_EVENT, player, payload)

-- Listen
EventBus:On(Events.SOME_EVENT, function(player, payload) ... end)

-- Player-scoped cleanup
EventBus:OnForPlayer(player, Events.SOME_EVENT, handler)
EventBus:CleanupPlayer(player)
```

### IdempotentGuard

`ReplicatedStorage/Utils/IdempotentGuard.luau` prevents double-initialization (important during Rojo hot-reload). Every service/controller creates one:

```lua
local guard = IdempotentGuard.new("ServiceName", true)
-- In Init():  if not guard:MarkInitialized() then return end
-- In Start(): if not guard:MarkStarted() then return end
```

### Data Layer

`PlayerDataService` wraps ProfileService. Key rules:
- Use `PlayerDataService:WaitForData(player)` before reading the data of a player who may still be joining. It rejects when they leave. It has no timeout on purpose: when a server crashed, their save stays locked for up to two minutes.
- Use `PlayerDataService:Set(player, "Crystals", value)`. It also updates the player's screen.
- Dot-notation keys (`"PlayerBuildings.id"`) work for nested access but **bypass validation rules** (rules only apply to root keys).
- `_version` is an internal field — never call `Increment` on it.
- `Set` / `Increment` also send the changed field to its owner, nested keys included (`Set(player, "PlayerBuildings.n5", nil)` = the building is gone). Fields that start with `_` stay on the server.
- `Spend(player, "Crystals", 100)` takes the money and returns `true`, or tells the player "Not enough Crystals" and returns `false`.
- To refuse a request, emit `S2C_NOTICE { Player, Text }`: the player sees the text for 3 seconds.
- A new field needs only a default in `_DEFAULT_DATA`. To change the shape of old saves, add a function at the end of `MIGRATIONS`; never edit or remove one that players already had.
- Things paid with Robux go through `GrantOnce(player, receiptId, key, amount)`: once per receipt, and `true` only after it is really saved. Product ids are in `GemShop.luau`; an `Id` of 0 hides the button.
- `erasedata <user id>` (command bar) deletes everything about a player. A new DataStore that holds user ids or names must be cleared there too: `CmdrCommands/eraseDataServer.lua`.

On the client, `PlayerDataController` holds a read-only copy and emits `LOCAL_DATA_CHANGED { Key, Value }` for every field that changes, first load included. Draw from that one event; never change the copy yourself or guess what the server will answer.

`ReplicatedStorage/Shared/BaseStats.luau` computes everything that follows from the buildings (storage size, busy builders, what a mine holds). Both sides call it, so do not store those numbers anywhere.

### UI in code

`ReplicatedStorage/Utils/Ui.luau` (client only) draws every screen, so they all look the same and all of it is in git. A window is one function that returns its rows. It is called again every second and on every data change, so it can simply read the current numbers:

```lua
local window = Ui.window("Example", function()
	return {
		{
			Picture = Ui.picture("Units", "Goblin", 1),
			Title = "Goblin",
			Buttons = { Ui.buy("Train", "Aethers", 5, train) },
		},
	}
end)
Ui.menuButton("Example", "Example", window.Toggle) -- its place, icon and colour are in the table MENU in Ui.luau
```

- The types at the top of `Ui.luau` say what a row, a button and a card can show. Colours, fonts and sizes are there too: change them there, not in a window.
- An icon is a name from `Icons.luau`, like `Crystals` or `Time`. Behind the name is an image id or an emoji.
- `Ui.buy` makes a button with a price, and shows it in red when there is too little. `WhyNot` turns any button grey and is the answer to a tap on it. `Sure` asks first, for things that cannot be undone.
- Things that can be tapped have a dark outline and a thick bottom edge. Things that cannot be tapped have neither.
- Sizes are written for a screen of 1000 x 480 (windows: 700 x 480) and scale with the real one. Give an icon a fixed size: Roblox measures emoji wrong.
- What covers what is the `DisplayOrder`: menu and money 5, panels and raid screens 6, windows 20, messages 50. Only one window is open at a time.
- When something changes that is not in the save, call `Ui.refreshSoon()`. It draws everything once, at the end of the frame.
- The old screens from Studio are still in `StarterGui`, but no code uses them. `MainDisplayController` removes the copies that a player gets.

The tutorial is the list `STEPS` in `TutorialVisualize.luau`. A step is done when `IsDone(save)` says so, so nothing extra is saved. `Targets` are the names of buttons and cards, so two of them that can be visible together need different names. `Building` points at a building in the village instead, for example when the player can pay for its upgrade.

### Effects and sound

- Every sound is one line in `ReplicatedStorage/Utils/Sounds.luau`, played with `Sounds.play("Place")`. The ids are files that ship with Roblox; replace an `Id` to use your own.
- `Effects.attack` (`ReplicatedStorage/Utils/Effects.luau`) draws every attack and plays its sound. The field `Look` in `BuildingConfig` and `UnitConfig` picks the picture: `Arrow`, `Cannon`, `Mortar`, `Magic`, `Zap`, `Beam`, `Slash`, `Bomb` or `Gust`. Without `Look` it is a punch.
- The pictures are in `ReplicatedStorage/Utils/CombatEffects.luau` (client only, two models in `Assets.VFX`), together with spells, flying loot, level up and fireworks. They are only for looking at and may never change a battle: the damage is already done when they start. `CombatEffects.clear()` removes all of them at once.
- `ReplicatedStorage/Utils/Motion.luau` moves the parts of a building. Every `Motor6D` in a building model moves by its own attributes: `Spin` (radians per second), and `Bob` (studs), `Turn`, `Sway` (radians) as a wave with `Speed` and `Phase`. A waving flag needs no code.
- In a tower, the joint `Aim` turns its -Z side to the target. `Kick` (studs) is the recoil, and `Muzzle` (Vector3, seen from the joint) is where the shot leaves. Only the parts that stand still are anchored; the rest hangs on them by joints and welds.
- A troop without an animation for a state hops and lunges in code (`UnitController:Motion`). Put the id in `AnimationId` in `UnitConfig.luau` and the code version stops for that state. A unit model stands on its `HumanoidRootPart`, or on its `PrimaryPart` when it has none (the Golem).

### Grid & Building Systems

- Grid cell size = **4 studs**. All positions snap to grid with a 0.5 stud offset.
- `GridService` tracks valid/occupied cells per zone. Each player owns one zone (assigned on join). When all zones are taken, players wait in line for the next free one.
- `BuildingService` is the only writer of buildings: it checks a request, saves the record through `PlayerDataService`, and finishes constructions when their time is up.
- `BuildingController:Apply(id, record)` is the only way a building appears, moves, changes or disappears on screen. It runs when the save changes, so a refused move snaps back by itself.
- Building dimensions and stats live in `ReplicatedStorage/Shared/BuildingConfig.luau`. Building type IDs are in `GameEnum.luau`.
- Write only level 1 of a building or a troop: `LevelGrowth.luau` computes levels 2 to 5 from the level before (`GROWTH` in `BuildingConfig` and `UnitConfig`). To set a value yourself, add `[3] = { UpgradeCost = 4000 }`.
- Timers are saved as the time they end, never counted down. `Army.LevelOf` and `Army.CountReady` compare that time with now, so things also finish while the owner is offline.
- `TownHallConfig.luau` says how many of each building, and up to which level, every Nexus level allows. A building that is not listed cannot be built.
- A new building needs three things: a number in `GameEnum`, an entry in `BuildingConfig` and a line in `TownHallConfig`. The shop, the panel and the computer's bases then have it by themselves.
- The category `Decoration` is for things that are only for looking at, and `Obstacle` for trees and stones that grow. Neither is part of a raid.
- Some buildings change a number that is written elsewhere: the Spell Forge (space for spells), the Rune Lab (time of a troop upgrade) and the Alliance Hall (space for clan troops). So ask `Army.Space`, `Army.FreeSpace`, `Army.LevelData` and `ClanConfig.GiftSpace`, on both sides.
- The Reward Chest is a mine that makes Gems. Gems have no storage, and nobody can steal them.
- Every building and troop has two models in `Assets`, named after the level they start at: `1` and `4`. A level without its own model uses the one below it, slightly bigger. Without any model it becomes a box with its name on it (`Utils/Placeholder.luau`), so features can be played before the art exists.
- The Nexus, the hero camp and the turret got new models. The ones from before are kept in `ServerStorage.OldModels`.

### Battle Rules

- `ReplicatedStorage/Shared/Simulation.luau` holds every battle rule. The client draws it live, the server plays the same fight again to decide the result, and replays play it a third time. All three must agree, so nothing in it may use `math.random`, a clock, or the order of `pairs`.
- When you change a rule or a number of a troop or building, add one to `Simulation.VERSION` and copy the new value into `GOLDEN` in `tests/Simulation.test.luau`. Old replays then switch off instead of showing a wrong fight.
- What a troop likes to attack, its splash damage and its army space are fields in `UnitConfig.luau`.
- A spell is an entry in `UnitConfig` with a `Spell` field: trained, stored and deployed like a troop, but it can land anywhere and leaves no unit behind.
- A trap is a defence with the category `Trap`: attackers cannot see it, it fires once, and it is not part of the no-drop zone (that would give it away).
- `HeatUp` makes a tower stronger with every shot at the same target (`Simulation.MAX_HEAT` is the limit). `Push` throws a troop back, and is only for towers with `Targets = "Air"`: a troop on the ground could land inside a wall.
- Everything that stands in the way costs 12 extra steps. A troop walks around it, or breaks it when the way around is longer. Walls, traps and obstacles give no stars.
- Troops cannot be dropped within 2 cells of a building or wall.
- A hero (`UnitConfig.IsHero`) is not trained and takes no army space. After a raid it rests for `RecoverTime` seconds (`HeroReadyAt` in the save).
- When there is nobody to raid, `ComputerBase.luau` makes a base as strong as the raider's Nexus allows (`Target.UserId` is `RaidConfig.COMPUTER`). It gives loot but no trophies, and the raider keeps their shield. The buildings come from `TownHallConfig`, so a new kind of building shows up in it by itself.
- A beginner (`RaidConfig.IsBeginner`: fewer than `BEGINNER_RAIDS` finished raids) only meets the computer, and nobody finds them. Clan wars ignore this. It counts raids and not hours, because raiding a player ends a shield.
- `RaidService` ignores raid requests until the player's screen answers `C2S_RAID_TARGET_ARRIVED`. Otherwise a second request on a slow connection could replace a fight that has already started.

### Clans

- `ClanService` owns every clan: one DataStore key per clan, and the key is the clan's name. Change a clan only with `ClanService:Change(clanId, function(clan) ... end)`. Return a text from the function to cancel and say why. The function can run more than once, so never pay or send anything inside it.
- A new button on the clan page is a name in the `enum` of `C2S_CLAN_ACTION` and a function with the same name in `Actions`.
- To change the save of someone who may be offline or on another server, send a letter: `PlayerDataService:SendMail(userId, { Kind = "Gift", ... })`. A new kind of letter is a new function in `Mail.luau`.
- `WarService` pairs clans in one shared list and keeps one record per war. The numbers are in `WarConfig.luau`. A war attack is a normal raid whose `Target` has a `War` field: nothing to steal, no trophies.

## Key Conventions

- **Strict Luau types** are enforced (`.luaurc` sets `strict = true`). Add type annotations to all new functions.
- Services are plain tables with `__index` metatable, not OOP classes. `ServiceName.new()` returns the instance.
- Path aliases in `.luaurc`: `@SS` = `ServerScriptService`, `@RS` = `ReplicatedStorage`.
- `network.zap` schema drives the network layer — add new remotes there first, then regenerate.
