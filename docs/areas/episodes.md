# Episodes: S1's eight episodes in the port

## What it is

Every S1 episode is sliced whole, boots on S1's own Lua and plays from a new game (choice sets A and B) to its end; Ep108 plays on through the credits and World Chicken Zombie into the main menu.
Each episode reads the previous episodes' choices from the save store's event log or from the shipped `generatedLog10<n>A/B` logs.
This page holds the live table and the per-episode facts that are not format facts; how a new episode is brought up is the episode check ([testing](testing.md)).

## Code

- Slicing: `mcsm slice s1 --episode=Minecraft10<n> --views` ([pipeline](pipeline.md)); the episodes are `$MCSM_DATA/converted/game/ep10<n>` and `adv_forestTreehouse` (single-scene tests and D1), each over the season `game/s1`; a new slice goes in with `mcsm game take` ([pipeline](pipeline.md) "The game folder").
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
- An episode ends in the end-of-episode menu, then the game's main menu, which opens Episode Select when `Menu_EndEpisode` set the session property Menu to `play`. In a run of the player's main menu, that end starts the next episode of its season in the same slot, with the season's data from the slot's own log; the player's live autopilot (`--autopilot=on`) clicks through the end (S1's offline stats popup, S2's stats Continue once the credits end).
- Each episode's end from the episode select (`--menu-press=episodes,<ep>,debug:<script>[:<n>]`, the shipped debug menu's end buttons, a fresh store, autopilot on; Linux release on the workstation's RTX, 2026-11-30, `/mnt/storagelinux/mcsm/agents/u6g2/logs/e2-*`): Ep101, 102, 103, 106, 202, 203 and 204 end within a second of the probe's time and start the next episode. Ep104 (an inventory interaction, 185 s), Ep105 (an untimed choice, 206 s), Ep107 and Ep108 (a walk, 83 s and 62 s), Ep201 (Jesse dies in the Prismarine fight, 81 s; the probe needed god mode) and Ep205 (a peek and walk, 378 s; the probe needed fast-forward) stop where the autopilot, which answers only QTEs and struggles, leaves the game waiting for a person. A New Game or Continue from the menu stops at Ep101's first treehouse walk the same way.
- `--choices=random|A|B|save` and the launcher's New game buttons pick the shipped logs or the save slot's own; keys are read case-blind (Ep103's logs ship lower-case).

### Per-episode notes

- **Ep101:** a new game runs TheEnd's 114 s exchange into the treehouse; the treehouse slice ends at `SceneOpen(adv_forestStage)` when used alone; voice lines trimmed by their contribution curve and the six blockless crafting lines in `cs_tunnelPassage_34` are silent in the exe too.
- **Ep102:** a dialog binds its chores in every scene that plays it; `Rotate Host Node` look-at is built; footage of NetherTransition shows the Olivia branch, while the owner plays the Axel branch, so exe frames are the reference there.
- **Ep103:** Wool World's fog is the exe's when the scene is reached the player's way (the debug start's haze comes from the paused ladder chore).
- **Ep105:** the TownDestroyed crowd's idles come from bulk-idle chores; the lava-lever puzzle needs a hint for the probe; the throne room's lightning flashes at random phases in both games.
- **Ep106:** `generatedLog105A`'s epage stores its default section compressed; Parallel dialog nodes and float-less particles (samples decoded from the maps) first appear here; the opening credits are single-sided world text placed by the free-run chores.
- **Ep107:** the only S1 class no database names lives in `portalNetwork_16`, which the exe can't load, so its exchange plays the empty generated chore; it is the first episode whose timed beats kill Jesse on the default path; PAMA's faces are chore texture values.
- **Ep108:** the end of the season unlocks achievement_50, shows the offline popup (online the exe shows the stats cube), rolls the closing credits with `mus_noMoreCreeperslinear`, loads WorldChickenZombie (picked by Ep101's choice), then the main menu with the TownFair key art.
  Male Jesse's meshes and chores follow the launch's `JesseMale` set order in GameApp.exe, so the palace's `cs_Enter_9` shows his sleeve under Ellie's pauldron in some launches only ([Q-ep108-jesse-variant-per-launch](../quirks/Q-ep108-jesse-variant-per-launch.md)).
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
- A real-time new game: `prismarine run --app=apps/mcsm_player -- --slice=$MCSM_DATA/converted/game/ep10<n> --start=episode --choices=A --background=on --saves=off`, one player at a time.

## Open items

- Ep108's shipped debug button command `LogicSet('Act', 3), AgentSetProperty(...)` is a Lua syntax error (a comma for a semicolon), in the player and in the probe alike. The S1 Ep108 to S2 Ep201 hand-over was not run (Ep108's end stops at a walk).
- Routes past the free walks are recorded by the corpus, not written by hand; the hand-written routes stop at Ep103's Wool World.
- Faithful snaps and pops are listed as quirks; the smooth-transitions mod would ease them ([goals](../memory/goals.md)).
