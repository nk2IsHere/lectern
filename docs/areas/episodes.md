# Episodes: S1's eight episodes in the port

## What it is

Every S1 episode is sliced whole, boots on S1's own Lua and plays from a new game (choice sets A and B) to its end; Ep108 plays on through the credits and World Chicken Zombie into the main menu.
Each episode reads the previous episodes' choices from the save store's event log or from the shipped `generatedLog10<n>A/B` logs.
This page holds the live table and the per-episode facts that are not format facts; how a new episode is brought up is the episode check ([testing](testing.md)).

## Code

- Slicing: `mcsm slice s1 --episode=Minecraft10<n> --views` ([pipeline](pipeline.md)); the live slices are `$MCSM_DATA/converted/s1/slices/ep10<n>` and `adv_forestTreehouse` (single-scene tests and D1).
- Bring-up and sweep: `packages/mcsm_game/tool/episode_check.dart`, `episode_probe.dart`, `debug_menu.dart`.
- Choice hand-over tests: `packages/mcsm_game/test/choice_carry_ep10<n>_data_test.dart` (slicedata, `$MCSM_EP10<n>_SLICE`).
- Routes: `apps/mcsm_player/tool/routes/` (`adv_forestTreehouse.json` is the golden free-walk route, `ep101.json`, `ep101_chase.json`, `ep103.json`); the corpus records new-game routes for every episode.

## How it works

### The live table

| Ep | Title | First script | Recap copies | Live slice (converted / unresolved / clip gaps) | Sliced at | Debug entries |
|---|---|---|---|---|---|---|
| 101 | The Order of the Stone | TheEnd | none | 23,524 / 596 / 235 | b1a15a44 | — |
| 102 | Assembly Required | PreviouslyOn | 8 Ep101 scenes | 24,354 / 726 / 193 | b1a15a44 | — |
| 103 | The Last Place You Look | PreviouslyOn | 6 | 20,147 / 1,163 / 123 | b1a15a44 | 12 |
| 104 | A Block and a Hard Place | PreviouslyOn | 8 | 25,731 / 1,390 / 227 | b1a15a44 | 22 |
| 105 | Order Up! | JungleFortressNight | none | 27,206 / 591 / 209 | dc4cdce1 | 20 |
| 106 | A Portal to Mystery | PreviouslyOn | 3 Ep105 scenes | 20,710 / 2,122 / 181 | dc4cdce1 | 25 |
| 107 | Access Denied | PreviouslyOn | 3 Ep105 scenes | 19,453 / 2,138 / 175 | ff7adb42 | 23 |
| 108 | A Journey's End? | PreviouslyOn | 6 | 23,600 / 803 / 268 | b1a15a44 | 22 |

- Every episode: 0 failed conversions, every debug-menu entry enters headless with 0 unbound names and no ScriptErrors, new games A and B reach the end of the episode (the corpus caps a few where the driver loops).
- Most unresolved entries are true absences: recap copies naming earlier episodes' block meshes and idles that the episode doesn't enable, agents a chore names that its scene lacks, cut voice lines in no landb, hash-only references.
- The owner has played all eight episodes in the real-time player; every reported bug is fixed or proven faithful.

### Boot and hand-over

