# S2c: the treasure room's playback to the first choice

Status: implemented to its full acceptance (every kind of the event log on the exe's frames) in two rounds, the second planned under "The rest" below; facts in [s2/bindings](../../formats/s2/bindings.md), [s2/chores](../../formats/s2/chores.md) and [s2/lua](../../formats/s2/lua.md), behaviour in [s2](../../areas/s2.md).
Part of the roadmap's S2c row ([roadmap](2026-11-02-s2-roadmap-proposal.md)), after the Lua profile ([design](2026-11-03-s2c-lua-profile-design.md)).

## Goal

The treasure room plays headless on S2's own Lua from the debug menu's "Treasure Room Intro" to the first timed choice ("Anything for a good story." / "Better to be truthful." / "It's your call, Lukas." / "..."), and its event log (chores, lines, sounds) equals the S2 oracle's, in order and to the frame; a choice clicked there continues the branch.

## Where it stood

The boot stopped at the first engine names the slice's empty `engine_api.json` left undefined, so no scene opened.

## Design

1. **Engine names.** The slicer scans Minecraft2.exe's registration stubs (the x64 tail-call pattern) as it scans GameApp.exe's, so every one of the 1,425 names exists in the slice; unbound ones stay stubs that log their first call. No addresses in code: the pattern is the exe's own shape.
2. **Bindings.** S2-only files beside `api/season2.dart`: `season2_boot.dart` (the localization registry from `project_localization.prop`, resource-set reconfiguration and listing, the quality queries) and `season2_scenes.dart` (scene options and agent priorities, the scene camera, running, free walk, property import), each traced in the exe and checked against its answers in the oracle.
3. **Scenes.** The slice is cut with `--add-scenes` for the UI and logic scenes S2's Lua adds on the path (traced from the oracle's scene events): logic, ui_overlay, ui_dialog, ui_inventory, ui_subtitle, ui_reticle, ui_fryingPan, audio, ui_quicktimeEvent, ui_notification.
4. **Jesse.** The menu's new-game Player Choice comes from `GameSeason` (S1 4, S2 7), so S2's `PlayerChoice_Set` keeps the male sets and `OnSetPlayer` applies the male mesh and textures.
5. **Engine rules.** `ChoreEngine.minecraft2` (set from `GameSeason`) carries what Minecraft2.exe's playback does differently: controller time in float, and a chore sound's block gated by its resource's contribution in the audio bridge. S1 keeps its paths; the flag costs one test per controller update.
6. **Style idles.** S2's guides are `<guide>-IDLES.prop` sets, and chores carry `StyleIdleTransitionsRes` resources that start mood idles ahead of their keys; the session's Style resolves both for S2 and drives the cross-fade from the resource's curves.
7. **Comparison.** `tool/debug_run.dart` runs the debug start headless with the audio bridge, clicks a choice as the harness does and records a route; `tool/oracle_events.dart` compares the harness's event log with the session's from the intro chore's start.

## Rulings

- The reference run drops the next location's background add (`SceneAddWithOptions` of adv_beaconTown.scene, wrapped in the exe's Lua to do nothing), as the slice drops a scene it lacks: that scene loads asynchronously over about ten frames on the wall clock, and the slice ends where it would open.
- The reference runs at the port's frame time, 1/30 s rounded to float (0.033333335), so float controller times are the same on both sides.
- The harness's lines are subtitles; the session's line events with no text make no subtitle and are left out, and voices are compared as their own kind (`Langs/Character 2D` starts against the bridge's voice starts).
- Chore ends and sound stops are reported but left out of the verdict: the harness sees a chore end only from a Stop or Kill and an FMOD stop only when a channel had 0.5 s or more left.
- `PlatformGetGPUQuality` and `PlatformGetGPUMemoryQuality` answer the oracle card's 4 and 4 for every player, as `PlatformGetGPUMemory`'s fixed card does.
- `ChoreGoToPauseAndKill` (DialogChoices' CrowdPlay icons, whose chores never play offline) stays a stub.

## Verification

- `oracle_events.dart` on the reference (`$MCSM_DATA/evidence/s2c2/oracle/ref`) and `debug_run.dart --choose=1`: chore starts, subtitles and voices equal to the frame through the choice and 9 s after it; chore sounds equal; the rest of the sounds are in "Open".
- `test/s2_treasure_data_test.dart` replays the recorded route and checks the same against the stored reference.
- S1: the package suites, the corpus gate and the D1 reference unchanged.

## The rest: S2's sound frame order, line ends, stubs, snapshots

The first round left sounds outside chores, two line ends, three stubs and S2's snapshot state.
The plan, in order, each step traced in Minecraft2.exe and checked on the S2 oracle before it lands:

1. **Where the exe asks for sounds.** Trace the frame and the sound system's frame (where it runs against the controllers, the scripts, the chore values and the Periodics), the audio thread's message queue and its channel states, and the module play lists; give the harness a `probe` command (main-thread function hooks) and the thread and in-frame time of each FMOD call, so the oracle shows which frame asks for each start. Facts in [s2/sound-frame](../../formats/s2/sound-frame.md).
2. **The bridge on S2's terms** (`ChoreEngine.minecraft2`): commands from what the frame's later steps ask for (module properties, Lua's plays, footsteps) go out at the next frame; event emitters take turns in the play list; S2's Footsteps2 reads the last frame's pose; the music fade-out ends a frame later and its fade-in starts a frame later.
3. **The intro chore's end**: the poses at the cut, from the oracle's heel heights and frames there.
4. **The line ends at the choice's cut**: the Subtitle's teardown on its controller's end callbacks.
5. **Stubs on the path**: CancelChoices (the instance's choices cleared), ChoreGoToPauseAndKill, SoundGetGuidFromProperty with SoundPlayEventByGuid.
6. **The audio bridge's values**: the harness logs the exe's volumes, parameters, 3D attributes and listener; the bridge's values are compared on the same frames (`research/2026-11-03/s2c3/compare_values.py`), then the mix through the 1.09 render oracle.
7. **Snapshots**: codecs for the style transitions, scene priorities, running, free walk and the bridge's S2 state, written only on S2; a test restores the treasure room mid-scene and plays on to the same log.
8. **Acceptance**: `oracle_events.dart` with every kind in the verdict, sound starts included; the data test checks them; the reference refreshed.

### Rulings of the rest

- The oracle's FMOD starts are on the audio thread inside the frame whose sound frame asked for them, in the whole run, so the frame a start lands on is structural, not a race; where the exe's banks or sample loads would add a frame, the treasure room's runs show none, and the port models none.
- The exe's music volume messages repeat an unchanged 0 while a track's fade-in waits; the bridge sends a volume only when it changes, which the mix does not hear.
- The footsteps at the intro chore's cut stay a named difference: they follow from the draw's lazy skeleton update by visibility, which waits for S2d (areas/s2.md, "Open items").
- A parameter named exactly like a module key stays out on S2 only; S1's wider rule (any name ending in the key) is left as it is until S1 is checked against it.

## Open

- Sounds outside chores: footsteps start two frames after the port's, music and Lua-played UI sounds one frame after, the music's fade-out one frame longer; the scene's first music, ambience and mix events start one per frame in the exe, a frame earlier or later from run to run (sample loads). S2's sound frame order needs tracing (S2e).
- At the choice the exe plays Axel's footsteps eight frames later than the port and none for Jesse: the poses at the intro chore's end differ.
- CancelChoices' message, the rest of S2's dialog UI past the first choice, QTEs, and S2 snapshot codecs for the new style and scene state.
