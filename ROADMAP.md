# ClashOfBlox: what's done and what's next

Written 2026-12-23, checked against the code on `feat-troopTraining`.

## Short version

- **The main loop exists:** build, collect, train, raid another player, get loot, build more.
- **None of it has been played in Studio since PR #25.** Do that before anything else.
- **The biggest missing piece is upgrades.** Every building and troop has only level 1, so players run out of things to do quickly.
- **Phases 1 to 3 below give you a game that plays like Clash of Clans.** Phases 4 to 6 add depth, clans and release work. The real game has had a full studio adding to it since 2012, so aim for the end of phase 3 first.

## What I built

| PR | What it added |
|---|---|
| #25 | Raids can be won, lost, timed out or given up. Turrets shoot. Result screen with stars. |
| #26 | Buildings cost Crystals or Aethers. The server checks money, space and builders. |
| #27 | The battle is repeatable: the same base and the same troop drops always give the same result. |
| #28 | The server records every troop you drop and refuses impossible ones. |
| #29 | The server replays the battle and works out the stars itself. |
| #30 | Loot: 100 Crystals and 100 Aethers per star. |
| #31 | Raids target other players' bases, even when they're offline. |
| #32 | Fixed buildings sinking underground after a raid. |
| not submitted yet | Troop training: troops cost Aethers, take time, and are used up when dropped. |

### How a raid works now

1. You press the raid button. With no troops ready, the training window opens instead.
2. `RaidService` picks a random opponent and sends you a frozen copy of their base, plus your ready troops. If it finds nobody, you get a practice raid on your own base.
3. You drop troops. Your screen plays the battle straight away and tells the server only **which troop, which cell and when**.
4. `BattleService` refuses impossible drops, and `TroopService` uses up the real ones.
5. When the raid ends, the server replays the whole battle, counts the stars and pays the loot.

The client never says "I won". That is why cheating is hard, and why the battle has to be repeatable.

## Compared with Clash of Clans

| Feature | Status | Notes |
|---|---|---|
| Place and move buildings | Works | |
| Collect resources, storage limits | Partly | Raid loot ignores the storage limit |
| Build timers and builders | Partly | Always 2 builders; `ArtificerHut` doesn't add one |
| Train troops | Works | No barracks needed yet |
| Raids, stars, loot, result screen | Works | 3 troop types, 1 defence |
| Real opponents | Partly | Random, not matched by strength |
| **Upgrade buildings and troops** | **Missing** | Only level 1 exists; `BuildingService:_UpdateBuilding` is empty |
| **Town Hall limits** | **Missing** | `TownHallConfig.luau` exists, but nothing uses it |
| Trophies and leagues | Missing | |
| Losing loot, shields, attack log, revenge | Missing | Being raided costs you nothing |
| Walls, traps, spells, heroes | Missing | `HeroCamp` is only a building |
| Clearing trees and rocks | Missing | They're in the config, with no way to remove them |
| Level, XP and Gems | Missing | Shown on screen, but nothing in the game awards them |
| Clans | Missing | |
| Phone controls | Partly | Dropping troops accepts touch; moving buildings and the camera only use the mouse |
| Animation and sound | Partly | Only the Zombie has a walk animation; the code plays no sounds |

## Roadmap

Sizes compare steps with each other. Troop training was a **Medium**.

### Phase 1: Prove what you have

| Step | Size |
|---|---|
| Submit `feat-troopTraining`, then playtest with a 2-player local server in Studio | Small |
| Fix what you find | ? |
| **Decide how fast troops should hit** (see below) | Small |
| Tell the player when the server refuses a building (today they only find out when they rejoin) | Small |
| Copy the raid scenarios into the repo (see "Testing" at the end) | Small |

**Troop speed:** `AttackCooldown` is counted in ticks, and 10 ticks are 1 second. Turrets use `10`, but troops use `1`, `1.5` and `2`, which look like seconds. So one Goblin deals about 100 damage per second and destroys a 400 HP building in 4 seconds. If you meant seconds, multiply the troop values by 10. Raids will then need longer than today's 20 seconds.

**Done when:** two players can raid each other and nothing looks wrong.

### Phase 2: Progression (a reason to come back)

| Step | Size |
|---|---|
| **1. Building upgrades** to levels 2 and 3 | Large |
| 2. Town Hall limits: the `Nexus` level decides how many of each building you can have | Medium |
| 3. Each `ArtificerHut` adds a builder | Small |
| 4. Raid loot respects the storage limit | Small |
| 5. Troop upgrades | Medium |
| 6. XP and player level | Small |
| 7. Clear trees and rocks for a small reward | Small |

