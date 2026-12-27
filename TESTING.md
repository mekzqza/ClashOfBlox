# How to test ClashOfBlox

A **use case** is one thing a player wants to do, like "build a turret" or "take revenge". You test it by doing it, and comparing what happens with what should happen.

## Four ways to test

| | Way | What it finds | Time |
|---|---|---|---|
| 1 | **Play it yourself** in Studio | Things that look, sound or feel wrong | A few minutes per part |
| 2 | **Automatic tests** | Broken rules: money, limits, saves, cheating | Half a minute for all of them |
| 3 | **Random players** | Bugs nobody thought of | 45 seconds for 20 games |
| 4 | **Friends** in a private test game | Real phones, real internet, and whether it's fun | An evening |

Use way 2 after every change, and way 1 for everything a player can see. Use way 3 after a big change, and way 4 before you release.

## Way 1: play it yourself

### Set up Studio

1. Run `rojo serve` and connect from Studio.
2. **Saves, clans and rankings** need a published game with **File > Experience Settings > Security > Enable Studio Access to API Services** turned on. Studio then uses the same saves as the real game, so when you have real players, test in a separate copy of the game.
3. **One player:** choose **Test** in the dropdown at the top left (F5).
4. **Two players:** choose **Server & Clients** in the same dropdown, set 2 clients, and press Play (F7). **End Session** stops it.
5. **Phone and slow internet:** turn on **File > Beta Features > New Device Simulator** and restart Studio. The new toolbar above the 3D view lets you pick a phone, and a connection under **Network**. To pinch with a mouse, hold Alt and drag.

### Jump to the situation you need

Press F2 and type a command. Only admins can do this, and the list is in `src/ServerStorage/Secrets/Hooks/Admins.luau`. Add your two test players with `[-1] = true, [-2] = true`. No real player has a negative id.

| You want | Type |
|---|---|
| Money | `setdata me Crystals 50000` (also `Aethers` or `Gems`) |
| Moonstones, to roll skills | `setdata me Moonstones 30` |
| A higher league | `setdata me Trophies 500` |
| The next daily reward, without waiting for tomorrow | `setdata me Daily.Day -1` |
| No shield, so others can raid you | `setdata me ShieldUntil -100000` |
| To raid real players at once, and be raided | `setdata me Raids 3` |
| To see your whole save | `getdata me all` |
| To be a new player again, also without a clan and trophies | `restart me` |
| To watch two troops walk, during a raid | `path` |

`setdata` adds to what you have, and a minus takes away.

Some things take hours. Make the number smaller while you test, and change it back before you commit:

| To test | Change |
|---|---|
| The end of a clan war | `SECONDS` to 300 and `GRACE_SECONDS` to 10 in `WarConfig.luau`. The war then takes 5 minutes |
| The end of a shield | `SHIELD_SECONDS` in `RaidConfig.luau` |
| New trees and rocks | `OBSTACLE_SECONDS` in `BuildingService.luau` (`ROCK_SECONDS` for the Moon Rock) |
| Gems in the Reward Chest | `ProductionRate` of `RewardChest` to 3600 in `BuildingConfig.luau`. The chest then makes 1 Gem a second |

### The checklist

Put an `x` in the box when it works: `[x]`. 💾 means it needs saves (step 2 above). Short messages appear at the top of the screen, or at the bottom while a window is open, and disappear after 3 seconds.

#### 1. Starting (1 player)

- [ ] **1.1 New player.** Become a new player (table above). → You have a Nexus, a Hero Camp, an Artificer Hut, a Crystal Mine, some trees and rocks, 500 Crystals, 500 Aethers and 50 Gems. The bar says "Getting started 1/10", and a hand points at the Crystal Mine. Tap the mine: you get 300 Crystals.
- [ ] **1.2 Tutorial.** Do what the bar says until it is gone. For the Nexus and the Hero Camp the hand appears when you have enough to pay. → "Well done, you know the basics now!" The bar doesn't come back next time. The last two steps come later, when your Hero Camp is level 3: the bar asks for a Skill Shrine, and shows you how to roll a skill when you have 3 Moonstones.
- [x] **1.3 Come back.** 💾 Build something, stop, play again. → Everything is where you left it.
- [ ] **1.4 Game full.** Start more players than your map has bases. → The last one reads "Every base here is taken. You get the next free one". When someone leaves, they get that base.

