# ClashOfBlox: what's done and what's next

Updated 2026-12-27, checked against the code.

## Short version

- **All six phases are built and merged** (PR #33 to #59). Players can build, upgrade, train, raid, take revenge, join clans and fight clan wars.
- **The first playtest is done.** Combat was fine, the interface wasn't, so every screen was drawn again, in the colours of Clash of Clans.
- **You fight in your own raids:** the Commander is your own avatar, with skills that you roll and items that you find.
- **A lonely player now has someone to raid:** the computer makes a new base every time (PR #63).
- **New players are safe at first.** Until they've finished 3 raids, nobody can raid them, and they raid bases made by the computer.
- **Playing the full checklist is the next step.** 356 tests play the game without Studio and all pass, but a test can't see, hear or feel anything.
- **What's left needs you:** playing it, art, sounds, and a few settings on the Roblox website.

## Do this next: play it

1. `git switch main`, `git pull`, `rojo serve`, then connect from Studio.
2. In Studio, turn on **File > Experience Settings > Security > Enable Studio Access to API Services**. Without it you can still play, but nothing is saved, and clans and rankings don't work.
3. In the dropdown at the top left, choose **Server & Clients** with 2 clients, then press Play.
4. Go through this table and write down everything that looks wrong. [TESTING.md](TESTING.md) has the full checklist and the other ways to test. `tests/Studio.test.luau` plays the same list (all but the phone) and it works there, so look for what a test can't notice: how it looks, sounds and feels.

| Try this | You should see |
|---|---|
| Join with both players | Your base and a "Getting started" bar |
| Follow the bar: tap the full Crystal Mine, build an Aether Siphon, train Goblins, press the raid button | A base made by the computer. New players get those until they've finished 3 raids |
| Drop troops outside the base | They walk, hit and die. The result window shows stars and loot |
| Press F2 and type `setdata me Raids 3`, with both players. Train Goblins and raid again with the first | The other player's base, and now there are trophies to win |
| Look at the player you raided | The raid log opens, with **Replay** and **Revenge** |
| Press **Replay**, then **Revenge** | The same battle again, then a raid on the first player |
| Tap a building and upgrade it | A timer, then the same building in its next age. A level 2 Nexus unlocks more in the shop |
| Buy a wall and tap the grass to make a whole row with the second player, raid them again with the first | Troops walk around it, or break through if the way around is long |
| Make a clan with one player, join it with the other | Chat, members, **Ask for troops** and **Give** |
| Make one clan each, start a war from both | Within half a minute, each clan can attack the other one |
| Turn on the Device Simulator (phone) | Everything fits. One finger moves the camera or a building, two fingers zoom |

**Tips**
- A player who was raided has a shield, so nobody finds them for a while. Their own next raid on a player ends it.
- If you're alone, or everyone else is new or has a shield, you raid a base made by the computer.
- F2 opens the command bar. `setdata me Crystals 100000` gives you Crystals, so you don't have to wait. If it refuses you, add yourself to your admin list in `ServerStorage/Secrets`.
- When something breaks, open the Output window first. Warnings start with the file they come from, like `[RaidService]`.
- `Core/Preload.luau` is an empty file on your computer that isn't in git. It causes one red "Failed to load Preload" line. Fill it in or delete it.

## What only you can do

| Job | Where |
|---|---|
| Nicer models, if you like. Every building has five now, one age per level, and every troop has two. A level without its own model uses the one below it, slightly bigger | `Assets.Structure` and `Assets.Units`: a folder with the building's or troop's name, and models inside named `1`, `2`, ... for each level |
| Your own animations. Until then troops use the clips in `Assets.UnitsAnimations` | `AnimationId` in `UnitConfig.luau`, or a clip with the name `Idle`, `Moving`, `Attacking` or `Dead` in a folder with the troop's name |
| Other sounds or music, or another volume | One line per sound in `Utils/Sounds.luau` |
| Other colours or another font, for every screen at once | `COLORS` and `FONT` at the top of `Utils/Ui.luau`. The light over the village is `Tone`, under `Lighting` in `default.project.json` |
| Your own icons. Until then many of them are emoji | One line per icon in `Utils/Icons.luau` |
| **Sell Gems:** create 4 Developer Products on the Roblox website | Copy their ids into `GemShop.luau`. `Id = 0` means the button stays hidden |
| **Maximum players = number of bases in your map** | The place's settings on the Roblox website. The server prints the right number when it runs out of bases |
| **Pick the game's name before you publish** | "ClashOfBlox" is close to Clash of Clans. A name or art too close to another game can get yours taken down |
| When Roblox asks you to delete a player's data | `erasedata <user id>` in the F2 command bar, while they aren't playing |

## What was built

| Phase | PR | What it added |
|---|---|---|
| Before | #25–#32 | Raids with an end and a result, building costs, a battle that can be repeated, loot, real opponents |
| **1. Prove it** | #33 | Troop training |
| | #34 | Tests that run the real server and real screens together |
| | #35 | Troops hit once every 1 to 2 seconds, raids last 2 minutes |
| | #36, #37 | Messages are found by name. The server answers every request, and the screen only draws saved data |
| **2. Progression** | #38 | 5 levels per building, Nexus limits, more builders from Artificer Huts, a panel for each building |
| | #39 | Troop levels, unlocked by the Summon Altar |
| | #40 | Player level, XP, and trees and rocks you can clear for Gems |
| **3. Raids that matter** | #41 | Trophies, leagues, opponents of the same strength, rankings |
| | #42 | Raiders take part of your loot. Shield and raid log |
| | #43 | Replays and revenge |
| **4. Deeper battles** | #44 | Walls, favourite targets, a wall breaker |
| | #45 | Archer, Wizard, flying Gargoyle, Archer Tower, Mortar, Sky Ballista |
| | #46 | Lightning, Healing and Rage spells, and a hidden Bomb Trap |
| | #47 | A Knight hero who rests after a raid instead of being used up |
| **5. Clans** | #48 | Clans with ranks and chat |
| | #49 | Giving troops to clan members |
| | #50 | Clan wars |
| **6. Release** | #51 | Touch controls |
| | #52 | Battle effects and sounds |
| | #53 | Tutorial |
| | #54 | Gem shop and Robux purchases |
| | #55 | Players wait in line when every base is taken |
| | #56 | Old saves are updated step by step |
| | #57 | Erase a player's data |
| | #58, #59 | Players who play at random to find bugs, a test of the first playtest, and fixes for what they found |
| **After the plan** | #61 | A guide for testing by hand: [TESTING.md](TESTING.md) |
| | #62 | A new look for the interface, and a shop that works |
| | #63 | Bases made by the computer |
| | | Nobody can raid new players until they've finished 3 raids |
| | | A red area where you can't drop troops, circles for the range of towers, one army window, heroes who guard the base, animation clips, Ogre, Airship, Wyvern and Storm Spire |
| | | Moving parts on buildings, and towers that turn to their target |
| | | Mage Tower, Eagle Artillery, Ember Spire, Wind Horn, Sky Mine and Spring Trap. Golem and Crystal Warden. Spell Forge, Rune Lab, Alliance Hall and Reward Chest. Six decorations. A picture for every attack |
| | | Every screen drawn in code: one look, cards with pictures in the shop and the army, icons instead of words, sized for phones |
| | | The Commander, 11 skills, 12 items and a bag. A tutorial with 9 steps. Rows of walls with one tap. Every building in five ages. The colours of Clash of Clans |
| | | Saved armies: keep a mix of troops and train it again with one tap |
| | | Army Camps with room for more troops, who stand around the fire. A Skill Shrine to roll skills in, and a Rune Lab to upgrade troops in. Moonstones, a new ore that pays for the rolls. Signs above buildings that have something to do, and above heroes |
| | | The Witch: a troop who stays behind the others and calls Skeletons again and again |
| | | Daily rewards: Gems or Moonstones every day, in a week of seven |
| | | Balance, measured with thousands of raids. Before, a cheap army won every raid with 3 stars and some defences did almost nothing. Now you can lose, every defence helps, and mines keep working while you sleep |
| | | Your own sounds: 45 of them, with music for the village and the battle, a campfire, and a different sound for every kind of attack |

One step of the old plan isn't done, because only you can do it: playing the whole checklist.

### How a raid works now

1. You press the raid button. Your army page opens, with everything you take along, and **Attack!** starts the search.
2. `RaidService` looks for a player with about as many trophies as you, who has no shield and isn't new. It sends you a frozen copy of their base and your ready troops. If it finds nobody, or you are new yourself, `ComputerBase.luau` makes a base as strong as your Nexus.
3. You drop troops. The first one ends your own shield, unless you raid the computer. Your screen plays the battle straight away and tells the server only **which troop, which cell and when**.
4. `BattleService` refuses impossible drops, and `TroopService` uses up the real ones.
5. When the raid ends, the server replays the whole battle, counts the stars, and pays the loot and trophies.
6. The owner gets a **letter** in their save. It takes the loot, gives them a shield, and adds the raid with its replay to their log. It works when they are offline or on another server.

The client never says "I won". That is why cheating is hard, and why the battle has to be repeatable.

## Decisions I made for you

You were asleep, so I picked these. They are first guesses: change them after you've played.

| What | I chose | Change it in |
|---|---|---|
| Building levels | 5. Each one costs 2.5 times more and takes 4 times longer | `GROWTH` in `BuildingConfig.luau` |
| Troop levels | 5. Each one costs 3 times more and takes 5 times longer | `GROWTH` in `UnitConfig.luau` |
| New player | 500 Crystals, 500 Aethers, 50 Gems | `_DEFAULT_DATA` in `PlayerDataService.luau` |
| Builders | 1, plus 1 for each Artificer Hut (up to 4 huts) | `TownHallConfig.luau` |
| Loot | 20% of what's stored and 50% of what's still in the mines, plus 100 to 3,000 per star depending on your league | `RaidConfig.luau` |
| Shield | 4, 8 or 12 hours after losing 1, 2 or 3 stars. Raiding ends it | `RaidConfig.luau` |
| Trophies | Against an equal: +30 for 3 stars, −15 for none | `RaidConfig.NewTarget` |
| Bases made by the computer | Loot but no trophies, so the rankings only count raids on real players. As strong as your Nexus, storages and mines a quarter full | `ComputerBase.luau` |
| New players | Safe until they've finished 3 raids, and until then they raid the computer. It counts raids and not hours, because a shield for one day would end with their first raid on a player. Clan wars ignore it | `BEGINNER_RAIDS` in `RaidConfig.luau` |
| How hard raids are | With a full army of your own level, heroes and spells, but no items or skills: 3 stars at Nexus 1, about 2.5 at Nexus 2 and about 2 after that. The best items and skills add about half a star | `UnitConfig.luau` and `BuildingConfig.luau`. `tests/Balance.test.luau` measures it |
| Mines | A level 1 mine makes 600 an hour and is full after half an hour. A level 5 mine makes 3,200 and is full after 7 and a half hours, so a night away pays. While you play, raids bring more | `BuildingConfig.luau` |
| First raid | The tutorial asks for 15 Goblins. With 10, one in 50 first raids got no stars at all | `ARMY_SIZE` in `TutorialVisualize.luau` |
| Gems | Finish now: 1 per minute left. Fill a storage: 1 per 100. Shield: 100 for 24 hours. You earn 10 per player level | `BaseStats.luau`, `GemShop.luau`, `PlayerLevel.luau` |
| Clans | 500 Crystals to start one, 30 members, 10 spaces of gift troops (up to 25 with an Alliance Hall) | `ClanConfig.luau` |
| Stronger troops | Only the Rune Lab upgrades troops and spells, one at a time and up to one level above its own. It comes with a level 2 Nexus. What was upgraded before stays, and can still be trained. Heroes are upgraded on their own page and don't use the lab's place | `Army.Lacks`, `RuneLab` in `BuildingConfig.luau` and `TownHallConfig.luau` |
| Spells and troops never share room | Spells live in the Spell Forge, troops in the camp. Without a Spell Forge you can't train spells; spells that an old save has too many of stay until they are used | `Army.NoRoom` |
| Army Camps | The Hero Camp has room for 20, 25, 30, 45 and 70. Every Army Camp adds 5 to 10 more: 1 camp at first, 3 with a level 5 Nexus. More room makes raids easier faster than anything else, so measure first | `ArmyCamp` in `BuildingConfig.luau` and `TownHallConfig.luau` |
| Troops at the campfire | Finished troops stand around the fires of the Army Camps, 8 places per camp and one of every kind first. Big and flying troops need 2 or 3 places. It's only a picture: a bigger army doesn't draw more than 24, so phones stay fast | `CampTroopController.luau` |
| Reward Chest | 10 Gems a day, it holds 20 | `BuildingConfig.luau` |
| Daily rewards | 80 Gems and 18 Moonstones (6 rolls) in 7 rewards, the biggest at the end. A missed day costs nothing, the next reward waits. A new day begins at midnight UTC, 7 in the morning in Thailand | `DailyConfig.luau` |
| Clan chat | 8 ready-made phrases, because Roblox's own chat doesn't reach other servers | `PHRASES` in `ClanConfig.luau` |
| Wars | 24 hours, 2 attacks each. The losing side gets 40% of the prize | `WarConfig.luau` |
| Heroes | After a raid the Knight rests 3 minutes, the Crystal Warden 4 and the Commander 5, at every level | `RecoverTime` in `UnitConfig.luau` |
| The Commander | Comes at Hero Camp level 3. Room for 1 skill, 2 from level 3 and 3 at level 5 | `Commander` in `UnitConfig.luau`, `Slots` in `SkillConfig.luau` |
| Rolling skills | Only at the Skill Shrine, which comes with a level 3 Nexus. 3 Moonstones, and every star in a raid gives 1. Moonstones are never for sale, because Roblox has extra rules for random things that people pay for | `ROLL_PRICE` in `SkillConfig.luau` |
| The Moon Rock | An ore that grows in the village every 4 hours, but only when the last one is dug up. Digging is free and gives 3 Moonstones: one roll. So nothing you can buy leads to a roll | `ROCK_SECONDS` in `BuildingService.luau`, `MoonRock` in `BuildingConfig.luau` |
| Better skills | Half of the rolls give a Rare skill or better. Every level of the Skill Shrine adds 5%, up to 70%. The page shows the chance of every skill | `RareChance` in `BuildingConfig.luau`, `SHARE` in `SkillConfig.luau` |
| Saved armies | 3 places. "Train army" adds only what is missing, and stops when the money or the space runs out | `SLOTS` in `Army.luau` |
| Items | One for every raid with at least 1 star, but not in clan wars. Finding one again makes it stronger | `ItemConfig.luau` |

If you change a number of a troop or a defence, also add one to `Simulation.VERSION`. Then old replays switch off instead of showing a wrong battle. A test reminds you.

To see what a new number does, make this table before and after you change it. It shows the stars, the loot and the price of nine armies:

```bash
lune run tests/Balance.test.luau 20      # every Nexus level, 20 raids each, about 2 minutes
lune run tests/Balance.test.luau 20 3    # only Nexus 3
```

## Compared with Clash of Clans

| Feature | Status | Notes |
|---|---|---|
| Building, upgrading, Town Hall limits, builders | Works | 27 kinds of buildings with up to 5 levels, and 6 decorations |
| Resources, storage, finishing with Gems | Works | |
| Troops, spells, heroes | Works | 11 troops, 3 spells, 2 heroes and you, the Commander |
| Hero equipment | Works | 11 skills and 12 items. Troops can use an item too |
| Saved armies | Works | Three places. One tap trains what is missing |
| Raids, loot, trophies, leagues, shields, replays, revenge | Works | |
| Clans, donations, clan wars | Works | War attacks hit the enemy's normal base. There is no separate war base |
| Clan chat | Partly | Ready-made phrases only |
| Phone controls, tutorial, gem shop | Works | Not tried on a real phone or with a real purchase yet |
| Art and animation | Works | Simple models from parts. Nobody has looked at all of them in a real battle yet |
| Music and own sounds | Works | 45 of your own sounds. The volumes are calculated and not yet judged by ear. Players can't turn off only the music |
| Single-player levels | Partly | The computer makes a new base every time. There is no list of levels to beat one by one |

"Works" means it works in the tests. You decide after playing.

## Known gaps

**Battle**
- With only spells left, a raid runs until the time is up or you give up.
- The hero rests the full time even when nobody hurt them.
- An attacker's computer knows where the traps are. The game doesn't show them, but a cheat program could.

**Clans**
- On another server, chat can arrive up to 20 seconds late and gifts up to about half a minute late.
- A war prize you didn't collect is lost when your clan's next war starts.
- One shared list pairs all clans. It has room for about 20,000 clans.
- If a server crashes in the first 30 seconds after someone joins a clan, their save may forget it. Joining again gives them their old rank back.

**Data**
- After `erasedata`, the name can stay in other players' raid logs (last 10 raids) and in the chat of their old clan (last 30 lines).

## Learn by changing it yourself

From easy to hard. Make a branch for each one, and run the tests before you merge.

1. **A new sound or phrase.** Change one line in `Sounds.luau` or in `PHRASES` in `ClanConfig.luau`.
2. **A new item.** Add one line to `Items` in `ItemConfig.luau`, for example `MagicHat = { Kind = "Armor", Bonus = { Damage = 12 } }`, and an icon with the same name in `Icons.luau`. I tried it: it is in the bag, raids can give it, and it works in battle.
3. **A new tutorial step.** Add an entry to `STEPS` in `TutorialVisualize.luau`, for example "Join a clan". `IsDone` gets the player's save and returns `true` or `false`.
4. **A wind trap.** Give it a number in `GameEnum.luau`. Copy `SkyMine` in `BuildingConfig.luau`, take out `Damage`, and add `Push = 5` and `Look = "Gust"`. Then copy its line in `TownHallConfig.luau`. I tried these three edits: it shows up in the shop, and it throws flying troops back once.
5. **A new troop.** Compare `Archer` and `Bomber` in `UnitConfig.luau`, then invent one of your own. Add a test to `tests/Simulation.test.luau` for what makes it special.
6. **End a raid when only spells are left.** Look at `GetEndReason` in `Simulation.luau`. This changes a rule, so `VERSION` goes up by one. What should happen while a Healing spell is still working?

## Ideas for later

Not in the old plan, and not built:

- **Things to buy that don't make you stronger**, like base skins, so players who pay don't simply win.
- Seasons and events.

## How to add something

1. Make a new branch from `main`.
2. Put the rule on the **server** first, and let the client only show it.
3. If the client has to send a new message, add it to `network.zap` and `Events.luau`, then run `zap network.zap`.
4. Write one small test that fails if the rule breaks.
5. Run the checks:
   ```bash
   lune run tests/run         # every test, about half a minute
   lune run scripts/analyze   # 33 old type errors; make sure there are no new ones
   ```
6. Play it in Studio, then open a PR.

After a bigger change, let the random players try it too. Each number is a different game, and the same number always plays the same game:

```bash
lune run tests/Monkey.test.luau 100 119
```

`CLAUDE.md` explains how the code fits together, and `tests/README.md` how to write a test.