**Watch out for:**
- **Storage counted twice.** `ResourceService:ReGisterColector` *adds* a building's capacity. If an upgraded vault registers again, its old capacity stays too.
- **Names that don't match.** `TownHallConfig` says `Cannon`, `Barrack` and `Campfire`, but the game says `ArcaneTurret`, `SummonAltar` and `HeroCamp`.
- **No limits on the server today.** Players can place as many turrets as they can pay for. A cheater could even place a second Nexus.

**Done when:** a player always has something to save up for.

### Phase 3: Raids that matter

| Step | Size |
|---|---|
| 1. Trophies: win some for a good raid, lose some for a bad one | Medium |
| 2. Match opponents by trophies | Small |
| 3. The defender loses part of their loot | Large |
| 4. Shield after being raided | Small |
| 5. Attack log: "you were raided while away" | Medium |
| 6. Watch the replay, and take revenge | Medium |

**Watch out for:**
- **Never write to another player's save directly.** They may be playing on another server, and one save would overwrite the other. ProfileService, which you already have, includes `GlobalUpdateProfileAsync` for this.
- **Add shields together with stolen loot.** Without them, one player can be raided again and again until they quit.
- **Replays are nearly free.** Save the base, the drops and the end time, and `Simulation.runMathc` does the rest. But changing any troop or building numbers changes old replays, so save a version number with each one.

**Done when:** you open the game to see who raided you. This is your first real release candidate.

### Phase 4: Deeper battles

| Step | Size |
|---|---|
| 1. Walls, and troops that break through them | Large |
| 2. Troops with favourite targets (defences first, loot first) | Small |
| 3. Ranged troops and `ArcherTower` | Medium |
| 4. Splash damage: a mortar and a wizard | Medium |
| 5. Flying troops and air defence | Medium |
| 6. Spells and traps | Large |
| 7. Heroes that recover instead of dying | Large |

**Watch out for:** all of this goes in `Simulation.luau`, which must stay repeatable. Never use `math.random`, `os.clock` or unsorted `pairs` in it. If the client and server disagree, players see 3 stars and get paid for 1.

### Phase 5: Clans

| Step | Size |
|---|---|
| 1. Create, join and leave a clan | Large |
| 2. Clan chat (Roblox requires text filtering) | Medium |
| 3. Donate troops | Medium |
| 4. Clan wars | Large |

Clans are shared by many servers at once, which nothing in the project does yet. Leave them until you have regular players.

### Phase 6: Release

| Step | Size |
|---|---|
| **Phone controls:** drag buildings, move and zoom the camera by touch | Medium |
| Proper Studio UI for training and results (both are built in code today) | Medium |
| Animations and sounds | Large |
| Tutorial for the first few minutes | Medium |
| Gems and Robux purchases | Medium |
| Save migrations (`_migrateData` does nothing yet) | Small |
| Set the server's max players to the number of base zones; extra players get no base | Small |
| Delete a player's data on request, including their entry in `COB_RaidTargets_v1` | Small |

You can do phone controls much earlier. Many Roblox players are on phones.

**Use your own names, art and sounds.** You already do this well with Nexus, Aethers and Crystals. Copying Clash of Clans art, or a name too close to it, can get a game taken down, so think about the name "ClashOfBlox" before you publish.

## How to do each step

1. Make a new branch from `main`.
2. Put the rule on the **server** first, and let the client only show it.
3. If it needs a new message, add it to `network.zap` and run `zap network.zap`.
4. Write one small test that fails if the rule breaks.
5. Run the checks:
   ```bash
   for f in tests/*.test.luau; do lune run "$f"; done   # in Git Bash
   lune run scripts/analyze   # about 97 old errors; make sure there are no new ones
   ```
6. **Play it in Studio**, then open a PR.

### Testing

- 46 tests in `tests/` cover the rules, and all pass.
- `CLAUDE.md` says to use `lune run tests/run`, but that file doesn't exist. Use the loop above, or add the file.
- 63 larger scenarios, which run the real server and client code together, also pass. They're only in a temporary folder on this computer, **not in the repo**, so they can disappear.

## Do this next

1. Submit `feat-troopTraining`.
2. Playtest with two players.
3. Decide the troop speed.
4. Start **building upgrades**.