#### 2. Building (1 player)

- [x] **2.1 Buy.** Open Shop > Defence, tap the Arcane Turret, choose a free spot, press the green button. → You pay 150 Crystals, one builder is busy, and after 10 seconds the turret is ready.
- [x] **2.2 Too expensive.** Spend your Crystals, then try to buy. → The price is red, and a click says "Not enough Crystals". You pay nothing.
- [x] **2.3 No room.** Confirm on top of another building. → "You can't build there". You pay nothing.
- [x] **2.4 Builders busy.** Start two jobs, then a third. → "All builders are busy".
- [ ] **2.5 Limit.** Look at the Arcane Turret again with a level 1 Nexus. → The card is grey and says "Nexus 2". A tap says "You need a level 2 Nexus first".
- [x] **2.6 Upgrade.** Click the Nexus and upgrade it for 1,000 Crystals. → After 2 minutes its label says "Level 2", and the shop sells more.
- [x] **2.7 Finish now.** Click a building that is being upgraded, and press the "Finish now" button. → It's done at once, for 1 Gem per minute that was left.
- [x] **2.8 Move.** Hold a building, drag it, let go. → It stays there. On top of another building, it jumps back.
- [x] **2.9 Walls.** Buy a wall and confirm. → The next wall waits beside it in the same direction. Walls don't need a builder.
- [x] **2.10 Clear a tree.** Click a tree or rock and press "Clear". → It's gone, and you get XP and sometimes Gems.
- [x] **2.11 The bar.** Tap a building, then press "Info". → Its name and big buttons at the bottom, and green arrows around it on the ground. "Info" shows what it does and what the next level adds, also for the next building that you tap.
- [x] **2.12 A new row of walls.** Buy a wall, then tap the grass a few cells away. → A whole row waits there. The bar says how many walls and what they cost together, and the green button builds them all.
- [x] **2.13 Move a row.** Tap a wall that stands in a row and press "Select row". → "Row of 5 walls". Hold the row and drag it, or press "Turn". When there is no space: "There is no room to turn it here".
- [x] **2.14 Upgrade many walls.** With a level 2 Nexus and enough Crystals, tap a wall. → A button like "Upgrade 5" with one price upgrades as many walls as you can pay for. In a selected row it only takes that row.
- [x] **2.15 A new age.** Upgrade a building step by step. → Every level looks different: medieval, stone age, iron age, lava, and at level 5 the gold and crystal model.
- [ ] **2.16 The Moon Rock.** Look for a dark rock with white glowing stones in your village. Tap it and press "Dig". → It costs nothing, white stones jump out, and "You found 3 Moonstones!". The next one grows after at most 4 hours (and at least 30 minutes).

#### 3. Resources (1 player)

- [ ] **3.1 Collect.** Wait 2 minutes, then click the Crystal Mine. → You get about 20 Crystals: 10 every minute.
- [x] **3.2 Storage full.** Fill your Crystals to the maximum, then click the mine. → "Your Crystals storage is full". The rest stays in the mine.
- [ ] **3.3 While you're away.** 💾 Stop, wait half an hour, play again, click the mine. → 300 Crystals, which is all a level 1 mine can hold. Higher levels hold more: at level 5 a mine works all night.

#### 4. Army (1 player)

