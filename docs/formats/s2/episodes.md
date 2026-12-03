# S2's episodes: paths, keys, systems and PC input

Facts about the shipped data of S2's five episodes and how Minecraft2.exe plays them: each episode's path of scenes, the keys that carry between scenes and episodes, the systems an episode adds, its debug starts and the PC input of its interactions.
The area page [s2](../../areas/s2.md) holds the port's play of them and its comparisons; [new-game](new-game.md) holds a new game's steps.

## Paths [LOCAL the episodes' dlogs, "Game - Load Script On End"]

- Ep201, 19 scene visits from a new game: the recap (`PreviouslyOnMC201`), OrderHallTreasureRoom201, BeaconTown, CaveWondersTunnels, CaveWonders, BeaconTownOutskirts, RivalTown, RivalTownTreasureRoom, BeaconTownOutskirts' return, BeaconTownAlley, BeaconTownMapShop, OrderHallTreasureRoomNight201, SeaTempleOcean, SeaTempleExterior, SeaTempleInterior, SeaTempleInteriorCenter, CaveWonders' return, BeaconTown's return, NextTimeOnMC201.
- Ep202: PreviouslyOn (three recap scenes), BeaconTownDamaged, BeaconTownRebuilt, WonderlandForest, Wonderland, WonderlandHub, WonderlandRollerCoaster, WonderlandRideA (Petra) or WonderlandRideB (Lukas), WonderlandRideC, WonderlandSpire, NextTimeOn.
- Ep203: PreviouslyOn (three recap scenes), PrisonMaze, PrisonOffice, PrisonMushRoom, PrisonZombieMine (its admin dialog), PrisonCellXara, PrisonHallway, PrisonMaze's return (`bEnteredPrisonMaze`, then the tower dialog), NextTimeOn.
- Ep204: PreviouslyOn (Ep203's three recap scenes), UnderneathTower (with the episode's opening credits), UnderneathXaraTown, UnderneathCliffs, UnderneathFredTown, UnderneathRoad, UnderneathRomeoTown, UnderneathRomeoChallenge, UnderneathAdminCabin, UnderneathXaraTown's return (`kAct` 3, `env_underneathXaraTown_return`), TempleHub, NextTimeOn.
- Ep205: PreviouslyOn (four recap scenes), CaveWonders205, BeaconTownTwisted, BeaconTownMapShopTwisted, BeaconTownTwisted's hunt (`env_beaconTownTwisted_hunt`), BeaconTownTwistedNight (the heist), TowerTwisted, TowerPrisonTwisted, TowerOfficeTwisted, TerminalControlCenter (the build puzzle, then TerminalMontage's Vos, snow admin, rival and Fred segments), its return, TowerOfficeTwisted's return, BeaconTownTwisted's return.
- The season ends in BeaconTownTwisted's return: `BeaconTownTwisted_EndEpisode` unlocks achievement 30 and runs `Menu_EndEpisode("205", false)`, which shows no Next Time On but the title card, the season's stats page (SeasonStats.lua, UI_StatPageSeason.lua) and the closing credits, then `Game_EndEpisode("Menu", "Menu_Main")`. [LOCAL BeaconTownTwisted.lua]
- Every script Ep204 shares with Ep203 is Ep203's byte for byte; its new scripts are its scenes' own. [LOCAL]

## The generated sets [LOCAL generatedLog201A … generatedLog204B]

- A new game of a later episode takes the skipped episodes' generated logs ([new-game](new-game.md) "A later episode from a new slot").
- Ep203's set A carries "Episode 202 - Sent Jack After Clock", "Left Stella" and "Went On Ride A" true.
- Ep204's set A carries those three, "Petra Choice" Adventurer and every Ep203 key false but "Chose Diamond Sword"; set B carries the opposite, with the diamond sword too.
- Ep205's sets A and B differ only in Ep204's keys (Wore Pajamas, Left Radar, Let Jack Fall, Gave Xara Bed, Jesse Promises Petra); the earlier keys are the same in both (Sent Jack After Clock, Left Nurm and Stella Joined Team true).

