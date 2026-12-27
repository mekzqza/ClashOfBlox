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
- ก่อนและหลังแก้ตัวเลขของทหารหรือตึก ให้ทำตารางนี้แล้วเทียบกัน: `lune run tests/Balance.test.luau 20` (เฉพาะ Nexus 3: `20 3`)
  มันบอกดาว ของที่ได้ และราคาของเก้ากองทัพ
- `sourcemap.json` และ `globalTypes.d.luau` ถูก gitignore (สร้าง/ดาวน์โหลดใหม่ได้เสมอ)

## Architecture

### Boot Lifecycle

Both server and client follow the same **Init → Start** two-phase lifecycle with timeout protection.

**Server** (`Server.server.luau`): Services are instantiated and booted in layers via `Promise.all`. Layers execute sequentially; services within a layer execute in parallel.

```
Layer 1 (Core):     CmdrService, ServerNetWorkHandler
Layer 2 (Data):     PlayerDataService, FirstLoadService
Layer 3 (GamePlay): BattleService, RaidService, TroopService, KitService, TrophyService, GridService,
                    BuildingService, ClanService, WarService
Layer 4 (Economy):  ResourceService, ExperienceService, GemService, DailyService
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
EventBus:Emit(Events.C2S_TROOP_ACTION, { UnitEnum = 1, Action = "Train" })    -- client
EventBus:On(Events.C2S_TROOP_ACTION, function(data) ... data.Player ... end)  -- server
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
- When a player leaves, the server emits `LOCAL_SAVE_CLOSING` just before the save closes. Whoever still has something to write does it there, without waiting. `BattleService` finishes a running replay this way, so the reward isn't lost.
- To refuse a request, emit `S2C_NOTICE { Player, Text }`: the player sees the text for 3 seconds.
- A new field needs only a default in `_DEFAULT_DATA`. To change the shape of old saves, add a function at the end of `MIGRATIONS`; never edit or remove one that players already had.
- Things paid with Robux go through `GrantOnce(player, receiptId, key, amount)`: once per receipt, and `true` only after it is really saved. Product ids are in `GemShop.luau`; an `Id` of 0 hides the button.
- The daily rewards are the list `WEEK` in `DailyConfig.luau`. They are only things without a storage limit (Gems, Moonstones), so a full storage never loses one. The save holds the number of the last day (`os.time() // 86400`), and a missed day resets nothing.
- `restart <player>` (command bar) puts a player who is in the game back to a new save, without a clan and without trophies.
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

- The types at the top of `Ui.luau` say what a row, a button and a card can show. Colours, fonts and sizes are there too: change them there, not in a window. Words are dark on paper (`Text`, `Soft`), light on wood (`Row`), and white with a dark outline on buttons. `Gold` is for the one main button of a screen.
- An icon is a name from `Icons.luau`, like `Crystals` or `Time`. Behind the name is an image id or an emoji.
- `Ui.buy` makes a button with a price, and shows it in red when there is too little. `WhyNot` turns any button grey and is the answer to a tap on it. `Sure` asks first, for things that cannot be undone. `Repeats` does it again and again while the button or card is held.
- Things that can be tapped have a dark outline and a thick bottom edge. Things that cannot be tapped have neither.
- Sizes are written for a screen of 1000 x 480 and scale with the real one. A window is 660 x 440; the last argument of `Ui.window` makes it wider. Give an icon a fixed size: Roblox measures emoji wrong.
- A row can hold `Cards` (normal, `Small` or `Tall`; only a tall one has `Slots`), and `Well` puts them in a dark frame. `Columns` puts lists next to each other, and each one scrolls by itself.
- `Ui.billboard` hangs a sign above something. With `true` at the end its size is fixed in the world, so it gets smaller together with the buildings when you zoom out (`STUDS_PER_UNIT`). Without it, the size on the screen is fixed: only for things you must tap or read at every zoom.
- `Ui.actionBar` is the bar at the bottom for the thing that is selected. It is a row too, but its buttons are big and show their `Icon`.
- What covers what is the `DisplayOrder`: menu and money 5, panels and raid screens 6, windows 20, messages 50. Only one window is open at a time.
- Something that is always on the screen registers with `Ui.onRefresh`, like the signs above buildings that have something to do. A new sign is one entry in `SIGNS` in `BuildingSignController.luau`.
- When something changes that is not in the save, call `Ui.refreshSoon()`. It draws everything once, at the end of the frame.
- `UnitPage.luau` draws the page of one troop, spell or hero inside the army window, and `ItemUi.luau` draws an item wherever it is shown.
- The old screens from Studio are still in `StarterGui`, but no code uses them. `MainDisplayController` removes the copies that a player gets.