- [ ] **4.1 Train.** Open Army > Train and tap the Goblin. → A bar on the card says "+1" and how long it takes. After 2 seconds the card says "x1" and the menu button "Army 1/20". Next to the price you see how much space one Goblin takes. Hold the card. → One Goblin after another, until you let go.
- [x] **4.2 Army full.** Train 20 Goblins. → The cards turn grey, and a tap says "Your army is full".
- [ ] **4.3 Locked.** Look at the Bomber. → The card is grey and says "Altar 2". A tap says "You need a level 2 Summon Altar first".
- [ ] **4.4 Troop levels.** Tap the Goblin in Army > My army, then "Rune Lab". → "Build a Rune Lab first". Build one (level 2 Nexus, shop, Army). → An open book is above it when you can pay for an upgrade. Tap it, pick the Goblin and press "Upgrade". → The sign shows the Goblin and the time left. Pick the Barbarian: its button says "Your Rune Lab is busy". When the Goblin is level 2, its next upgrade needs a level 2 Rune Lab.
- [ ] **4.5 Hero.** With a level 2 Nexus, upgrade the Hero Camp to level 2, and use the Knight in a raid. → His name and a star with his level are above his head, at home and in the raid. In Army > My army his card says "Ready" first, and counts down about 3 minutes afterwards. Tap the card then: "Ready now" ends the rest for Gems.
- [ ] **4.6 Saved armies.** Train 5 Goblins, open Army > Saved and press "Save my army" next to Army 1. Use some Goblins in a raid, then press "Train army". → Only the missing Goblins are trained, and the price on the button is for those. "Save my army" asks before it replaces an army.
- [ ] **4.7 Take back.** Tap the red "–" on a card with troops that are still being trained. → One less, and you get its price back. Hold it. → They all go, but the finished ones stay: those need a tap each, and give nothing back.
- [ ] **4.8 Signs on the buildings.** Build a Summon Altar. → A small bow is above it as long as your army has room. Tap it. → The Train page opens. Train 3 Goblins and close the window. → The sign shows a Goblin, "x3" and the time left. It is gone when the army is full. The Spell Forge has the same sign for spells.
- [ ] **4.9 Army Camp.** Buy one in the shop under Army and wait until it is built. → The menu button "Army" counts 5 more places. Tap the camp, then "Troops". → Your army page opens. A second camp needs a level 3 Nexus.
- [ ] **4.10 Around the campfire.** Train a few different troops and look at your Army Camp. → Every finished troop appears on a mat with a flash of light and looks at the fire. After the last one you hear a sound. Hold the camp and drag it: they come along. After a raid, the troops you dropped are gone.

#### 5. Raiding (2 players)

Until a player has finished 3 raids, they only find bases made by the computer, and nobody finds them. To skip that, type `setdata me Raids 3` with both players.

Alone you can do this too: you then raid bases made by the computer, which have no trophies to win or lose.

- [x] **5.1 No troops.** Press the raid button without troops. → The Army window opens.
- [ ] **5.2 Look first.** Press the raid button with troops. → Your army page: heroes, troops, spells and clan troops, each with its own number, and a "!" where there is still room. Press Attack!, look around, leave. → You saw what you could steal. It cost you nothing.
- [x] **5.3 Win.** Drop 10 Goblins around the other player's base while it only has its first buildings. → "Victory" with 3 stars, what you stole, a star bonus of 300 each, and 30 trophies.
- [x] **5.4 Lose.** Drop your only Goblin close to a turret. → "Defeat" and "All troops defeated". You lose trophies if you had any.
- [x] **5.5 Give up.** Drop one troop and press "End battle". → It asks "Sure?" first. After the second press: "You ended the battle". That troop is gone, the others are still yours.
- [x] **5.6 Time's up.** Raid with a single Barbarian. → After 2 minutes "Time's up". You keep the stars you have.
- [x] **5.7 Too close.** Tap right next to a building. → "Drop troops further away from buildings and walls". No troop is used.
- [x] **5.8 Walls.** Raid a base with a short line of walls, then one with a closed ring around the Nexus (20 walls). → Troops walk around the short line and break through the ring. A Bomber opens three walls at once.
- [x] **5.9 Quit halfway.** 💾 Stop the game in the middle of a raid, play again. → The dropped troops are gone, and it counts as a defeat.
- [x] **5.10 Nobody to raid.** Raid when you're the only player. → A base like "Bandit Camp", with "Level 1, made by the computer" below it. You can steal from it, but your trophies stay the same.
- [x] **5.11 Another one.** Press **Next** a few times on a base made by the computer. → A different layout every time, with a gap in the wall somewhere else.
- [ ] **5.12 A new player.** Become a new player (table above) and finish 3 raids. → Every base is made by the computer, and the top of the raid log counts along. After the third, the result window says "From now on you raid real players, and they can raid you".
- [x] **5.13 Red ground.** Destroy a few buildings while you still have troops left. → The red area stays the same, and you can't drop troops where a building stood. Your troops can walk there.
- [ ] **5.14 Behind the computer's walls.** Raid a base made by the computer and look at the red ground. → Everything inside the walls is red, also next to the gap. Tap there. → No troop is used.