## Keys read later [LOCAL the episodes' dlogs and scripts]

- Ep201's scenes read: a choice's answer, Rival Town's fight-or-sneak peek, the escape's help to Jack or Petra, Beacon Town's errands and the previous season's Magnus, build and Ivor's house.
- Ep201's choices that Ep202 and Ep205 read are logged by node: the cooking (the pie, the cake, both), the pagoda (stone, wood, wool), Called Stella Rival, Snuck into Rival Town, Left Radar in Charge, Chose Wall, Chose Jack, Got Hit By Pistons.
- Some keys appear in the dialogs only as their symbol; `LogicSet(CRCToSymbol("<decimal>"), …)` sets them.
- Ep204's: "1 - Let Jack Fall" (the Cliffs' deal refused or timed out; read in Fred Town, the Road, Romeo Town, the Admin Cabin, Xara Town's return and by Episode.lua's sword), "2 - Won Contest" (Fred Town's trivia: Lapis Blue, Waffles, Birch), "2 - Wore Pajamas" (offered only after a won contest; Jesse's clothes from then on), "2 - Blocco Fetches", Romeo Town's armour (the slot's "Neath Armor"), "3 - Left Radar" (the big choice, stored hashed) and Fred Town's, the Road's, the challenge's and Xara Town's own hashed keys.
- Ep205 reads from Ep204's choice log: Let Jack Fall, Wore Pajamas, Gave Xara Bed, Left Radar, Jesse's answer to Ivor and what Jesse promised Petra; and from S1: "Episode 103 - Chose Magnus" and "Episode 105 - Demolished Ivor's House".
- Ep202's `cs_walkToClock_4` and `_5` (Wonderland) and `cs_stella_5`, `_6`, `_13` and `_14` (the forest), the Snuck and Called Stella Rival variants, hang from choices without display text: no click shows them and a timer that runs out takes another answer. No PC play reaches them. [ORACLE2 ep202 Wonderland and Wonderland Forest debug starts, timers run out]

## Slot values [LOCAL CaveWonders.lua, BeaconTown.lua, PlayerChoice.lua] [ORACLE2 ep201 Cave of Wonders Return]

- From the cave's return on, CaveWonders.lua and BeaconTown.lua dress Jesse in `PlayerChoice_GetArmor()`, the slot value "Jesse Armor Choice" that the order hall's stand sets and "shield of infinity" when the slot has none.
- Ep204's Romeo Town armour is the slot value "Neath Armor" (`SaveLoad_SetSlotValue`), which Jesse wears from the Romeo challenge onward.
- Both are slot values, not choice keys: a debug start reads whatever the current slot holds and a slot that another run left keeps them.
- The main menu's save-file label (`Menu_Saves_SetSaveFileText`, a disk icon after "Not Signed in") shows when the current slot is a bundle another run left while slot 1 holds a save; a fresh install's one slot shows none. [ORACLE2 ep204 the main menu after the end screens]

## New systems [LOCAL the episodes' scripts]