The tutorial is the list `STEPS` in `TutorialVisualize.luau`. A step is done when `IsDone(save)` says so, so nothing extra is saved. `Targets` are the names of buttons and cards, so two of them that can be visible together need different names (a tab can have a `Name` that is not its text). `Building` points at a building in the village instead, for example when the player can pay for its upgrade.

### Effects and sound

- Every sound is one line in `ReplicatedStorage/Utils/Sounds.luau`, played with `Sounds.play("Place")`. The ids are our own uploads (made with ElevenLabs: never put the files themselves in git, the repo is public). `Volume` evens out how loud each file is, so set it again when you replace an `Id`. A new feature that needs a sound gets a name there with a borrowed file.
- An attack plays the sound with the name of its `Look`, and a spell or skill does the same, so a new `Look` needs a line in `Sounds.luau`. `Slash` and no `Look` play `Hit`, and `Bomb` plays `Blast`.
- A sound with a `Scene` loops as long as that scene lasts: `Sounds.scene("Home")`, `"Battle"`, or `nil` for silence. Only `SoundController` changes the scene. `Sounds.campfire(part)` is the only sound with a place in the world.
- `Effects.attack` (`ReplicatedStorage/Utils/Effects.luau`) draws every attack and plays its sound. The field `Look` in `BuildingConfig` and `UnitConfig` picks the picture: `Arrow`, `Cannon`, `Mortar`, `Magic`, `Zap`, `Beam`, `Slash`, `Bomb` or `Gust`. Without `Look` it is a punch.
- The pictures are in `ReplicatedStorage/Utils/CombatEffects.luau` (client only, two models in `Assets.VFX`), together with spells, flying loot, level up and fireworks. They are only for looking at and may never change a battle: the damage is already done when they start. `CombatEffects.clear()` removes all of them at once.
- `ReplicatedStorage/Utils/Motion.luau` moves the parts of a building. Every `Motor6D` in a building model moves by its own attributes: `Spin` (radians per second), and `Bob` (studs), `Turn`, `Sway` (radians) as a wave with `Speed` and `Phase`. A waving flag needs no code.
- In a tower, the joint `Aim` turns its -Z side to the target. `Kick` (studs) is the recoil, and `Muzzle` (Vector3, seen from the joint) is where the shot leaves. Only the parts that stand still are anchored; the rest hangs on them by joints and welds.
- A troop uses the first animation that exists for its state: the id in `AnimationId` in `UnitConfig.luau`, the clip in `Assets.UnitsAnimations.<troop>`, the clip in `Default`, and else it hops and lunges in code (`UnitController:Motion`). A unit model stands on its `HumanoidRootPart`, or on its `PrimaryPart` when it has none (the Golem).

- The light over the village is the `ColorCorrectionEffect` `Tone`, under `Lighting` in `default.project.json`. It changes the 3D world and not the screens.

### Grid & Building Systems