- [ ] **5.15 A fair fight.** With a level 3 Nexus or higher, raid the computer a few times with a full army. → You don't get 3 stars every time. Heroes, spells and a good place to start make the difference. If every raid is won, or every raid is lost, write down your Nexus level and your army.
- [ ] **5.16 Dear troops.** Raid the same kind of base with Barbarians and Archers, then with Ogres and Wizards. → The second army destroys more, and costs more.

#### 6. Being raided (2 players)

- [ ] **6.1 The log.** Let the other player raid you. → Your raid log opens with who it was, their stars, and what you lost.
- [ ] **6.2 Shield.** Look at the top of the log. → After 3 stars: "Shield: 11h 59m". The same time is below your name on the home screen. The other player can't find you.
- [ ] **6.3 Replay.** Press "Replay". → The same battle, with the same end.
- [ ] **6.4 Revenge.** Press "Revenge" and drop a troop. → You raid them back. Your shield is gone, and the button turns grey.
- [ ] **6.5 While you're away.** 💾 Leave, let someone raid you, come back. → The log opens and shows it. Test this one with friends (way 4).

#### 7. Clans (2 players) 💾

- [ ] **7.1 Start one.** Open Clan and type a name. → You pay 500 Crystals and you're the Leader.
- [ ] **7.2 Name taken.** The other player types the same name. → "That name is taken". They pay nothing.
- [ ] **7.3 Join.** The other player searches the name and presses "Join". → Both read "Player2 joined" in the chat.
- [ ] **7.4 Chat.** Press "Hello!". → The other player reads it.
- [ ] **7.5 Give troops.** One player presses "Ask for troops", the other presses "Give". → The troops move over. They don't need space in the camp.
- [ ] **7.6 Ranks.** The Leader opens Members and presses "Promote". → The member is an Elder now, and can kick members but not the Leader.
- [ ] **7.7 The Leader leaves.** Press "Leave clan", and again when it asks "Sure?". → The other player is the Leader now.

You can do one clan action every 2 seconds. If you're faster, you read "One moment...".

#### 8. Clan war (2 players, one clan each) 💾

Make the war shorter before you start it (table above). Otherwise 8.3 takes 24 hours.

- [ ] **8.1 Start.** Both leaders open War and press "Start a war". → Within half a minute both see the other clan's bases.
- [ ] **8.2 Attack.** Press "Attack" and win. → 3 stars and "War attack for" your clan. No loot and no trophies, but the score goes up.
- [ ] **8.3 The end.** Wait until the time is up. → "Your clan won!" The "Collect" button works once.

#### 9. Gems (1 player)

- [ ] **9.1 Fill a storage.** Press the green + at the top right and tap the Crystals. → The storage is full, for 1 Gem per 100.
- [ ] **9.2 Shield.** Buy the shield for 100 Gems. → "Nobody can raid you now. Raiding someone removes the shield". A new player can't buy it and reads "You don't need a shield yet".
- [ ] **9.3 Too few Gems.** Tap the shield with 50 Gems, after 3 raids. → The price is red, and you read "Not enough Gems".
- [ ] **9.4 Buy Gems with Robux.** 💾 Put a product id in `GemShop.luau` and buy it. → You get the Gems once, and still have them when you come back.
- [ ] **9.5 Daily reward.** Look at the Daily button above the shop. → It has a red 1. Tap it, then "Collect". → You get 5 Gems with a sound, day 1 gets a check mark, the button turns grey and shows how long until the next one, and the red 1 is gone.
- [ ] **9.6 The next days.** Type `setdata me Daily.Day -1` (F2) and collect again, seven times in all. → Day 7 gives 50 Gems. After one more time the week starts again with day 1.