- Ep202: the shooting gallery (ShootingGallery.lua, Ride B's bow and fishing rod), ranged enemies (CombatStrayAI.lua, WeaponRanged.lua and projectiles: the strays), the snow golem boss (CombatSnowGolemAI.lua), the episode's crafting recipes (local tables in the ride scripts), the Reuben memorial's free build with a done question, peeks with a panic meter at the colossus's stations.
- Ep202's Ride A: the item frames' answer is eye, diamond, eye, diamond, eye; `cs_revealChest` gives the slabs, quartz and glass for the daylight sensor.
- Ep203: the ghasts and the SuperGhast boss (CombatGhastAI.lua, CombatGhastBossAI.lua), whose fireballs are projectiles a sword swing hits back (`Projectile - Can Be Hit`, WeaponMelee.lua's hurt boxes against the current target's projectiles); the MushRoom's slot puzzle (Button 1, then Button 3, once the painting is looked at); the lever crafted in the mine; the cookie or stew.
- Ep203's Cell Xara choice between Nurm and Lluna, left to run out, ends in a scene where walking onto the vacant pressure plate kills Jesse.
- Ep204: Fred Town's trivia contest (it starts with Binta's timed "I'm ready") and Fred's head free build, the house's basement (a closet station's button), the Romeo challenge's stage 1 (magma cubes and a golem; a pressure plate drops a waterfall where Jesse stands on it and the golem following him walks into it), its arms stage and TNT crafting, the amulet's station at the portal, the big choice peek between Radar and the Fred folk.
- Ep205: the heist's seven crafting recipes (paper, sugar, five fireworks), the hunt's peeks and panic meter, the Control Center's free build checked against its design (`Build_GetBuildMatchesCompletedData`), the snow admin (CombatSnowAdminAI.lua: only his own snowballs hit back stun him), the season stats page.

## Debug starts [LOCAL Utilities.lua, Episode.lua, resource_sets.json]

- The "Debug ID" buttons of Ep202's debug menu (the fight, the sneak and peek, the stray combat, the rides' later beats) take effect only under `IsDebugBuild()`, `IsToolBuild()` or the DebugMenu resource set, which the shipped install lacks. They start at the scene's start.
- Ep205's montage buttons run `LogicSet('Debug ID', n)` on a key `logic_game` lacks, which stores nothing. Every montage button plays Vos's segment; a start at another segment needs the key created first.
- Ep203's Next Time On debug start stops at the end-of-episode menu and a chore played there does not advance. [ORACLE2 ep203 Next Time On debug start]

## Scene starts [LOCAL Callback.lua] [ORACLE2 ep202 Wonderland Ride A (Petra) debug start, a raising callback added]

- A scene's start runs `Callback_OnGameSceneStart:Run`, a plain loop in the scene's open thread: a script error inside one callback ends that thread and the callbacks after it do not run.
- Ep202 registers three, in this order: QuickTimeEvent.lua's, Build.lua's (which loads a free build from the save slot) and StruggleQTE.lua's.
- Each scene's start prints the light composer's template rig without a character (`templateRig_charLightComposer`, its character "") and `PlayerChoice_SetAllTextures` prints "Customization Error" for `material_skM1_jesse201_eyes_skM1_jesse201_skinA_M - Diffuse Texture`, as Jesse's eyes mesh has its own material without the `skinA` key. [ORACLE2 ep202 Wonderland Ride A (Petra) debug start]
- Jesse's pauldrons take his clothes texture. [ORACLE2 ep201 Treasure Room Intro]

## Data no boot holds [LOCAL]

- `skM1_lawrence_armor.d3dmesh` ships with no vertices.
- Ep204's Next Time On armour stands (`obj_skinJesse*201`, `obj_armor*201`) refer to diffuse textures by handles that no shipped archive holds (`2e65600e6dd3d83a`, `59e41b48f1649c42`: none of S2's 6,284 textures hashes to them) and no shot of the trailer shows them.
- Ep203's Next Time On keys Ivor a style idle (`skM1_idle_ivorSarcasticA.chore`) that ships only with Ep204 and Ep205. Ep203's mount cannot load it and the key plays nothing.
- Ep202's recap refers to Ep201's `rec_env_seaTempleInterior_escape_*` clips, which Ep202's boot does not hold; `obj_axePrismarineSoldier05`'s Location Info refers to `PrismarineSoldiers`, an agent no scene has.

## Run-to-run timing of the exe [ORACLE2 ep201 new game] [ORACLE2 ep201 Beacon Town debug starts]