- Grid cell size = **4 studs**. All positions snap to grid with a 0.5 stud offset.
- `GridService` tracks valid/occupied cells per zone. Each player owns one zone (assigned on join). When all zones are taken, players wait in line for the next free one.
- `BuildingService` is the only writer of buildings: it checks a request, saves the record through `PlayerDataService`, and finishes constructions when their time is up.
- `BuildingController:Apply(id, record)` is the only way a building appears, moves, changes or disappears on screen. It runs when the save changes, so a refused move snaps back by itself.
- Building dimensions and stats live in `ReplicatedStorage/Shared/BuildingConfig.luau`. Building type IDs are in `GameEnum.luau`.
- Write only level 1 of a building or a troop: `LevelGrowth.luau` computes levels 2 to 5 from the level before (`GROWTH` in `BuildingConfig` and `UnitConfig`). To set a value yourself, add `[3] = { UpgradeCost = 4000 }`.
- `ProductionRate` is per hour. `Capacity / ProductionRate` is how many hours a mine keeps working while its owner is away.
- Timers are saved as the time they end, never counted down. `Army.LevelOf` and `Army.CountReady` compare that time with now, so things also finish while the owner is offline.
- `TownHallConfig.luau` says how many of each building, and up to which level, every Nexus level allows. A building that is not listed cannot be built.
- A new building needs three things: a number in `GameEnum`, an entry in `BuildingConfig` and a line in `TownHallConfig`. The shop, the panel and the computer's bases then have it by themselves.
- The category `Decoration` is for things that are only for looking at, and `Obstacle` for trees and stones that grow. Neither is part of a raid.
- Some buildings change a number that is written elsewhere: the Hero Camp and the Army Camps (space for troops), the Spell Forge (space for spells), the Rune Lab (level and time of a troop upgrade), the Skill Shrine (chance of a Rare skill) and the Alliance Hall (space for clan troops). So ask `Army.NoRoom`, `Army.LevelData` and `ClanConfig.GiftSpace`, on both sides.
- `Army.Lacks(buildings, unitEnum, level)` says which building is still missing: level 1 asks if a troop can be trained (Summon Altar), a higher level if it can be upgraded to that (Rune Lab; the Hero Camp for heroes).
- `CampTroopController` puts finished troops around the fire of every `ArmyCamp`. The models have 8 mats for them, 4.6 studs from the middle, so keep the ring from 2.6 to 6.6 studs free in a new model. The troops are not in the save and not part of a raid.
- A building with its own page (`UnitPage.LabRows`, `UnitPage.RollRows`) needs a window in `TroopTrainingVisualize`, a button in `ARMY_BUTTONS` in `BuildingPanelVisualize` and a sign in `SIGNS`. All three use the same name.
- The Reward Chest is a mine that makes Gems. Gems have no storage, and nobody can steal them.
- A building has five models in `Assets`, named after their level: 1 medieval, 2 stone age, 3 iron age, 4 lava, 5 gold and crystal. A troop has two: `1` and `4`. A level without its own model uses the one below it, slightly bigger. Without any model it becomes a box with its name on it (`Utils/Placeholder.luau`), so features can be played before the art exists.
- Models are in the place and not in git. When one is replaced, the old one is kept in `ServerStorage.OldModels`.
- Walls can go by the row in one request: `ToX` and `ToZ` place a new row, `Others` moves or upgrades more of them, and `IsTurned` turns them around the first one. A move is all or nothing. Placing and upgrading stop at the first wall that is refused, so the player reads the reason once.

### Battle Rules