- Each episode boots `Minecraft10<n>` + `UI` + `Menu` (+ `JesseMale`, `JesseMale10<n>`, `JesseMaleChores10<n>`); the recap's SceneLoader or node-chain preloads add the `adv_previouslyOn*` copies ([resdesc](../formats/telltale/resdesc.md) "Episode boot").
- The recap's 3D copy draws under the recap scene by Scene Render Layer; its idles from earlier episodes are absent because those sets aren't enabled, as in the exe.
- There is no direct episode-to-episode hand-over: an episode ends in the end-of-episode menu, then the main menu and Episode Select.
- `--choices=random|A|B|save` and the launcher's New game buttons pick the shipped logs or the save slot's own; keys are read case-blind (Ep103's logs ship lower-case).

### Per-episode notes

- **Ep101:** a new game runs TheEnd's 114 s exchange into the treehouse; the treehouse slice ends at `SceneOpen(adv_forestStage)` when used alone; voice lines trimmed by their contribution curve and the six blockless crafting lines in `cs_tunnelPassage_34` are silent in the exe too.
- **Ep102:** a dialog binds its chores in every scene that plays it; `Rotate Host Node` look-at is built; footage of NetherTransition shows the Olivia branch, while the owner plays the Axel branch, so exe frames are the reference there.
- **Ep103:** Wool World's fog is the exe's when the scene is reached the player's way (the debug start's haze comes from the paused ladder chore).
- **Ep105:** the TownDestroyed crowd's idles come from bulk-idle chores; the lava-lever puzzle needs a hint for the probe; the throne room's lightning flashes at random phases in both games.
- **Ep106:** `generatedLog105A`'s epage stores its default section compressed; Parallel dialog nodes and float-less particles (samples decoded from the maps) first appear here; the opening credits are single-sided world text placed by the free-run chores.
- **Ep107:** the only S1 class no database names lives in `portalNetwork_16`, which the exe can't load, so its exchange plays the empty generated chore; it is the first episode whose timed beats kill Jesse on the default path; PAMA's faces are chore texture values.
- **Ep108:** the end of the season unlocks achievement_50, shows the offline popup (online the exe shows the stats cube), rolls the closing credits with `mus_noMoreCreeperslinear`, loads WorldChickenZombie (picked by Ep101's choice), then the main menu with the TownFair key art.
- **Every episode:** the credits dialogs, `TextGetNumLines`, the Text Render Layer, the key-art scene and the install's archive list in the manifest, the title's content refresh (`IsRunningGog` true) and choice registration's Evaluation A came with Ep108's bring-up.

### Season 2

- Ep201 is being brought up scene by scene ([s2](s2.md) "Episode 201"): a new game starts from the save file creator's Start Now (`exampleGameSave39`'s S1 choices) or a numbered outcome (`--choices=<nn>`), the recap's `PersistentLogic_SetGameLogic` sets the S1 logic from the slot's log, and scenes follow each other by swaps in one Lua state.
- Ep202 has a logic slice and is being brought up headless the same way ([s2](s2.md) "Episode 202"); its new game takes Ep201's choices from `generatedLog201A` or `B`, as Episode Select's randomize does for a skipped episode (`--choices=[<nn>|startnow][A|B]`).
- Ep203 has a whole slice and plays from a new game to the main menu with mouse and keyboard ([s2](s2.md) "Episode 203"); its new game takes Ep201's and Ep202's generated choices (`--choices=A` or `B`); scenes are checked against the exe from their debug starts with Ep202's keys set on both sides.
- Ep204 has a whole slice and plays from a new game to the main menu with mouse and keyboard on both generated sets ([s2](s2.md) "Episode 204"); its new game takes Ep201's to Ep203's generated choices; every scene is checked against the exe from its debug start with either set's Ep201–203 keys on both sides, and every branch-changing choice of its own with its other answers, the Romeo challenge to its end and the big choice's Fred-folk side.
- Ep205 has a whole slice and plays from a new game through the season's end (the stats page, the credits) to the main menu with mouse and keyboard ([s2](s2.md) "Episode 205"); its new game takes Ep201–Ep204's generated choices.

## How to check it

- `dart run tool/episode_check.dart <n> --slice=<live slice>` from `packages/mcsm_game`, under the heavy lock; Broken must stay empty.
- The corpus gate covers new games of every episode ([testing](testing.md)).
- A real-time new game: `play.sh --slice=$MCSM_DATA/converted/s1/slices/ep10<n> --start=episode --choices=A --background=on --saves=off`, one player at a time.

## Open items

- Routes past the free walks are recorded by the corpus, not written by hand; the hand-written routes stop at Ep103's Wool World.
- Ep108 Snowy Village Palace, `cs_Enter_9` 0.5 s (the debug start at 1/30 s): Jesse's right arm and `skM1_jesse_armorEllie` pauldron do not look as in GameApp.exe's frame (`$MCSM_DATA/evidence/s1open/sbs/e108_palace_pauldron.png`).
  The skinning is not the cause: an apitrace of the exe's frame gives the pauldron's palette (`arm_L`, `arm_R`) and the arms' (`elbow_R`, `arm_R`, the wrist and hand joints) equal to the port's joint matrices (world × the rest pose's inverse bind) within 1e-3, and the pauldron draws where the exe's does (x 102–585, y 206–706 of 1280 × 720 in both); the box in front of it in the port's frame is the arm sleeve, which the exe's frame does not show there (`$MCSM_DATA/evidence/s1open/palace/`).
  Two exe runs of the same debug start drew different sets of Jesse's meshes (six 64-vertex, 36-triangle draws in one, eight 68-vertex ones in the other), so the exe's Jesse (male or female, or the armour variant) follows the oracle's state; next: pin the player choice (`PlayerChoice_Set`) and the armour logic on both sides and compare the mesh visibility.
- Faithful snaps and pops are listed as quirks; the smooth-transitions mod would ease them ([goals](../memory/goals.md)).