- After a scene swap, the first exchange's voices start 1 frame late and the next exchange's first voice 0–2 frames late, the amount changing between runs: the voice data loads on demand, as the swap preloads no dialog.
- A newly loaded bank's first sound (BeaconTown's chicken) starts 0–1 frame late.
- A choice time in the slot's log is a difference of two total times counted from the engine's start, menus included. It agrees between runs only within the float spacing of a total time up to 1024 s.
- In Beacon Town's errands `cs_pagodaBuild`'s end runs `StruggleQTE_Enter`, whose struggle starts about 30 frames after the station shows again; a station use in that frame keeps the struggle from starting and the exe takes either side of that frame from run to run (its station dialogs a frame apart).
- Before the stats page and again over the main menu the exe shows its network popup (`ui_popupNetwork`, a busy icon). Its stats page and credits start 32 frames later and end 1.6 s later than without it. [ORACLE2 ep205 Beacon Town Twisted return to the menu]
- In Ep201's Next Time On the popup holds the trailer's start while the sky idles run. The exe's sky stands 32 frames ahead (the trailer at frame 7481 with the sky idle from frame 11). [ORACLE2 ep201 Next Time On]

## PC input [LOCAL json/imap and their handlers, ReticleController.lua, Reticle.lua, Game.lua, Peek.lua, Crafting.lua] [ORACLE2 ep202 Beacon Town Damaged, Wonderland Ride A, Wonderland Ride B]

The game's input maps give each interaction its keys; the exe's key handlers post each key's VK and the mouse buttons ([bindings](bindings.md) "Input").

| Interaction | Mouse and keyboard |
|---|---|
| Dialog choice | click its button, taken on the release; or up and down to move the selection and Enter; a timed one runs out to its default |
| QTE prompt | its key (W, A, S, D or the arrows, E, Q); Enter answers any key prompt |
| In-world prompt (a shooting gallery target) | the reticle onto it, left click |
| Struggle | Q to mash (half strength in cursor mode), E for the finishing blow |
| Chored movement (the climbs, the run) | hold the direction: W, A, S, D or the arrows |
| Station peek | A or D (or left, right) turns the view; the mouse onto the exit's dot and a left click runs to it |
| Big-choice peek | A or D looks at one side, a left click chooses; no key chooses (Peek.imap's select is Confirm, a left click's) |
| Free walk, stations | W, A, S, D or the arrows walk, Shift runs; the mouse moves the reticle and pans the camera; on a dot its verbs open: one verb, click; more, the mouse onto the verb and click |
| Crafting | click an inventory item, click each grid square to place one, click the confirm button |
| Free build | click an inventory item, point at a block's face and click to place; right click removes, giving the block's item back; the done button |
| Combat | left click attacks (held, the bow draws and fires on release); W, A, S, D move; Q and E change target; Enter attacks |
| Death | Enter, a click or a right click continues from the checkpoint |
| Pause | Esc opens the menu; Space pauses without it |
| End screens | click the stats screen's continue |

- In a free walk, a station and a peek with a dot the cursor is hidden and held at the screen's centre and the reticle moves by the pointer's travel: a screen's width of travel crosses the screen, with no speed setting and Invert Joystick flips it up and down.
- The reticle is kept 4 % from the sides and 8 % from the top and bottom; the camera pans with it where the camera is a pan camera.
- In choices, menus, crafting and the free build the cursor shows and follows the pointer.
- Keyboard alone plays choices, prompts, struggles, walking and a peek's turns; a free walk's or a station's use, the big choice, crafting and the free build need the mouse, as the reticle takes keys only on the Xfinity box.
- At the damaged town's first station the peek opens with the reticle and the cursor hidden; the pointer pushed into the left edge moves the hidden reticle and turns nothing; A turns the view left and shows the exit's dot with the reticle; the pointer onto the dot selects the exit (one verb, Run To) and a left click runs `cs_sneakToStation2`.
- In Ride A's sculpture room, from beside the statue's platform, the camera leaves the statue's dot past the right edge and its verbs open off the screen, the reticle stopping at 96 % ([quirk](../../quirks/Q-ep202-sculpture-room-verbs-off-screen.md)).
- Ride A's item frames are hidden from the scene's start and shown by `use_chest` in the node that gives the five spider eyes; a hidden agent gets no reticle dot ([quirk](../../quirks/Q-ep202-item-frame-look-softlock.md)).
- The zombie mine's crafting table moves its camera after an item is picked up. A click takes the slot under the pointer when the button goes down. [LOCAL Crafting.lua]