For 9.4, use your cheapest product first. Buying inside Studio is normally free, but no official page seems to promise it, and [one developer says they were charged](https://devforum.roblox.com/t/roblox-playtest-gamepass-subtracted-real-robux/4753185).

#### 10. Phone (1 player, Device Simulator)

- [ ] **10.1 Camera.** Move with one finger, pinch with two. → The camera moves and zooms.
- [ ] **10.2 Build.** Hold a building for a moment, then drag. Then swipe quickly over a building. → The first moves the building, the second only the camera.
- [ ] **10.3 Raid.** Tap, then swipe. → A tap drops a troop, a swipe doesn't.
- [ ] **10.4 Windows.** Open every window on a small phone. → Nothing is cut off, and your thumb can hit every button.

#### 11. When things go wrong (2 players)

- [ ] **11.1 Slow internet.** Under **Network** choose "Bad Connection (3G)", press **Apply**, then raid. → The result shows the stars you saw, and the right troops are gone.
- [ ] **11.2 No saves.** Turn off the switch from step 2 of the setup. → You can still build and raid. Clans say "The clan service is busy, try again".
- [ ] **11.3 Quick rejoin.** Leave and join again at once. → You read "Still loading your save, this can take a minute" at worst, and then your base is there. Test this one with friends (way 4).
- [ ] **11.4 Strangers have no commands.** Start 3 players. As Player3, who isn't an admin, press F2 and type `setdata me Gems 100`. → The command is refused, and Player3 still has 50 Gems.

#### 12. New buildings, troops and effects (1 player)

First get money (table above) and upgrade the Nexus to level 5. The computer's bases then have every new tower and trap.

- [x] **12.1 Shop.** Look at every tab. → Every building and all six decorations have a picture. A plain box with a name on it means that the model is missing.
- [ ] **12.2 Towers.** Raid with Gargoyles, then with Barbarians. → The Mage Tower throws magic at groups. The Ember Spire holds one beam on one troop. The Wind Horn blows only the Gargoyles back. The Eagle Artillery hits troops far away, but not close to it.
- [x] **12.3 Traps.** Keep raiding. → You can't see a Spring Trap or a Sky Mine until a troop comes too close. It works once.
- [ ] **12.4 Golem and Crystal Warden.** Train a Golem (Summon Altar level 5), and use the Crystal Warden (Hero Camp level 4). → They walk and attack with their own animations, and their feet are on the ground.
- [x] **12.5 Spells.** Drop Lightning, Healing and Rage in a raid. → Each one has its own picture, as wide as the circle it works in.
- [x] **12.6 Spell Forge.** Without one, tap Lightning in Army > Train. → "Build a Spell Forge first". Build one and train a Lightning. → The line above the spells says 5/5, and the army space stays the same. Fill the army with Goblins. → A spell can still be trained.
- [x] **12.7 A better Rune Lab.** Tap the Rune Lab, press "Research" and remember the time of an upgrade. Then upgrade the lab. → The same upgrade is 10 % shorter for every level of the lab, and troops can go one level higher.
- [ ] **12.8 Alliance Hall.** 💾 Start a clan. Open Clan before and after you build one. → Your clan can give you 13 spaces of troops, not 10.
- [x] **12.9 Reward Chest.** Click it when an icon is above it. → You get the Gems, and green gems fly out.
- [ ] **12.10 Phone.** Drop a full army with a few spells. → The game doesn't stutter.
- [x] **12.11 Witch.** Train a Witch (Summon Altar level 5) and drop her behind an Ogre. → Two Skeletons rise next to her at once, and two more every 7 seconds, up to 6. They run ahead and fight with swords. When she falls, the last ones keep fighting and no new ones come.

#### 13. The screens (1 player, then the same on a phone)

The tests read every word on the screen, but they can't see. These need your eyes.

- [ ] **13.1 Icons.** Look at every window. → Every icon is a picture. An empty square means that a line in `Icons.luau` needs another id or emoji.
- [ ] **13.2 The corners.** Look at your base without a window. → Your name, level, trophies, free builders and shield at the top left, your money at the top right, Raid and Army at the bottom left, Bag and Shop at the bottom right. Roblox's own buttons don't cover any of it.
- [ ] **13.3 Chat.** Press Play. → Roblox's chat window is closed. The chat icon at the top still opens it.
- [ ] **13.4 Buttons.** Hold a button down. → It sinks in a little, and comes up when you let go.
- [ ] **13.5 Why not?** Tap things that are grey, or that have a red price. → You always read why it doesn't work.
- [ ] **13.6 Red dots.** Look at the Shop button, then at the tabs. → The dots count what you can buy right now. When you buy something, they go down.
- [ ] **13.7 Info.** Tap the small "i" on a card. → You read what it does, and nothing is bought.
- [ ] **13.8 Stars.** Win a raid with 3 stars. → They pop up one after the other, each with a sound.
- [ ] **13.9 Reset.** Press Esc and reset your character. → Nothing changes on the screen, and the old shop doesn't come back.
- [ ] **13.10 Colours.** Look at your base and at every window. → Windows are brown wood in a grey stone frame. Raid and Shop are gold, the other buttons beige. You can read every word, also on the wood. The grass is a soft green and doesn't glow.
- [ ] **13.11 Village sounds.** Turn your sound on and stand in your village. → Calm music and a few birds. Zoom in on an Army Camp: the fire crackles, and it gets quieter when you move away. Open a window, press buttons, buy something with Gems. → Each has its own sound, and none is annoying after ten times.
- [ ] **13.12 Battle sounds.** Raid somebody with many different troops, a hero and a spell. → The village music fades out, a horn when the base is found, then battle music. Arrows, cannons, magic and lightning sound different. You can still hear the music in a big fight. The last 10 seconds tick.
- [ ] **13.13 Too loud or too quiet.** Write down each sound that stands out. → Change its `Volume` in `Sounds.luau`: half the number is clearly quieter.

#### 14. The Commander, skills and items (1 player)

Get money and `setdata me Moonstones 30` first (table above). Then upgrade the Nexus to level 3 and the Hero Camp to level 3, and build a Skill Shrine (shop, Army).

- [x] **14.1 You in the game.** Open Army > My army. → The first card is the Commander, and it shows your own avatar.
- [ ] **14.2 On the field.** Drop the Commander in a raid. → Your avatar walks and hits with a sword in its hand. It stands on the ground, as tall as the Knight.
- [ ] **14.3 Roll a skill.** Tap the sign with the sparkles above the Skill Shrine, or tap the building and then "Skills". Press "Roll". → You pay 3 Moonstones. A gold frame jumps over the cards and stops at your new skill. The number on every card is its chance.
- [ ] **14.4 Equip.** Roll until you have two skills. → The first one is "On" and has a place on the big card. The "Equip" of the second one is grey and says "Unequip another skill first". A tap on the lock says "Your Commander needs level 3 for this".
- [ ] **14.5 Use it.** In a raid drop the Commander, then tap the green card with the skill. → It works right where the Commander stands, once per raid.
- [ ] **14.6 Hero skills.** Drop the Knight, then tap his card again. → Barbarians appear beside him. The Crystal Warden's skill keeps everyone around him safe for a few seconds.
- [ ] **14.7 Better skills.** Press "Upgrade" next to a skill. → You pay Aethers, and the numbers grow. A skill can't be higher than your Hero Camp.
- [ ] **14.8 A better Shrine.** Upgrade the Skill Shrine. → The blue, purple and gold skills have a higher chance than before.
- [ ] **14.9 Find an item.** Win a raid with at least one star. → The result window says "You found". The Bag button has a red number.
- [ ] **14.10 Wear it.** Open Bag, tap the item, then tap who gets it. → "On" on their card. In Army, their numbers are higher and green.
- [ ] **14.11 Compare.** Tap the Commander, then Items, and tap a weapon that isn't used. → The numbers say what would change, like "156 > 141": red is worse, green is better.
- [ ] **14.12 For a whole troop.** Give a Goblin an item. → "One item for all of them: every Goblin gets the bonus."

## Way 2: automatic tests

They run the real server and the real screens, only without Studio:

```bash
lune run tests/run                  # all of them
lune run tests/Home.test.luau       # one file
```

| Use cases | Tested in |
|---|---|
| 1 Starting | `Home`, `Tutorial`, `Saves` |
| 2, 3 Building, resources | `Home`, `BuildingService` |
| 4 Army | `Army`, `TroopService` |
| 5 Raiding | `Raids`, `BattleService`, `Simulation`, `ComputerBase`, `Balance` |
| 6 Being raided | `Defence` |
| 7, 8 Clans and wars | `Clans`, `Wars` |
| 9 Gems | `GemShop` |
| 10 Phone | `Controls` |
| 11 When things go wrong | `Raids`, `Saves`, `Monkey`, `Commands` |
| 12 New buildings, troops and effects | `Army`, `Clans`, `CombatEffects`, `Effects`, `Home`, `Simulation` |
| 13 The screens | `Home`, `Army`, `GemShop`, `Tutorial`, but only what they say |
| 14 The Commander, skills and items | `Kits`, `Army`, `Simulation` |
| All of it in one go | `Studio` |

**Cheating** can only be tested this way, because normal buttons can't cheat. In a test, `me:forge(...)` sends any message a cheater could send, like "place a turret for free".

### Write your own

Every use case has three parts: **given** (the start), **when** (what the player does) and **then** (what must be true). Save this as `tests/MyFirst.test.luau`:

```lua
--!nonstrict
local process = require("@lune/process")
local testkit = require("./testkit")
local World = require("./world")

testkit.test("a turret you can't afford is refused", function()
	-- Given: a player with 100 Crystals
	local me, world = World.solo({ Crystals = 100 })

	-- When: they place an Arcane Turret, which costs 150
	me:place("ArcaneTurret", 2, 2)
	world:step(1)

	-- Then: they are told why, nothing is paid and nothing is built
	testkit.ok(me:sees("Not enough Crystals"))
	testkit.eq(me:data().Crystals, 100)
	testkit.eq(me:buildingModel("n5"), nil)
	world:check()
end)

process.exit(testkit.run())
```

Run it with `lune run tests/MyFirst.test.luau`. Then change 100 to 150 and run it again. It must fail now. **A test that can't fail tells you nothing.**

| Part | Useful functions |
|---|---|
| Given | `World.solo({ Gems = 5 })`, `me:give("Troops", World.army(10))` (10 Goblins), `world:rival(9, { ... })` (someone to raid) |
| When | `me:press("Army")`, `me:pressRow("Goblin", "Upgrade")`, `me:place(...)`, `me:clickBuilding("n2")`, `me:search()`, `me:deploy(1, 5, 5)` (a Goblin at cell 5, 5), `world:step(60)` (a minute later) |
| Then | `me:sees("text")` (on the screen), `me:sees("Goblin", "x1")` (both on the same card, row or button), `me:data()` (the save), `testkit.eq(a, b)`, `world:check()` (no errors anywhere) |

Lost? `print(table.concat(me:texts(), " | "))` prints everything on the player's screen. `tests/README.md` has more.

## Way 3: random players

Three players press random buttons, and one of them cheats. Servers crash and the internet is slow. After every round the test checks that the screens and the server still agree:

```bash
lune run tests/Monkey.test.luau 100 119
```

Each number is a different game, and the same number always plays the same game. If game 107 fails, run `lune run tests/Monkey.test.luau 107 107` until you understand why.

## Way 4: friends

1. Publish a second game that only your friends can open, so testing never touches real saves.
2. Give them the game and say nothing. Watch where they stop or ask something. That's where the game is unclear.
3. Afterwards ask: What did you want to do next? What was annoying? Would you play again tomorrow?

## When a use case fails

Write down: its number, what you did, what you expected, what you saw, and the red and yellow lines from the Output window.

Then, in this order:

1. Write an automatic test that fails in the same way.
2. Fix the code until the test passes.
3. Keep the test. If the bug ever comes back, you'll know in half a minute.

## Practice: two real bugs for you

These two turned up while this guide was written, and were left in for you. They only show a wrong number, so nothing is damaged.

1. **"-0 trophies".** Raid someone when you have 0 trophies, drop one troop and end the battle. The result window says "-0" next to the trophy. The number comes from `RaidConfig.Reward`. In Luau `-0 == 0` is true, but they print differently. What should the player read here?
2. **Trophies you never had.** Let someone win against a player with 0 trophies. The raid log says "-30" next to the trophy, but the player lost none. The log entry is made in `Mail.Raid` in `Mail.luau`. What did the save really lose?

For each one: see it in the game, write the test, watch it fail, fix it, watch it pass.