- `ReplicatedStorage/Shared/Simulation.luau` holds every battle rule. The client draws it live, the server plays the same fight again to decide the result, and replays play it a third time. All three must agree, so nothing in it may use `math.random`, a clock, or the order of `pairs`.
- When you change a rule or a number of a troop or building, add one to `Simulation.VERSION` and copy the new value into `GOLDEN` in `tests/Simulation.test.luau`. Old replays then switch off instead of showing a wrong fight. For a new kind of building or troop only `GOLDEN` changes: old fights don't have it. Tests read all other numbers from the config (`World.UnitConfig`, `World.BuildingConfig`, `World.ROOM`), so never write a price or HP into a test.
- A saved army (`Armies` in the save) is only names and counts. `Army.Missing` says who has to be trained to complete it: the screen shows the price of that list, and `TroopService:Train` takes it.
- Never round a bonus in % on a small number: `CooldownLeft` counts in hundredths of a tick, so +6% attack speed is 6% for every troop. Rounded to whole ticks, +12% was really +25%.
- What a troop likes to attack, its splash damage and its army space are fields in `UnitConfig.luau`.
- `Summons` in `UnitConfig` makes a troop call others as long as it lives (the Witch and her Skeletons). `Max` counts only its own helpers that are alive. A troop that is only ever called has `UnlockLevel = math.huge`: it is not in `UnitConfig.ALL`, so no screen shows it and nobody can train it or give it an item. Many weak helpers win raids quickly, so measure before you raise a number.
- A spell is an entry in `UnitConfig` with a `Spell` field: trained, stored and deployed like a troop, but it can land anywhere and leaves no unit behind.
- A trap is a defence with the category `Trap`: attackers cannot see it, it fires once, and it is not part of the no-drop zone (that would give it away).
- `HeatUp` makes a tower stronger with every shot at the same target (`Simulation.MAX_HEAT` is the limit). `Push` throws a troop back, and is only for towers with `Targets = "Air"`: a troop on the ground could land inside a wall.
- Everything that stands in the way costs 12 extra steps. A troop walks around it, or breaks it when the way around is longer. Walls, traps and obstacles give no stars.
- Troops cannot be dropped right next to a building or wall (`DEPLOY_MARGIN` is 1 cell), so an empty spot of 3 x 3 inside a base is enough to drop in. This area (`State.NoDrop`, the red ground) is made once, when the raid starts, and stays the same when buildings fall. In a computer's base everything inside its walls is red as well (`Simulation.CloseInside`, called by the server and the screen), because nobody lives there to close the empty spots.
- A hero (`UnitConfig.IsHero`) is not trained and takes no army space. The star with its level is part of its model (`addNameplate` in `UnitController`). After a raid it rests for `RecoverTime` seconds, the same at every level (`HeroReadyAt` in the save). At home it guards the base, with its items but without skills.
- When there is nobody to raid, `ComputerBase.luau` makes a base as strong as the raider's Nexus allows (`Target.UserId` is `RaidConfig.COMPUTER`). It gives loot but no trophies, and the raider keeps their shield. The buildings come from `TownHallConfig`, so a new kind of building shows up in it by itself.
- A beginner (`RaidConfig.IsBeginner`: fewer than `BEGINNER_RAIDS` finished raids) only meets the computer, and nobody finds them. Clan wars ignore this. It counts raids and not hours, because raiding a player ends a shield.
- `RaidService` ignores raid requests until the player's screen answers `C2S_RAID_TARGET_ARRIVED`. Otherwise a second request on a slow connection could replace a fight that has already started.

### The Commander, items and skills

- The Commander (`IsPlayer` in `UnitConfig`) is a hero with the player's own avatar (`Utils/Avatar.luau`). The joints of an avatar are `AnimationConstraint`s and no `Motor6D`s, so only animations can move it.
- A new item is one entry in `ItemConfig.luau`, and a new skill one in `SkillConfig.luau`, both with an icon of the same name in `Icons.luau`. The bag, the odds, the rewards and the battle then have it by themselves.
- A skill is a spell that a hero casts where it stands, once per raid (`Simulation.UseSkill`). With `Hero` it belongs to that hero from the start; with `Rarity` the Commander has to roll it first, in the Skill Shrine. The screen and the server both ask `SkillConfig.Odds`, so the chances on the cards are always the real ones.
- `Kit.luau` says what a troop takes into a raid: the bonus of its items, and its skills. The server computes it once at the start and everybody uses that copy, so a change during a fight does nothing.
- `KitService` is the only writer of `Items` and `Skills`.
- Moonstones pay for the rolls. They come from raids and from the `MoonRock`, an obstacle that is free to dig up. Never sell them, or anything that gives them: Roblox has extra rules for random things that people pay for.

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
