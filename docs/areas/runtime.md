# Runtime: the game's logic on our engine

## What it is

The runtime plays a slice as GameApp.exe does: the game's own Lua and dialogs drive our implementation of the Telltale
engine API, chores and the property store.
It is pure Dart and runs headless (tools, tests, the corpus) or inside the player, where it runs on its own isolate.
The frame order, bindings and rules are traced from the exe; the facts are in `docs/formats/`
([engine-api/](../formats/telltale/engine-api/frame.md), [lua-runtime](../formats/telltale/lua-runtime.md),
[dialog-runtime](../formats/telltale/dialog-runtime.md), [chore](../formats/telltale/chore.md)).

## Code

- `prismarine_lua` (prismarine, its `docs/areas/lua.md`) — the Lua 5.2.3 VM, its libraries, the chunk codec and the
  snapshot codecs, configured per VM; `prismarine_lua_native` compiles text with stock Lua 5.2.3's compiler, whose
  float32 build has the exe's number configuration.
- `packages/mcsm_lua` — the exes' Lua as configurations of `prismarine_lua`: the profiles `LuaProfile.stock`, `gameApp`
  (S1, the float32 mode) and `minecraft2` (S2, the float32Single mode), the old MSVC CRT and the UCRT
  (`crt_msvc.dart`, `crt_ucrt.dart`), the engine's library patches (`engine_patches.dart`), the x64 math library
  (`lib/math_x64.dart`), the exe chunk layout and the profile tests, with the native-compiler ones in `test/native/`.
- `packages/mcsm_math/lib/ucrt.dart` — Minecraft2.exe's UCRT float functions (`sinf`, `acosf`, `powf`, ...)
  reimplemented from the exe, FMA3 paths included.
- `packages/mcsm_flow` — the flow model (one JSON file per dlog, S1's 16 node kinds and S2's `cancelChoices` and
  `storyBoard`) and `DlgManager`, the dialog executor; the node kinds are in `exec/nodes/` (StoryBoard runs as Marker;
  CancelChoices cancels its instance's choices, see [s2/dialog](../formats/s2/dialog.md)).
- `packages/mcsm_chore` — `ChoreEngine`: chore playback, mixers, nested chores, look-at solving, skeleton pose values,
  texture values, events; `lib/src/` holds `model/` (chore data, curves, symbols), `clip/` (clips, poses, mirroring,
  `clip_retarget.dart`), `mix/` (the mixers, Location Info, look-at, walk paths), `engine/` (the engine, chore
  instances, controllers), `slice/` (the slice index, snapshot codecs) and `testing/`.
- `packages/mcsm_runtime` — `Runtime` over the chore engine: scheduler, `PropertyView`s and the property store,
  `AgentWorld` (world model), `CameraDirector`, `IdleManager`, the event log; `lib/src/` holds `props/`, `world/`,
  `core/` and `d1/`; `d1.dart` is the old D1 driver, kept as a test harness.
- `packages/mcsm_game` — `GameSession`, the exe's frame over everything above; `lib/src/` holds `session/` (the
  session, its wiring, boot, frame, chores, agents, prefs, resources, snapshot state and Lua context and its state
  objects `SessionInput`, `SessionDisplay`, `RenderGate` and `SessionResources`), `api/` (engine bindings by area),
  `lua/`, `input/` (input maps and dispatch, input scripts, pads, the autopilot), `walk/` (walk boxes, the walk
  animator, path movers, nav cams, triggers, footsteps), `scenes/` (scenes, resource sets, the preloader, audio scenes,
  boot, `GameSeason`, dialogs), `ui/` (overlay, subtitles, Text2, styles, the render area), `look/` (the frame source
  and runtime particles the renderer reads), `enlighten/` (S2's per-frame GI inputs, [s2](s2.md)), `ext/` (the
  extension points), `persist/` (snapshots, recordings, the user store, the event log), `sim/` (the frame extractor and
  the replica view), `space/` (the space of a session's scene) and `util/`.
- `packages/lectern_mod` — the interface for mods that are programs of their own. `space.dart` has the space of a scene
  with its questions ("Space" below), `camera.dart` the camera behind a character and the walk boxes as numbers. This
  code runs in the mod.
- `packages/mcsm_space` — the cut of a scene into its space: the reads of converted meshes (`mesh_parts.dart`), the
  cutter, the light maps and the files.
- `mods/ui/packages/mcsm_ui_mod` — the UI mod's part of the game, an extension of `mcsm_game`: PrismUI
  (`prism_ui.dart`), its state and model (`prism_ui_state.dart`), the bindings (`ui_agent_binding.dart`,
  `ui_place.dart`, `ui_scene_mirror.dart`), the chore sounds (`ui_chore_sounds.dart`), the extension and its view
  (`ui_extension.dart`), its tests and the tools `ui_trace.dart` and `ui_scenes.dart`. The screens that draw the model
  are in `mods/ui/packages/mcsm_ui_mod_screens` ([player](player.md) "The UI layer").
- `prismarine_snap` (prismarine) — the identity-keeping object-graph writer and reader that snapshots use.
- `prismarine_replay` (prismarine, its `docs/areas/replay.md`) — the route recorder and reader with the hash chain, the
  snapshot files, schedule and pruning, the snapshot tail, the shadow loop and process and the corpus runner; mcsm
  registers its formats (`mcsmRoute` 1, `mcsm.snapshot/1`) and its game (`GameReplay`, `GameReplaySim` in
  `persist/snapshot_shadow.dart`).

## How it works

### Lua

- `gameApp` adds the exe's patches: non-raising `error`, no-op `print`, the engine `require` searcher,
  `table.getn/find/contains`, `math.mod`, xorshift `math.random` on the engine generator, the static MSVC CRT's number
  text, x87 `%` and `tonumber`.
- `minecraft2` has the same patches on the x64 build: a 64-bit `lua_Integer`, float `%`, `^`, `tonumber` and math
  library (the UCRT's float functions), NaN operands passed on, the UCRT's number text and `gmtime`. A probe of about
  95,000 cases matches the exe line for line ([s2/lua](../formats/s2/lua.md)).
- Text chunks (Script nodes, visibility conditions, `DoString`, edited `.lua` files) need a VM built with `compiler:
  const NativeLuaCompiler(mode: LuaNumberMode.float32)`; pure-Dart contexts still run bytecode.
- The engine API is natives on `LuaThread` in C-API style; script threads are `vm.newThread(fn)` plus `resume`.
- The reference oracle is PUC-Rio 5.2.3 built with the exe's number configuration into `$MCSM_DATA/tools/lua52f/`.
- `time()` is the route's seed plus the game clock's whole seconds; seed 0 is refused, as it sticks the engine
  generator at zero, a state the exe does not reach ([lua-runtime](../formats/telltale/lua-runtime.md) "The all-zero
  state").
- The exe draws random idle phases and particle spawns from a never-seeded second generator
  ([lua-runtime](../formats/telltale/lua-runtime.md) "The engine's second generator"); the port draws them from its
  own and idle phases differ from the exe by design. Frame comparisons align them first ([oracle](oracle.md)).
- A Lua object's id (`LuaObject.id`, one counter per isolate, saved in snapshots) stands in for its address in table
  hashes and `pairs` over object-keyed tables follows the order of the objects' making. Lua that the host runs and a
  replay does not (the player's live autopilot) restores the counter after it and makes no lasting object (no agent
  table); Lua the session itself loads (god mode's functions) does so in replays too.

### Dialogs

- A frame of `DlgManager` is a choice pass, then the step loop (at most 25 steps), then deferred stops; jumps,
  conditionals, choices, rules, visibility and callbacks follow the trace.
- Sequence, Parallel, Exit and Chore nodes are implemented; a chore-less exchange with lines plays the exe's empty
  generated chore for two frames.
- A choice whose link reaches no visible registrable node is not registered (Evaluation A).

### Chores and properties

- Chores instance per chore agent; nested chores per (agent, resource) with remap or `default`; master cuts play;
  voice lines run at priority 10000.
- A clip that ends within a millisecond of the start of the agent's next clip counts until that one has its whole weight
  (`model/clip_seams.dart`), as a step of 1/60 s would meet the seam between them
  ([quirk](../quirks/Q-anim-blocking-gap-pops.md)).
- The mods of the player can change keys of a chore ([guide](../modding.md) "Chores"). `applyChoreChanges`
  (`model/chore_changes.dart`) applies them to the parsed chore and to the chores that it embeds, before the seams close.
  A change that does not fit is left out with a line in the session's log. A run without the player's mods has none, and
  nothing after a chore's load looks at them.
- The mod Original Game Fixes (`mods/fixes`) comes with Lectern and corrects places at which the shipped data has a
  character or a prop in a wrong spot. Each record of its `chores.yml` belongs to a page of
  [quirks](../quirks/README.md). `SliceIndex.fixes` says whether the mod applies to a session. These rules in the engine
  ask for it, for slips that many chores have. They leave the chores alone whose clock a box sets to the player's place,
  by which the walking cameras follow him:
  - `holdPlacesToCuts` (`model/chore_fixes.dart`) sets a character's jump that is up to 0.1 s beside a camera cut on the
    cut, 1,302 of them in 688 chores of S1 and 687 in 395 of S2.
  - `holdPlacesOverGaps` lets the last thing that places an agent count until the next one does, over gaps of up to
    0.3 s. Most gaps last 0.1 ms, and a frame of the port that meets one shows the agent at its place before the chore.
  - `holdLensesToCuts` does the same for the switches of a camera's lens, blur and focus, 400 in 294 chores of S1 and
    306 in 183 of S2.
  - `switchAtOnce` lets a clip, a cut or a place whose weight falls to 0 within 1 ms count in full until then. A place
    also starts at once. It makes a step of a clip's clock that starts the next cycle within 1 ms too. A frame between
    two such keys shows the view from the origin, an agent between two places or a pose from the middle of the cycle.
    2,532 chores of S2 have such keys.
  - `settleAtCuts` (`chore_fixes_cuts.dart`) runs with the option Quick Cuts alone. It sets every switch of a clip, a
    place, a light or a property up to 0.1 s after a cut just after the cut, in 320 to 570 cuts of each episode. A
    clip's clock that leaps within a frame after a cut counts too, in 18 chores. Sounds, the interface and a clip's
    next cycle stay. So does the end of a clip that moves its agent and leaves it where it stands then, as Lukas would
    run 0.8 m less far in Ep107 (`redEyedDude_11`). A way that starts at such a key keeps its time. A shot that goes
    on under the next one for a while, as in the master of Ep106's `Enter_1`, ends with the cut. Later than 0.1 s
    after a cut each chore is the same as without the option, but for the slope of a fade
    (`quick_cuts_data_test.dart`). The [player](player.md) "Quick cuts" has the rest of the option.
  - `dropFlashes` takes out times of up to 10 ms for which an agent or a mesh shows or hides, in 44 chores of S1 and 17
    of S2.
  - The Mover puts an agent that a chore fades in more than 3 m away there at once (`_glides` in
    `world_movers.dart`). A fade out keeps its own way. A clip without a place of its own has the origin as its place,
    so it pulls nobody there from more than 3 m away. Cameras keep their fades, with which a walking camera blends the
    places that it follows the player from.
  - `giveLinesTheirRecordings` (`model/line_fixes.dart`) gives a voice line the time of its recording when the game would
    cut more than 0.5 s of it off and the chore was timed for all of a shorter one. These are 160 lines, most of them of
    the male Jesse in S1 and of the Admin in Ep202, whose effect rings out 0.6 s later. The lips, the subtitle and the
    voice go on together. The line fades out up to 0.8 s into the next one of another speaker and ends as the next one of
    its own speaker begins.
  - The audio bridge lets the sounds of a chore play out or fade as the chore ends, and it fades the music that a part of
    the episode leaves behind ([audio](audio.md) "The bridge").
  - `SessionFlowHost.playExchange` plays the chore that the exe cannot load once the slice has it, Ep107's shot of the
    portal network ([pipeline](pipeline.md) "Restored files"). A recording or a snapshot with the shot needs the
    restored files where it is replayed.
  - An emitter on a bone draws with the bone's place of 1/30 s ago (`BoneTrail` in `look/bone_trail.dart`), and the trail
    of an enchanted weapon is as long at every frame rate. The game takes the place of the frame before.
  - An eye or face layer whose chore drives no agent drives its owner when it is one of the crowds of Ep205 or of the
    colossi (`runtime_base_layers.dart`). The look-at targets of such a chore stay without an agent, as their places
    would move the owner.
  The mod's Lua corrects what no key of a chore does. `s2/scripts/RivalTown.lua` keeps the ground under Jesse open and
  puts him on it as his free walk starts.
- The Lua of Original Game Fixes for the controls, the interface and single scenes has its tests in
  `fixes_controls_test.dart`, `fixes_screens_test.dart` and `fixes_scenes_test.dart`:
  - `lines.lua` lets the lines end that are spoken as the player answers. A line of that dialog that begins after
    that has no voice and no subtitle, as the answer comes in its place (`Mod.QuietLine`). `choose.lua` holds the
    answer back until then. A noise without words holds no answer. Nothing waits for "...", after which the others
    talk on, and for an answer that interrupts. A question of a script, such as `Subtitle_GetCurrentID`, never is
    such a sign, as the dialog log asks it in each frame. The tests are `fixes_lines_test.dart` and
    `fixes_lines_data_test.dart`.
  - The files wrap commands and events of the game alone. A test in `mods_guard_test.dart` finds a wrapped question, such as
    a function with `Get` or `Is` in its name.
  - `climb.lua` stops the free walk while a path of a chore, such as a climb, has the player.
  - `path.lua` lets a held direction lead along such a path until its end, also through a turn of the camera.
  - `prompts.lua` keeps a prompt that has its place in the scene inside the frame. `verbs.lua` does the same for the
    verbs that the reticle opens at an object. Both run after the callbacks of `EnginePostUpdate`, as these move the
    camera.
  - `device.lua` and `struggle.lua` change the prompt of a quick time event and the button and meter of a struggle as the
    player goes over to another input device.
  - `s1/scripts/LabMesaUnderground.lua` lets the player point at the last cauldron of Ep107 in place of a key.
  - `reticle_s1.lua` lights one verb at a time. `reticle_s2.lua` lights a single verb from the start and takes the box of
    a name away with the name.
  - `Inventory.lua`, `Crafting.lua` and `Build.lua` in `s2/scripts` show a new item again after a scene cut its time
    short, give the items of the crafting table sizes that fit and let the free build's Exit button answer the pointer.
    `Build.lua` also hides the blocks that a reload makes under a hidden build.
  - `Minecraft2Trigger.lua` in `s2/scripts` turns a pan camera to Jesse on each visit to its area.
  - `EllieCourtyard.lua` in `s1/scripts` and `UnderneathRomeoChallenge.lua` in `s2/scripts` correct one scene each.
  - `mouths.yml` gives 133 voice lines without lip sync the shapes of a mouth ([modding](../modding.md) "Mouths").
    `SliceIndex` makes the clip of such a line from it (`mouth_clips.dart`).
  - `BadlandsTownExcavated.lua` in `s1/scripts` mutes the headset's music in the views of Harper's lab. It knows them by
    the camera's distance to the emitter. A save gets the volume of the scene.
- What these two mods add to a function or a callback of the game goes through `guard.lua`, a copy in each. An error in it
  goes to the log and the Mods page and does not end the game's thread. `mods_guard_test.dart` runs each of their scripts
  with every function of the game failing. A guarded function cannot wait for a frame, as Lua cannot leave the `pcall`
  in the middle. The `extras_*_data_test.dart` files in the UI mod's package, which runs the Lua of the mods, play the
  options of Story Mode Extras in their scenes and fail on every script error.
- The mod Story Mode Extras (`mods/extras`) also comes with Lectern and is off until the player turns it on. It adds things
  at places where the games have no mistake. Each one has a switch in `options.yml`, which its Lua reads with
  `Mod.Option` as it acts, and its test in `extras_mod_test.dart`:
  - `peek.lua` plays the looks round a corner at twice their speed.
  - `effects.lua` gives the effect groups of a scene new values, for `BeaconTownOutskirts.lua` (the charged creepers,
    which are in no other scene). The bursts of the spider creepers in Ep203's maze do not take such values in the
    player. Their agents own the bursts, and the scene hides these agents a hundredth of a second after it turns the
    bursts on, which is the likely reason [INF].
  - `maze_explosion.lua` adds to the hole that the spider creepers blow into the wall of Ep203's maze. Stones and a
    trickle of small bits are copies of a block of cobblestone, as in `chips.lua`. The dust is two emitters of the
    game's props. They take the dim light of the maze, so their colour is strong.
  - `s2/scripts/BeaconTownTwisted.lua` lets Jesse look into the camera at the end of the last talk in Ep205. The model is
    "Bye everyone." in the other ending (`env_beaconTownTwisted_return_cs_finalChoice_14`), where the head stays 20
    degrees beside the camera and the drawn pupils are 20 mm to its side, one for each degree. The eyes of Season Two
    follow `obj_lookAtJesseEyes` alone (`jesse_lookAt_eyes.chore`), and nothing turns the head there. The mood puts that
    agent onto its parent in each frame, and the look is solved before the scripts have their turn. The script gives it
    a parent of our own and moves that one.
  - The face in that look has no clip for the whole of it, as such a clip moves all parts at once. Each part has a clip
    of the game with keys of its own in the script: the turn, the tilt and the dip of the head, the breath, the brows, a
    blink, the smile and the wink, which `ep205/borrow.yml` brings from Ep202. The clips are above the priority of the
    scene, 9900. The smile is the last clip but one, as it brings a mouth and a shape for both brows. The mouths of
    Jesse are rigid meshes that take turns, and every one with raised corners is open. A smile of our own from the
    closed line with raised corners looked creepy. The test in `extras_scenes_data_test.dart` measures the drawn joints:
    no two parts begin together, and the lids stay open but for the blink and the wink.
  - `s2/scripts/WonderlandSpire.lua` makes the gauntlet glow while Jesse mines in Ep202's spire. The glow is the
    material's `Emissive Intensity`, as in Ep201, with a light of our own beside it. The struggle there moves Jesse to
    another block in each frame, and its scene goes back when the meter sinks. A pulse stands for 0.65 s of that scene,
    which is about eight blocks, and two pulses are at least 0.45 s apart.
  - `s2/scripts/UnderneathXaraTown.lua` gives Jesse and Petra a pickaxe each while they take the pile of stone apart in
    Ep204. The kind is that of the golem fight before. The movement is the one with which Jesse mines in Ep202's spire
    (`skM1_action_building`), and the place in the hand comes from there too.
  - `two_sides.lua` lets the player look at the two places that a question of Season One is about. A script of the
    place gives the chore that plays as the question opens and a shot for each side. The script moves the camera of
    the scene after the chores of each frame, and leaves it alone while nobody looks. It ends when the question has no
    choices any more, as the question of Ep103 waits on after its chore. A shot from inside a thing gives the corners
    at which that thing ends, and the near plane of the camera is behind them on the whole way. The shots of Ep103 are
    from inside the stair, 5.5 m before the two, as the whole armor is to be in the frame above the buttons without a
    wide view. The way there passes Jesse at a metre, whom the plane leaves out too. At the start of the way the
    lowest step is as far away as the faces of the two. The plane stays before their heads there, and a strip of the
    step shows at the lower edge for a tenth of a second. The arrows (`ui_peek`) and the keys (`Peek.imap`) are those
    of the game's peeks, which nothing else uses during a question. A place also says which answer belongs to which
    side. With a mouse the interface draws the second of two answers on the left (`look_places.dart`).
    `Choices_DrawFirstLeft` of the UI mod's `GameDialog.lua` turns that round for the armor, whose first answer is the
    one on the left. Only the drawn places and the pointer's map change. The buttons of the game keep their answers,
    so a recorded click gives the same answer with and without the option. On a pad the letter of a button is its
    answer and stays where it is. Season One has no keys for its answers. A shot can also be a cut, for a waiting shot
    from between the two whom the question is about. The places are the quarrel in the map room of Ep102
    (`s1/scripts/TempleHub.lua`), the armor of Ep103 (`SorenValley.lua`), the two leaders of Ep105 (`NewWorld.lua`)
    and the parlor of Ep106 (`CreepyMansionGraveyard.lua`). The quarrel in the shelter of Ep101 is no place for it, as
    the shelter stands where the player built it. The game has one such chooser of its own in Season One, the map at
    the end of Ep101 (`env_templeHubInterior`, `mapInitial`, `mapEllie` and `mapMagnus`).
  - `obvious.lua` keeps the lines quiet in which Jesse only says what the player does or has just done.
    `obvious_lines.lua` lists 46 of them in 40 scenes of 10 episodes, by the number of their text. The number is a text
    there too, as the Lua of the game keeps seven digits of a number and would silence the lines beside it. A line that
    is the only answer to a look stays, as the click would do nothing without it. So do hints, jokes and the lines of a
    place of which one does not fit the list. The script asks for the lines of a scene as a dialog starts it
    (`Mod.Lines`) and quiets them before its first moment. They have no voice, no subtitle and no moves of the mouth,
    and the Dialog Log and `lines.lua` never hear of them. The scene plays on where it shows something else. Where it
    does not, it ends at the second that the list gives, and the dialog takes its next step. The script kills it there
    and does not move it to its end, as one frame with its last pose would show. The mood of the face can be another
    one until the next line then.
  - `falling_blocks.lua` lets blocks break loose where a scene takes the large pieces of a thing away. It serves the
    hits of the Colossus on Beacon Town in Ep202 (`s2/scripts/BeaconTownDamaged.lua`): the gate, Stampy's house, the
    bridge, the house over the mine and Reuben's memorial. Each has its blocks in a file of its own in `beacon_town/`,
    22 to 47 of them, from the materials of its pieces. The data give each block its start, its place at rest, a
    delay, a speed and a number of quarter turns, and the whole way follows from these: a flight and two bounces, each
    on an edge, and a rest on a face. It uses no random numbers and no walk boxes. The blocks are made hidden as the
    scene of the hit starts, and those of a piece show in the frame in which it vanishes. A missed prompt that breaks
    the pieces later has the blocks later too. The ways were chosen against the meshes of the town, the cameras, the
    people and the horse in all scenes up to the end, and each other. A block that lies where a foot of the Colossus
    stands is gone. The blocks of the gate go as the fight begins, those of the mine as the game shows the house whole
    again. At most 99 are there at once, each with one draw in each pass. No other hit of the fight shows its ground:
    Stacy's house and the arrow towers break in shots that look up, and the treehouse is gone at a cut.
  - `s1/scripts/SnowyVillage.lua` lays boxes with the farmland of Ep104 into the plot of wheat in Ep108. Their tops are
    5 mm above the dirt, as the ground of the village is one mesh.
  - `s1/scripts/LabMesaInterior.lua` plays three sounds of the bank of Ep107 that no scene of the game uses, as the stand
    of the headset starts and as its lamps go on. `torch_line.lua` beside it lights the purple line of the same lab
    part by part, by the glow of each texture, on a copy of the line's agent, with a light that runs along.
  - `chips.lua` makes small copies of a block that breaks, which fall and are gone in less than a second. A copy has the
    texture of its block and the light of the place. The game's emitters of chips have neither, and Season 1 draws only
    those that a scene has from its start. The chips do not use the game's random numbers. The game has chips of its own
    in most scenes where Jesse breaks something. The gaps are the wall of Ride C, the window of the tower in Ep203's
    maze, a painting in Ep203, two bushes in Ep204, the potatoes of Ep104's swamp and the sand in the parlor of Ep106.
    For the two walls the script follows the blocks, as a struggle can run backwards. The others have a list of seconds
    in a `Dialog.lua` for each season.
  - `s2/scripts/BeaconTown.lua` adds the pickaxe and the sword to Beacon Town's inventory as items, and takes them away for
    the crafting table, the free build and an inventory with more than eight other items.
  - `s2/scripts/Build.lua` gives Fred's head in Ep204 a grid of nine by nine, and lowers the statue in Beacon Town to the
    ground without its pad. The blocks lie around the middle of the grid, so a load takes the size from the save. A save
    of the statue is the same as without the option, and the later scenes put it on their own pads.
  - `weak_spot.lua` puts a target on the red spot of Ep203's big ghast and lists it before the key in the prompt, for the
    mouse alone. Each prompt of a list counts.
  - `hearts.lua` shows the hearts of the fights in scenes where the game has none. It writes them into the transient
    properties of Jesse, which count above the game's own and are in no save. `s1/scripts/ArenaWalls.lua` keeps them in
    view between the respawn and the next fight of the walls battle, and a record of `chores.yml` between the defeat and
    the respawn. `s1/scripts/ArenaLavaRace.lua` gives the lava race ten of them. A race has about 30 prompts. Each one
    that fails costs a heart, the crevice and the two gladiators as well. The last one calls the game's `Death`, and the
    race goes on from its checkpoint with ten hearts. A fall into the lava is a death of the game and takes all of them.
    The scripts follow the dialog by the chores of its exchanges, as `DlgGetNodeName` gives no names in the shipped game.
  - `fake_death.lua` stops the scene of Jesse's defeat in the walls battle right before its end (`scenes.lua`) and
    shows the game's own screen of a lost game with `Death_ShowUI`. It does not call `Death`, whose callbacks change the
    help with later prompts. The click ends the pause of the scene and loads nothing. After 6 s without one the scene goes
    on alone. The option Longer Defeat stops the scene of the respawn pit in the same way for 2.5 s. An end pause of a
    controller would not hold the dialog, which goes on as the chore reaches its end. The tests of the hearts and of the
    defeat are in `extras_hearts_test.dart`.
  - `s1/scripts/WitherstormInterior.lua` makes an agent of `struggle.prop` and starts the game's own struggle with it for
    two shots of Reuben's sacrifice. It follows the time of the scene's chore, lowers the most that the meter can show in
    the last 0.8 s and ends the struggle as Reuben falls. The prompt stands higher than in other struggles and leaves
    room for a subtitle of two lines, as those of `path_prompts.lua` do. The test of the prompts is `extras_prompts_test.dart`.
  - `path_prompts.lua` adds three prompts each to the swim out of the sea temple and to the run through the cave, both in
    Ep201. They show over the walk with the game's own drawing, as the mode of a quick time event would take the held
    direction away. Without an answer Jesse stands for a moment at a place where the game lets the player stop. A player
    who holds the direction alone still arrives before the game's time is over, 2.6 s in the swim and 9 s in the run.
  - `golem.lua` gives the end of Ep203's maze, where Big Hank corners Jesse, prompts of the game's own quick time event.
    Each answer brings another direction until he strikes. The strike fails the last one, and the number of failures, by
    which the game makes prompts easier, stays as it was.
  - `s2/scripts/WonderlandRideB.lua` gives the button that starts the shooting gallery of Ep202 the mesh of the wooden
    one from Ep203, which `ep202/borrow.yml` lets the episode read. In a game folder without Ep203 `ResourceExists` does
    not know the mesh and the button stays of stone.
    The same script puts a dropper of the episode into the place of the hopper beside that button, with the hopper on
    top. Two new agents have the meshes. The hopper's own agent stays in its place without one, as the player clicks on
    it. The script moves the arrow after the chores of each frame, from the front of the dropper to the floor. The
    blocks are away while the camera stands beside them, in the second shot of both answers. A new agent has none of the
    baked light of the scene. The two are in light group 5, which no light of the ride has, with an ambient light of
    their own. A script cannot write the groups of a light, as they are a set of flags, and the write has no effect. A
    number in the light's transient set counts in its place.
- The Flowchart (`mods/flowchart`) and the Dialog Log (`mods/dialog_log`) also come with Lectern and are on until the
  player turns them off. Both run beside the game as player scripts and change nothing in it
  ([design](../superpowers/specs/2026-12-22-story-mods-design.md)):
  - The flowchart draws `Player.Story` over the chapters in its `story/ep<n>.lua`. `chart.lua` places the boxes and wires.
    `packages/mcsm_game/test/story_chapters_data_test.dart` checks the chapters against the save logs of the computer.
  - The log keeps the last 400 entries of each of the last eight playthroughs, with the numbers of the saves between
    them. As the game starts from an earlier save, the entries after that save go.
- The mod Free Combat (`mods/combat`) comes with Lectern too and is off until the player turns it on. It plays fights by
  Minecraft's rules, with free steps and a camera behind Jesse
  ([design](../superpowers/specs/2026-12-29-combat-design.md)). It knows the three fights in the street of Ep202, the
  spiders of Xara's town in Ep204, the first night in the wilderness of Ep101 and the horde before the fortress in Ep105:
  - `fights/rules.yml` has every value of the rules with its meaning, a season's or an episode's file only what it
    changes. A part that nothing reads gets a note in the log. Reload Mods reads the files again.
  - The Dart is a program of its own (`program/`). It is also in Lectern still, for an engine that starts no programs
    (`packages/mcsm_combat_mod`, "Mods as programs"). `Fight` moves Jesse, the enemies and the camera in each tick,
    from the input that a recording holds. Its chance comes from the seed of the session, and its state is in the
    snapshots. The scripts in `s2/scripts/` begin and end a fight with those of the game, which keep the health, the
    death, the weapon and the dialogs. The table `FreeCombat` is between the two.
  - The clips are the game's. A walking body plays the clip of a step on the legs, a swing on the trunk and a shield by
    directions (`BodyLayers`, `ShieldArm`), with parts of the chore engine that only this mod adds (`BodyClip`,
    `JointTurn` and `JointPose` in `engine_body.dart`). A swing turns the hips in its clip, so the trunk makes that turn
    while the legs walk.
  - The blade hits a body on its way between two frames (`MovingEdge`). A whole swing on the ground sweeps over all
    before Jesse. The ground, the walls and the ways of the enemies come from `mcsm_space` 45 ticks after the start,
    also on a slow computer, as a recording needs the same tick. Until then the game's walk boxes count.
  - `Director` gives the turns to attack. At most one, two or three enemies attack at once, by the difficulty, and one of
    them from outside the frame. The turns go to those before Jesse, who wait for a moment at most. The others pretend
    (`Pretence`): they circle, lean in, begin a blow and break it off, or let one hear their voices. They wait in rows on
    an arc (`Arc`), which goes around to the outer side of the fight's ground, so that a player who steps back comes to
    the middle again. A row has places only in the directions in which one can stand, else all whose places are behind
    an edge or in a trunk stand in a heap before it. A parry and a dodge in the last moment keep new blows away for the
    time `breath` of the difficulty.
    With the shield up the attackers are those whom it covers, as long as one is there. One from behind it comes only
    after two seconds, and lets its voice be heard first.
  - A blow can be read: its wind-up is as long as the difficulty says. `Foe.landsIn` has the seconds until it can land.
    `Foe.open` is for a parry, after which the enemy stands open for a time.
  - An enemy looks at its opponent in every state but in the blow itself, and its legs step in each direction. A body
    whose stand has one side ahead, as an archer's, has `side_ahead`: its hips keep near to that stand. The session moves
    the time of the mod's clips on as they fade out at the end (`letGo`), else they would stay on the body.
  - No body goes into another one (`Bodies`, the values `bodies`). After the steps of a frame each enemy goes out of
    Jesse and out of the friends, and each friend out of Jesse. The middles keep a least distance, and the boxes of
    the heads and of the trunks keep apart where the poses have them (`BodyShape`), as a zombie leans far ahead in a
    blow. The pose of a frame comes after its steps, so each box goes on by its last way. The arms keep off too, but
    for a blow, which counts as the hand touches (`Foe.handGap`). From the ground the hands get to the legs of
    somebody on one block, and nobody there gets to one on two blocks. Enemies in Jesse's way slide aside, and Jesse
    keeps a third of the speed. Jesse and the friends give way only to one that a wall holds, and never to one below
    their block or behind a block. `bodies_data_test.dart` measures the drawn boxes in the horde and in the street,
    and `bodies_blocks_data_test.dart` has the blocks.
  - A swing goes along the keys or the stick where these point away from the look (`Attack.choose`), and to the enemy
    that the player looks at when nobody stands there. `FightCamera` has the camera, and `Pull` turns it by a part of
    the way to the enemy of the swing. A look by hand ends the pull at once. The step of a swing stops at an edge of
    more than half a block (`Fight.dropsBy`), as the player chose to stand there. A walk and a dodge go over it.
  - The camera (`FollowCamera`) weighs 16 ways around what is behind Jesse: over each shoulder, farther to the side,
    lower and higher. A wall lets it go over to a better way, and only then nearer, by 4 m/s in and 2 m/s out at most
    and back after half a second of free room. It keeps 1.8 m to the head and goes up without that room. The head and
    the trunk stay in the frame. Leaves and vines never bring it nearer. It goes through the things of `space: thin`,
    single trees, which are a space of their own (`SpaceGround.thinOf`). `Veils` fades one before Jesse or before the
    enemy that attacks, the bodies in between and Jesse where the camera is too near. A tree that stays there for 0.7
    s sends the camera slowly to the other side. `Views` changes the view only when another one is wanted for a
    moment, and `Shoulder` goes to the other side when somebody covers the enemy. For an enemy that is lower than
    Jesse the camera looks farther down from higher around him and stands more to its side, by the height of the body
    (`low` of the values). A place changes the values of its camera by its part `view`. The camera slips past a trunk that
    would come right before the lens. The frame of a fight begins 1.3 m from the camera (`NearPlane`, the game's `Clip
    Plane - Near`), so that no leaf covers it, and nearer to a body that has to be whole. Leaves and vines give way
    beyond that, on the share `clear_near` of the way to Jesse in the whole frame, and up to Jesse within `clear`
    metres around the chest and around the middle of the frame (`ClearWay`, "The clear way of a camera" in
    [look](look.md)). The radius is in metres, as Jesse and a tree beside Jesse are. As a share of the frame it would
    take the half of such a tree in the view of a crowd. `ways_data_test.dart` measures the way of the camera on ways
    that were played. The game turns some cameras by up to three degrees after the pointer (`Pan Cam - Enabled`), as
    the one of the horde. A fight has that off, else the aim would not lie in the middle of the frame.
  - A dodge (`Dodge`) is an upright leap with clips of the game for the sides, back and ahead (`BodyLayers.cover`). In a way
    between two of them the hips turn and the trunk keeps to the look. The way of the hips in the clip comes off the
    place of the agent, so that the body goes evenly. A parry (`Parry`) is a guard that goes up shortly before the blow,
    with the shield or with the sword alone (`SwordArm`). Both open the enemy, whose next hit is a critical one
    (`Openings`). A blow lands about 0.1 s after its `strike`, as the arm needs that time to the body (`Dodge.leftOf`).
  - An enemy can fight somebody else than Jesse (`Target`, `Enemies.turnTo`). `Friends` has the figures who fight
    along, in the steps of `Gait` and with whole clips over them. One with a ring is free as soon as all of the ring
    are dead, comes to Jesse then, keeps out of the camera's line and has the part `share` of the dead at most. With
    friends in need the rescue is the goal of a place in place of the dead (`goal: after`, `push`). In a fight that
    takes long those in need beat one of their ring now and then (`helps`), so that it ends for a player who does not
    come to them. The values have the text of its hint (`friends: hint`). A white arrow is over each friend in need,
    or at the edge of the frame on the way to one outside of it, beside the hearts, the hint, the weapon and the
    subtitles (`FightPainter.edgeOf`). One of a ring that Jesse drew away does not hold the friend any
    more, and a friend who has only stood for a moment takes another place, so nobody waits with nothing to do. A line of any episode plays as the chore `say_<number>.chore`, which has no
    file (`ChoreData.ofLine`). The lines of the friends are read in the first steps of a fight, one in each. An
    episode borrows the language file, the recording and the clip of the mouth.
  - A friend can have a showy act (`Show`): Olivia builds a small arrow machine and shoots three volleys with it
    (`Machine`), Axel throws TNT into the thickest part of the crowd (`Charge`), and Petra leaps over the heads and
    throws all around the place where she lands (`Vault`). `Shows` starts one at a time, 6 s after the last one, not
    beside a burning creeper or a leap, only at a place in the middle of the frame, and only with enough time left
    before the fight can end. No creeper comes near Jesse and lights itself while one is on. The last push of the crowd
    brings the next ones. A place is one on which each body can stand, with room around it and nobody of ours before it.
    A friend whose show is due leaves its enemies and runs to Jesse. The things are copies of the game's meshes with a
    texture of their own (`Fight.things`, `make` in `s1/fight.lua`), and the lines come from other episodes by
    `borrow.yml`. A blast of a friend's TNT kills enemies alone and only throws Jesse who runs into it.
  - The ways to each target are a field of their own. One of the fields goes on in a frame, as they take the most time of
    a step. The last push of the horde, with 37 enemies and 3 friends, takes 0.4 ms for a step on the Mac.
  - `Hands` has what the player holds, the sword with the shield, the bow or the blocks. The wheel, the bumpers and the
    number keys go through those that the place gives, and the second button uses the one in the hand. The screen draws a
    cell for each (`slotCells`) with the picture of the game's own icon of the weapon, which hides.
  - The player builds with whole blocks (`Blocks`, the values `blocks`). The look decides where: at the side of what it
    meets near Jesse, else on the ground under the cross, and in a jump under the feet. Held, a far look goes on with a
    wall. The outline of the next place leaves out what is behind figures and blocks (`OutlineSight`). A block has the
    light that Season One has baked on the ground under it (`SceneSpace.light`) and draws as a mesh of the scene with a
    light map (`belongs`, `Render Light Map Color` in [look](look.md)). The meshes of
    blocks can stand on their origin, thus a block goes by the box of its mesh (`meshBox`). The ground of a fight is a copy of the space of the scene (`SpaceBlocks`), so bodies, arrows, the camera
    and the ways know of a block at once. `Siege` sends up to three enemies to a block when no way leads to Jesse
    (`SpaceGround.leads`), and `Director` counts them as attackers. For them a block is a `Target` as a friend is. Its
    cracks are the game's `fx_blockBreak`, whose stage is the property `fx_mcBlockBreak - Move V`. What stands on a
    broken block comes down. Every blast breaks blocks through `Blasts.start`, and a block between Jesse and a blast or
    a blow stops it. A fight in which nobody builds plays the same to the last bit with and without all this.
  - Enemies beside those of the story come in waves. They are copies by `AgentDuplicate`. The story goes on after the
    last of them, and the dialog that the game runs for a lost fight tells the fights apart.
  - A setting of the difficulty has values against lost fights: under `low` hearts a blow does `low_harm` of its harm.
    The stamina (`Stamina`) comes back slowly at once after a whole swing, and in a sprint near enemies a part of it
    does. A sprint far from them costs nothing, and a dodge from a blow that is on its way costs little. A hand that
    swings with the bar is never tired, one that clicks as fast as it can is so after about ten seconds.
  - Those of the story can come with a wave too (`own` of a wave). They are out of the fight until then (`FreeCombat.Waits`).
    A fight that counts its deaths by a function of its own, such as the one in Xara's town, hears of all of them as
    everybody is dead (`FreeCombat.Told`), as that function also brings the dead back after some time. `health` of a kind
    sets the points of the story's ones and of the others.
  - The spider (`CombatSpider_Enabled`) has a body without clips (`CrawlingBody`, the values `crawl`). `Legs` finds the eight
    legs by the build of the skeleton. Each foot stands at its place on the ground until its group of four steps, by the
    speed over the ground and that of the turn, and the two parts of a leg bend to it. The pose is one `JointPose`, and the
    game's chores of a spider's attack, hit and knockback do not play. A person's body is the other `FoeBody`.
    `Prowl` has its way: at a slant to Jesse and to and fro before him. It leaps at the place where Jesse is as it takes off,
    one at a time, and a miss leaves it dazed. A parry throws it on its back. In a fight that goes on it falls from
    above into the open half of the frame (`drops`, `Arrivals`). Over the player's blocks it climbs (`Climb`), and a leap goes as high as a free bow to
    Jesse needs, up to three metres more than usual.
  - `guests` of a place are enemies of single kinds that come now and then (`Guests`), in all its fights or in those
    of `fights`: the armoured one, the small one, the archer and the creeper in the horde, and the small one in the
    third fight of the street. A kind of the mod's own is `like` one of the game's and changes some of its values.
    `ArmouredZombie` wears a copy of Jesse's armour in the pose of the zombie, and a hit from above, a parry or a
    blast breaks it (`Armour`). `SmallZombie` has a pumpkin on its head (`Hat`) and leaps (`Leap`). The others go out
    of its way (`Lane`), and it leaps only from inside the frame. `SkeletonSpawn` gets a bow and an arrow at the
    wrists (`Archer`), as the game's chore of a shot has an arrow that flies straight on. A kind with `alone` has its
    turns beside those of the crowd, one at a time. `CreeperSpawn` comes near and burns down (`Fuse`), and a hit in
    time throws it back.
  - A blast (`Blasts`) has the game's effect, two lights, earth that flies and soot. The lights have `Light Look Lamp`, by
    which the look counts them as lamps. The enemies near it fly, and Jesse staggers or falls by the distance (`Thrown`).
    He takes no harm while he lies there, and the sounds are dull for a moment (`GameExtensionState.loudness`).
  - A figure is visible by its property `Runtime: Visible` in the frame and by `GameAgent.hidden` in the session, and a
    script sets both (`show`). What a script of the mod makes has no light groups in Season One until it gets those of
    another agent (`lightAs`). In Season Two the same call asks for the light of the scene's probes, as Jesse's sword has
    it (`Render Scene Enlighten Data`, flag 1). Without it a thing in a cave has a side that is nearly black.
  - A chore of the game can write in each frame that a figure is visible. So the figures without a part in the fight have
    no mesh while it runs (`vanish`, `Others`): those of `hides` in any case, and people and monsters that are near Jesse
    (`others` in the values). At the end the game has them back. `others_data_test.dart` looks for them in all places.
  - `Beside` has those who only stay with Jesse, as Reuben in the first night. He goes out of the way of the zombies. Once
    in the fight a zombie goes for him (`Hunt`, the values `hunted`). He runs to a tree and cries, and the screen has a
    hint and an arrow over the zombie. One whole swing is enough to save him. Without help he bolts, the zombie turns to
    Jesse, and nothing is lost.
  - The hearts, the stamina and the weapon icon are the game's own scenes. `ui_combat_weaponItem` is the one agent that
    the UI mod's screen binds for the mod, for the picture of the bow. The screen `fight` has the aim, the signs and the
    hints (`program/lib/src/screen/`).
  - Season One's part is `s1/fight.lua`. Ep101 has another script for its player than the later episodes, so
    `ep101/scripts/CombatJesse.lua` and `s1/scripts/CombatPlayer.lua` give it the names of the game's functions. The free
    walk of the game is on under its fights and gets no direction for their time (`Navigate_SetEventOverrides`). The
    game holds the frame at each death and each new enemy, and the script leaves these holds out, as a camera that the
    player turns would stand still. Season Two's script does the same. The engine also holds one as a chore ends that names an
    agent of the scene, as that of a hit on Jesse does, and not while a mod moves the camera (`RenderGate.ownCamera`).
  - The game carries Jesse along a line in a chore there. `Stage` plays this chore still and without Jesse and the
    camera, as it also has the light of the place. A scene with several fights has them by the name of that chore. The
    fight begins at `start` where the game puts Jesse on the line, and goes on at Jesse's place after a scene in its
    middle. `limits` are corners on the ground, `come` the places from which more enemies come.
  - A `goal` counts the dead where the game has a clock or a scene for each death. The chore `holds` waits shortly before
    its end, or the dialog `runs` goes on with the story. A dialog that counts the deaths by its own runs passes some of
    them unseen (`passes`). Without a goal the last blow starts the game's scene, as in the first fight of Ep101.
  - The idles of Season One have a key for the place of a body in the middle of the scene. `Idles` keeps it from those who
    fight. The camera's agent has the property `Free Combat` during a fight, which the look asks for.
  - Before Ep105 the story has no shield for Jesse. `holds` of a place says who has one.
  - `drawn_data_test.dart` builds a frame with every thing of the mod in each place and asks for its draws, and for the
    meshes and textures of these.
  - A recording of a fight holds only as long as the files of the mod stay the same. The mod's tests in
    `fight_data_test.dart` play the second fight, press each key once and look for each sound in the episode's banks.
- AgentDuplicate copies an agent's children that hang at its root, also a child whose attachment refers to a node the
  agent does not have, which the frame places at the root (S1's tooltip label gives `ui_listButton_reference`'s node
  on `ui_tooltipDisplay_reference`) [INF].
- Agents read properties through the chain X → E → R → S → class; runtime sets key `<agent>:<scene>` and an agent
  whose scene is not open is nothing by name.
- The store holds a String key's text as a file loads it. Lua's byte strings cross the boundary both ways (`luaText`
  on a write, `luaString` on a read; a byte that is not UTF-8 kept as a U+DC80–U+DCFF escape) and what Lua writes
  reads back as the same bytes, as in the exe ([frame](../formats/telltale/engine-api/frame.md) "Typed values"). The
  text draws take an agent's text as Lua bytes (`textOf`).
- Transient (0x100000) chore values hold their E key while the chore plays and leave at the controller's removal; a
  play makes its transient keys local in E at once and captures R's Location Info with R's own attachment.
- `ControllerStop` keeps a chore and its held keys until its kill; `ControllerPlay` resumes it.
- One-frame placement pops at chore hand-overs fall inside RenderDelay holds in both games: they stay in the sim state
  (and the corpus) and are not drawn.
- Look-at runs from S1's own `GenerateLookAtTargets` through the solver; a target that does not exist at chore play
  does not aim.
- The chore engine mixes the skeleton poses in a store of its own (`ChorePoses`, the
  [design](../superpowers/specs/2026-12-16-ecs-compute-design.md) and its part 2 plan). Its walk over the playing chores
  writes each posed agent's records, which name the clips' plans, the skeletons and the masks by their rows in asset
  tables, and the chunk system `PoseMix` samples, mixes and finishes them on `MCSM_POSE_WORKERS` worker isolates, 4 by
  default in the player and in `route_bench` and none in the tests. The workers give the same bytes as the sim's isolate
  alone. A state's pose and absolute pose are views over two ranges of the agent's entity, the one that the latest
  state does not hold written each frame. The other readers of the sim's isolate, the world's joint poser and the
  sim's frame store, read the views in place.
- The same store holds the clock of each resource binding of a playing chore (the
  [control plan](../superpowers/specs/2026-12-17-ecs-compute-control-plan.md)): its time, own contribution, additive
  mix, chore time and length, with its `Time`, `contribution` and `additive` curves as rows of an asset table. Each
  frame the live roots write their time, and the chunk system `ClockStep` sets the bindings from it one nesting depth
  at a time on the same workers, with `ResourceBinding.update`'s arithmetic. A binding's controller reads and writes
  its row from its root's play to the root's removal. The solve writes a look-at axis chore's time, and the kernel of
  the clock step sets its bindings' rows one by one, as `relativeVelocity` does for its chore.
- An agent's pose records are kept from frame to frame while their inputs hold, and the walk leaves the agent out.
  The records of a chore's clip, nested chore and cover read their binding's weight from the store when they run. A
  clip layer, a blend graph, a `SkeletonPoseValue` and a look-at's axis chores and clips keep their records with
  patches: the engine writes those words again from their controllers in each frame, samples a moving pose's bones
  again and solves the look-at once in the poses pass. A patch's condition that no longer holds, a contribution
  across the cut or a held pose that leaves its place, lets the records go. A look-at's private node is a Dart mix
  that no record holds: a frame that keeps the agent's records walks its look-ats and nested chores alone for it,
  writing no records. `MCSM_ROUTE_CHECK=1` in `route_bench` walks every agent and compares its
  records and values with the kept ones.
- The values pass writes each driven agent's property, texture and Mover values as records of the same store: a value
  of a key slot with its float curve's row or its stepped object's index, a joint value for the Mover's absolute, path,
  relative and transient mixers, the merges of nested chores and the agent's finish. The chunk system `ValueMixSystem`
  samples the curves and mixes every key slot and Mover mixer by the chore mixers' rules on the same workers, and
  writes each agent's mixed values in their first write's order into its `ValueOut`. The agent's state reads its
  properties, texture values and Mover parts from there.
- The detailed rules, with addresses and oracle evidence, are in [properties](../formats/telltale/engine-api/properties.md)
  "Chore-written values", [chore-values](../formats/telltale/chore-values.md) and
  [chore-mixing](../formats/telltale/chore-mixing.md).
- An agent's own chores and clips (its walk animator's idle, its base layers, its style idles, `PlayAnimation`) carry
  its scene and the engine applies them to a name only while the name finds that scene's agent (`ChoreEngine.live`):
  an episode can hold two open scenes with agents of the same name and a hidden scene's idles would otherwise drive
  the shown scene's agents. Such a chore also records its own scene's agents as the ones it plays on and ends only
  when they go: BeaconTown, added while the treasure room is live, keeps its sky's day idle when the treasure room
  closes with its sky agents of the same name. Cutscene and dialog chores bind by name.

### Clips on another rig

- An animation refers to its bones by name and the exe plays it on whatever skeleton plays it
  ([animation](../formats/telltale/visual/animation.md) "Animation → bone transforms"); the slice converts a clip per
  (animation, skeleton) for the skeletons its walk finds ([pipeline](pipeline.md) "Slicing").
- An agent that plays an animation the slice converted only for other skeletons gets the copy whose rig held the most
  of the agent's bones the animation moves, retargeted (`retargetClip`, `SliceIndex._retargetedClip`): each pose-layer
  translation key goes back to the animation's stored value through the copy's bone rule and out through the agent's,
  while rotations and the additive layer carry over. A copy from Petra's rig to Jesse's equals his own conversion
  within 1e-6.
- A copy whose rig lacked bones the agent has is logged as `clip <anm> for <skeleton> lacks <n> bones`; those bones
  stay with the layers below.
- S1's crafting placements are such clips (converted for `skM1_zombie107` only): GameApp.exe poses Jesse with
  `skM1_craftingMiddle.chore` played by "default" on him, his right wrist rising 0.45 m and reaching 0.8 m forward of
  his root mid-chore ([ORACLE ep107 Lab Underground], `$MCSM_DATA/evidence/corpusdbg/exe-craft-place`).

### The session

- `boot()` runs `_engine.lua` and `_project.lua`, then the start: `bootEpisode(set)` (the menu's state, then the
  episode's first script), `bootContinue` (`SaveLoad_AutoLoad` in a menu-like script state), `bootDebugEntry` (as the
  shipped debug menu does), `bootLoadGame`.
- `GameSession.debugMenuEntries()` lists the debug menu from the game's own Lua.
- Scenes open, add and remove through queues; the first drawn 3D scene and the UI scenes follow Scene Render Layer,
  priority and activation.
- Input follows the exe: queue and platform remap, the focus gate, dispatch at step 6, one Lua thread per mapping; the
  pad poll runs at the start of the dispatch ([player](player.md)).
- Free walk uses walk boxes, `PathTo`/`PathMover`, the WalkAnimator with base layers (idle, face, eyes at −1000) for
  every agent whose props inherit `module_walk_animator.prop`, nav cams, triggers and the reticle.
- The slice ends at the first `SceneOpen` of a scene the slice lacks.
- The autopilot reads the game's own struggle and QTE state (Struggle.lua and ButtonMash.lua, S2's StruggleQTE.lua,
  QuickTimeEvent.lua) and presses what a player would; it runs in fast-forwards, from the F1 panel and with
  `--autopilot=on`.
  - Quick (fast-forwards, tools, tests): a prompt is answered 0.1 s after it shows and a struggle mashed every 0.1 s.
  - Patient (the player's live one, `Autopilot.patient`; the probe's `--patient`): a QTE prompt is answered 0.25 s
    before its window closes, by QuickTimeEvent.lua's own table of the chore's prompt keys, since a success jumps the
    cutscene to its marker and an early answer cuts the lead-in short. A struggle starts 0.5 s after its prompt and
    fills over about 4 s (its chore is scrubbed by the percentage) and its finishing prompt is taken 0.5 s after it
    shows. A prompt whose window the script keeps no times for is answered after 0.1 s as in quick play; one whose
    time stands still, after 0.75 s.
  - A struggle that runs inside a dialog's chore is lost when the chore ends (the escape's swim struggle: 5 s, of
    which the scrubbed chore needs over 2 s after the percentage is full) and after a struggle that was not won the
    next may be as tight: those are mashed flat out, with god mode's pref let in. Of S2's struggles only the button
    kind is played (circle and waggle take a pointer).
- God mode (the F1 panel's toggle, ours, not the exe's) sets the game's own switches each frame before the scripts
  run and is recorded in the route.
  - The "Enable God Mode" pref: Struggle.lua and StruggleQTE.lua mash every frame and end the struggle at 95 % without
    its finishing prompt; S2's CombatPlayer_Damaged shows the damage splash without the damage. While the patient
    autopilot plays a struggle the pref stays off (`GameSession.godNoMash`, the route's `godNoMash`) and the struggle
    is seen whole.
  - S1: the combat player's post-hit invincibility window held open.
  - S2: the combat player's stamina held at its maximum and "Combat Character - Is Invincible" held on while a scene
    has given the player its own damaged function, which takes health without asking the pref (CaveWondersTunnels'
    free-run spiders).
  - Not held: health a cutscene sets and the panic meter (a timer its chore keys).
  - Checked on Ep201's debug starts with the episode probe (`--god`, `--watch`): the zombie fight (health 10 → 7
    without, 10 with; stamina drained by 30 a second back at 100), the tunnels' free run (9 without, 10 with).

### Saves and choices across episodes

- `UserStore(dir)` holds what the game's own `Save` writes (bundles and prefs as JSON); `--saves=off` and captures keep
  it in memory. Its `previews/` holds the player's pictures of the saves ([player](player.md)); the game does not read
  them.
- Each season keeps its own store, as each exe has its own user directory: S1's `$MCSM_DATA/saves/default/`, S2's
  `$MCSM_DATA/saves/s2/` (the player's `season_store.dart`). S2's store is first made from the default one when that
  holds S2's slots: its bundles and event logs and its prefs without their DLC map, which DLCStatus.lua makes again at
  the boot.
- The event log (`event_log.dart`) records what EventLog.lua logs into the save slot's estore; the next episode reads
  the previous episode's choices from it.
- A new game of episode n runs the menu's steps (GenerateChoices, Menu_StartEpisode) with
  `--choices=random|A|B|save`; A and B are the shipped `generatedLog10<i>A/B` logs carried in the slice.
- A run's start may give its save slot (`slot`, such as `saveslot2.bundle`, `GameSession.bootSlot`): the boot sets the
  prefs' `Saved Game Bundle` to it and the game's saves and event log of that run go to that slot, one playthrough
  each. Without it a store keeps the slot its prefs hold, else slot 1.
- A replay writes nothing. A restart along the run's own recording, such as the look editor's jump back by a cut, then
  goes on in the live store (`UserStore.goOn`): the later saves of its slot are deleted and its event log ends at the
  moment that the replay reached, as the game's Rewind takes a slot back to a checkpoint. A file's recording and a debug
  save stay without saves after their replay. `tool/route_save.dart` of `mcsm_game` puts the saves of a recorded run into
  a store by the same step.
- A scene jump branches the playthrough into another slot (`UserStore.branch`), which gets the slot's values and its
  event log and no save. The log in the store's file has the id of the last event before each script's start
  (`scripts`, `SaveSlot.markScript`). The branch leaves out what follows the last start of the scene's script, since a
  choice that is made there again would else stand beside the one from before. The game does not read these ids.
- The store keeps every save of a playthrough: a copy goes to `kept/saveslot<n>/<serial>.json.gz` with its preview as the
  game writes the save (`persist/slot_copy.dart`), since the game keeps one save a chapter in S1 and the last one alone in
  S2. `slotSaves` lists the own and the kept ones by their number, `Saved Game Serial`. A deleted slot loses them too.
- `copyPlaythrough` makes a new slot that is the playthrough as it was at one of its saves: that save under the slot's
  names, the kept ones up to it and the event log up to the event with the save's number. The result has the same log and
  values as the game's own `SaveLoad_Revert`. The flowchart's Play From Here starts from such a copy.
- A file of the store that cannot be read costs its own save alone, with a line in the log. Hidden files and `.tmp` files
  do not count.
- Saves store agents' runtime Location Info and Continue restores it as the exe does and a save written before a fix
  can carry the old state: check the owner's saves when a fix changes saved state.

### Extensions

`mcsm_game` knows no mod. A build-time mod's Dart registers a `GameExtension` (`ext/extension.dart`) with
`GameExtensions.register` in every isolate that makes sessions or views of the game: the player does so at each
isolate's start (`apps/mcsm_player/lib/src/mods.dart`), the tools that replay with mods (`corpus.dart`,
`route_bench.dart`) through `tool/src/build_mods.dart` and other tools not at all. A session attaches each registered
extension whose `attach` gives a state for its game folder, in the order of registration (`SessionExtensions`,
`ext/session_extensions.dart`) and runs its state's hooks at fixed points. A session whose game folder holds a mod
with a `packages/` folder but attaches no extension logs that the game runs without the mod's code.

| hook | when | use |
|---|---|---|
| `bindLua(ctx)` | a new Lua state, after the engine's bindings and before any script | its Lua values; the objects made take ids from 2^48 on (`SessionExtensions.apart`, one range for every extension) and the game's objects keep their ids and `pairs` order |
| `scriptRan(ctx, name)` | after a script of `RunScriptFile` ran to its end | a mod's module file of that script |
| `booted(ctx)` | after the engine script and the system script of a new Lua state | the players' `init.lua` files |
| `tickStarted(s)` | the start of a tick, after the clock moved | the clock of its model, the steps of each mod |
| `scriptError(message)` | a line of the session's log that starts with `ScriptError` | the errors of each mod |
| `post(event)`, `deliverInput(s)` | a host's `ExtensionOp` (`GameSession.postExtension`), delivered at the tick's input step after the input maps | route events, recorded in the frame's line under the extension's id |
| `afterTick(s)` | before the host takes the frame message (the extractor, `corpus.dart replay` after each tick) | reads the game, read only |
| `takeFrame()` | the frame message | its part of `FrameSnapshot.extensions`, by id, to the UI isolate's and the build isolate's `GameView` |
| `takeSounds(play)` | after the audio bridge's update of the frame (the player; not in a fast-forward) | the event paths and volumes of the sounds it starts at that frame, which the player sends to the session's audio as the bridge's commands are sent, on ids of their own; no state of the game, no snapshot |
| `GameExtension.audioBanks(slice)` | before a session's audio output or a capture's engine is made (`GameExtensions.audioBanksOf`) | the bank folders, of any overlay, that the audio loads after the slice's own ([audio](audio.md) "Extra banks") |
| `replacedScenes` | the overlay model and the views' drawn scenes | the scenes it draws in the renderer's place |
| `snapObjects` | a snapshot | its section, written after the game's roots |
| `snapId` | a snapshot's header, in place of the extension's id | the player's mods with their files' hashes |
| `routeHeader`, `routeStarted(header)` | a recording's start; a replay's session before its first script | the player's mods with their options |
| `dump()` | a debug dump | its state under its id in `state.json` |
| `dispose()` | the end of the session | frees what is no Dart object, such as the part of a mod that is a program |

On the player's side each registered extension gives an `ExtensionView` to every `GameView`
(`GameView.extensionViews`); a view with screens gives its UI model to the player's UI layer (`GameView.shownUis`),
which draws the screens that the mods register with `UiScreens` (`mcsm_ui`).

### Mods as programs

A mod can be a program of its own ([design](../superpowers/specs/2026-12-30-compiled-mods-design.md)). Its part `Game`
(`packages/lectern_mod/lib/game.dart`) is an extension of the session by `GameProgram` (`ext/program/`). Free Combat
is such a part ([plan](../superpowers/specs/2026-12-30-combat-as-a-program.md)). Its program runs while the player has the
mod on (`RunningMod.registerGame`, [player](player.md)). The same code in the isolate of the session (`directGame`) plays
where no program can start and with `--mods-inside=combat`.

- **Memory.** `HostMemory` has twelve blocks that both sides see, with their addresses in a directory
  (`lectern_mod/lib/src/game/layout.dart`). A block is moved when it grows. The mod has numbers for agents, watched
  values, bones, functions and for what plays, and `HostRows` has the objects behind them.
- **A frame.** The step runs at the hook `deliverInput`. Lectern fills the facts first: the time, the input, the watched
  agents with place, turn, holder and scene speed, the watched values and the chores that the mod holds. The mod writes
  orders into one list and the values of its clips, turns and poses into their rows. `HostOrders` carries both out when
  the step returns. The facts are filled again for the end of the frame, where the mod fills its screen. An agent that
  is gone is read once more and then left out.
- **An own place.** An order does not change the facts. The mod knows the place that it gave an agent. On an agent that
  another one holds the game rounds that place, thus `readAgents` reads those back whose bits count.
- **Requests.** Lectern carries out the orders so far before it serves a request that reads the scene or starts a
  script. It fills the facts again after a script. A script that the mod started can call functions of the mod before
  the request returns.
- **What plays.** The row of a chore or a clip goes to another one two frames after its end. An object of the mod for the
  old one then says that it is over.
- **A throw.** The orders before it stay, since a text gets its number by an order. Three calls in a row that throw end
  the mod. `HostOrders.giveBack` then fades its clips out, takes its values off the agents and lets go of the pointer.
- **Snapshots.** The section of a mod has the objects behind its rows and the bytes that the mod wrote with `save`. A
  restore makes a new part, which reads them before its first call. Both forms of a mod write the same section. A
  snapshot with another version of it is refused, and a recording then plays from its start.
- **Places.** An agent with `keepPlace` stays where the mod puts it against idles up to priority -500 (`KeptPlaces`).
- **Tests of a mod.** A mod can ask for something in a call of Lectern alone. A test that reaches into a mod registers
  the part with a function of its own and runs its code in there (`mods/combat/packages/mcsm_combat_mod/test/game_side.dart`).
- **The cost.** The tick of the horde in Ep105 takes 2.59 ms with Free Combat behind the interface and 2.51 ms on the
  session itself, with some 130 watched agents and 9 requests (machine code, Apple M2 Pro, no window).
- **The check.** `game_program_data_test.dart` runs a small mod in the isolate of the session and as a program in the
  JIT, with a snapshot in its middle. Six recordings of fights gave the same places, poses, values, screens, sounds and
  events in every frame in both forms.

### The UI mod and PrismUI

- The UI mod's extension (`UiModExtension`, id `ui`) attaches to a session whose stack holds a mod with scripts (the
  repository's `mods/ui/`, [pipeline](pipeline.md) "The game folder"): its state is a `PrismUiState` and it binds
  PrismUI ([Flutter UI design](../superpowers/specs/2026-11-29-flutter-ui-design.md), its table of calls and its steps
  for moving a module). Other sessions run without it.
- A mod's `scripts/<Module>.lua` of a shipped script's name is that script's module file (`SliceLuaHost.modFileOf`):
  the shipped bytecode loads and runs, then the module file runs once per Lua state, from `require` (a wrapper with the
  same place in `_G`) or `RunScriptFile`, with the PrismUI table as its argument. A mod's script of a new name is an
  ordinary script.
- PrismUI's objects and a module file's objects take Lua ids from the extensions' range. A module file's functions
  that the game calls later make no Lua object.
- The `ui_*` scenes stay loaded and ticking; the model reads them through bindings after each tick
  (`PrismUiState.update`, the extension's `afterTick`, read only: it makes no view or set) and `PrismUI.Replace`
  lists the scenes the renderer leaves out.
- UI input (`ExtensionOp('ui', event)`) waits for the next tick's input step, after the input maps' dispatch, and
  starts the screen's `OnInput` function on a new script thread; the route records it under `ui`.
- A new Lua state (LoadScript) starts with an empty model, no bindings and no module files run.
- A mod file's error (its load or its run) is logged as a ScriptError and ends that file; the shipped module has run
  before it and the game goes on as without the mod.

#### The player's mods

A mod that the player added ([design](../superpowers/specs/2026-12-21-player-mods-design.md)) runs in the UI mod's
extension (`mod_scripts.dart`, `mod_api.dart`). `PlayerMods.active` gives the mods of a slice, the lowest first.

- `init.lua` runs once per Lua state, after the boot scripts. `scripts/<Module>.lua` runs after the shipped script and
  after the UI mod's file of that name, for every mod that has one. A script of the boot, such as `Subtitle.lua`, runs
  its mod files before `init.lua`. A part that both need goes into a file of its own for `Mod.Require(path)`, which
  runs once and gives the same value to each caller.
- Each file gets `PrismUI` and `Mod` as its arguments. All files of a mod share one table of globals over `_G`.
  A mod's screen `main` is `<id>.main` in the UI model. Its pause entry sends `open` to the screen's `OnInput`.
- A mod has 1,000,000 steps per tick (`modSteps`). A step is a function entry or a turn of a loop in the mod's own
  code (prismarine_lua, `LuaMeter`). A million turns of an empty loop last about 65 ms on the Mac. The UI mod's files
  took 202 steps in their busiest tick of the treasure room with its pause menu.
- A mod without steps left is stopped for the session. Its screens close and its files and callbacks no longer run. A
  function that it put into the game's tables raises the same error on each call.
- An error's text starts with the mod's id and file. The screen `player_mods` of the UI model holds the count, the
  first text and the stop of each mod, its pause entries as `<id>#pause<n>` and takes the options that the player
  changes in play as `option:<option>` events, which a route records.
- `Mod.Send` puts a message for the mod's player script ([player](player.md) "Player scripts") into the item
  `<id>#out` of that screen: the count as `n` and the last 64 messages as JSON texts `m0` to `m63`. The player script
  answers with an event `message:<name>`, which a route records. It calls the functions of `Mod.OnMessage` on script
  threads. The game makes several Lua states as it boots, each with a run of `init.lua` and its messages.
- `ModEvents` (`mod_events.dart`) collects the events of `Mod.On`. It observes the dialogs (`DlgManager.onChoiceTaken`
  and `onScriptRan`) and reads the texts along the links of the nodes, thus no evaluation takes a dialog instance id. A
  note is a script node that calls `Notification_ShowChoice`. All calls of both seasons are in such nodes, 1,005 with
  the Jesse layers. The note comes as an event of its own, since a conditional after the choice can decide it.
- The mods get an event on the next tick, after `Mod.EveryTick`, on script threads. With a `player.lua` in any mod the
  item `#events` of the screen `player_mods` has the last 64 for the player scripts, in the form of `<id>#out`.
- The values of `Mod.Set` are JSON texts in `ModRun.kept`. They stay over a new Lua state and a snapshot holds them.
- A snapshot restores only with the same mods with the same files. A route lists its mods in its header. A replay takes
  the recorded options and logs each mod that differs.

#### Bindings

- The bindings read the hidden scenes through one reader (`UiAgentReader`). A binding of kind `agent` reads one agent
  by its name into its item. One of kind `mirror` (`UiSceneMirror`) reads every agent of a scene that draws a mesh or
  a text, also the agents its Lua makes while it runs (Menu_Stats' rows), each as an item with the agent's name.
- The keys are whether it draws (`shown`), its place on screen through its scene's real camera in shares of the view,
  the view heights one of its units covers, its roll and alpha (`ui_place.dart`), its scene's priority, its mesh's and
  its text's draw list in its scene's view (the blended list, After Post-Effects' or After Anti-Aliasing's), Render
  Layer, mesh, Render Diffuse Color, S2's UI material's Diffuse Color, Alpha, Light Intensity and texture offset along
  v (`material_ui_base - …`; the list buttons' select chores move it to the atlas's selected row), its selection box
  in its own units, rollover, the textures its texture instances draw now with their materials' runtime Diffuse Color
  (an S1 material's `<texture> - Texture` and `<texture> - Visible` keys, else its shader override, as the renderer
  has them: the crafting cursor's held item, the confirm prompt's recipe item; the n-th later material of a texture under `tex.<texture>#<n>`, which the
  mesh's part of that material reads: S2's recipe holders, nine materials of one texture) and, for a text agent, its text and Text keys and a subtitle's shown part. A handle key (the mesh, the font) gives
  its file also where Lua set the property as a file name, as S1 sets the subtitle's font and the struggle's and action
  prompts' meshes.
- One of kind `chore` reads a chore by its name (playing, time, length), or with a key the share of its length that it
  has played (the meters' and timed prompts' fills). A value is written only when it changed.
- One of kind `inputs` (`UiInputsBinding`) reads the input codes that the active and pending input maps bind to the
  handlers it lists, such as `WidgetInputHandler_OnEnter|WidgetInputHandler_OnA`, as decimal codes joined by commas in
  the maps' order. The menus' hint line shows the inputs that it gives ([player](player.md) "The UI layer").

#### Screens

- Notifications: `mods/ui/s2/scripts/Notification.lua` replaces `ui_notification.scene` and binds the screen
  `notification` to the scene's text agent (its text, visibility, alpha, text alpha and text offset) and its place,
  which the show and hide chores slide down from above the view and back up and to the move icon; the shipped module
  keeps every rule. S1's (`mods/ui/s1/scripts/Notification.lua`) binds the screen `ui_notification`.
- Dialog choices and subtitles: the dialog choices of both seasons (`mods/ui/s2/scripts/DialogChoices.lua`,
  `mods/ui/s1/scripts/GameDialog.lua`) and the subtitles (`mods/ui/scripts/Subtitle.lua`) replace their scenes and bind
  the screens `dialog` and `subtitle`. The timer is the `ui_dialog_timer` chore's time over its length and the shipped
  module picks the default choice when that chore ends. S1's module file also binds `ui_dialog_timerBar`, whose Render
  Diffuse Color the timer chore turns from green to red. The cursor's clicks and the keys reach the hidden buttons: no
  screen of these takes input. Both Subtitle.lua make the line at (0, -4.85), S2's place.
- Both seasons show the choices, their timer and the dialog boxes in S2's layout (design decision 2a): S1's module
  files (`GameDialog.lua`, `DialogBox.lua`) set the item `scene`'s `season` and the screens draw S1's buttons, timer,
  box and text at S2's places and sizes (`look_places.dart`), the buttons in their order in S2's two rows of two. S1's
  hidden buttons keep their places, where the game hit-tests them.
- The screens' pointer maps (`UiPointerMaps`, `mcsm_ui`) give the player the cursor that the game receives: a cursor
  on a drawn button goes to the same share of its hidden button, one on a hidden button that the screen draws
  elsewhere goes just below all hidden buttons. The route records the cursor the game received and a replay with or
  without the mod plays the same game. The player draws its cursor where the pointer is (`Session.uiCursor`).
- In pad mode both seasons show their console layout, the buttons `ui_dialog_controller1` to 4 that A, B, X and Y pick
  (two choices on X and B). The screen draws them as S2's choice buttons at the mouse layout's places, two level side
  by side with X's on the left, four in the grid A, B over X, Y, each with the glyph of its pad button in the style in
  use (`UiActiveInput`) as a disc half over the button's left end (`pad_choices.dart`), in place of the game's diamond
  of glyphs. S2's buttons move with the dialog's parent, by the place of the layout's centre. A pressed choice shows
  the selected button while the game's press chore keys its text colour.
- S1's notifications draw as S2's notification bar at S2's place (`notificationBar`), with S2's icon of the choice or
  tutorial kind and move as S2's show and hide chores key S2's: the bar slides from 6 down to 4.4 units on a
  smoothstep in 0.81 s and fades in (`notificationShow`) and while S1's hide chore plays (bound by `Notification.lua`
  with kind `chore`, half a second like S2's) it slides back up and fades out at that chore's time
  (`notificationHide`). Both run on the game's clock as S2's chores do: the show takes the time of S1's show chore
  (bound the same way, a frame behind the game clock from its start as S2's is) while that chore plays and past its
  end at 0.5 s it goes on by the game clock of the frame that the screens show (`UiScreenContext.clock`,
  `GameView.shownClock`). S1's bar is at S2's place at each time since its show chore's start. The text fades by Text
  Alpha Multiply alone, as the shipped scene draws it.
- S1's notifications play S2's sound of their kind (design decision 2a2). `mods/ui/s1/ui_sounds.yml` lists S1's show
  chores `ui_notification_choiceShow` and `ui_notification_tutorialShow` and the S2 banks that the audio loads. Each
  plays the event that S2's show chore of the same name keys on `audio_eventEmitter_ui_notification`, at that chore's
  volume: `UI_SFX_Notification` at 0.85 and `UI_SFX_Dialog_Tutorial` at 0.8 (`UiChoreSounds`, read from S2's chores).
  The UI state watches the chores after each tick and starts a sound one frame after its chore's time reaches S2's
  Play key, as S2's emitter starts in the next sound frame: the treehouse's tutorial notification starts its chore at
  19.083 s and its sound at 19.133 s, three frames later, as Ep201's starts its chore at 107.783 s and the bridge its
  sound at 107.817 s. A chore that plays past its key when the watch starts, as after a restore, does not sound and a
  sound that plays across a snapshot is not started again on its restore.
- The dialog boxes (`DialogBox.lua` of each season) and the HUD (`UI.lua`: the overlay's fade, the paused text, S2's
  menu button) are bound the same way.
- The game's menus inside an episode are mirrors into the screen `menu`: the controls diagram (`Menu_Controls.lua`),
  S2's brightness popup (`Menu_Gamma.lua`) and the menu framework's popups (S1's `UI_Popup.lua`, `UI_Splash.lua` and
  rewind popup `Menu_Rewind.lua`, S2's `UI_PopupWindow.lua` and `UI_Splash.lua`). The game's menus clone every widget
  from template scenes into the menu's own scene. Each module file replaces the menu's scene and its templates and
  binds the menu's scene with kind `mirror`. The cursor's clicks and the keys reach the hidden buttons through the
  screen's pointer map ([player](player.md) "The UI layer").
- The pause menu is the player's own. Each season's `Menu_Pause.lua` module file replaces the game's builder of the
  list, `Menu_Pause`, which `Menu_Open` calls: it reads the menu's texts (`Menu_Text`) and the game's prefs into the
  screen `pause`, sets the hide chore's length and opens the screen. It plays the show chore as the shipped builder
  does. Its input function runs `Menu_Pause_Close` (repeated over the frames of S1's show chore until the menu is
  open), `Menu_Pause_Main`, `EngineQuit`, a pref's write and `SavePrefs`. It wraps `Menu_Close` to close the screen and
  `Menu_Hide` to do nothing without a Lua menu, which `Menu_Pause_Main` calls ([player](player.md) "Presentation,
  menu and reticle screens").
- The reticle (`Reticle.lua` of each season) mirrors `ui_reticle` into the screen `reticle`: a verb's label fades out
  by its text alpha as the scene fades it. S1's module file wraps `ReticleVerbs_GetAvailableVerbs` to note each
  button's preset under the item `verbs`; the wrapper returns the shipped table and makes no Lua object. The hint dots
  over the selectable objects are agents of the game's 3D scene (ReticleSelection.lua), which the renderer draws; they
  hide while an object is selected.
- S1's reticle (`reticle_verbs.dart`) draws its cross and the line to its verbs with S1's own meshes at S1's sizes, and
  each verb as S2's verb at the place of S1's verb button, which the cursor must reach to pick it. That is S2's pill
  and the S2 icon of the verb's preset (the eye for Look At and Examine, the speech bubble for Talk To, the hand for
  the rest, as S2's ReticleVerb.lua gives them; a dialog's choice without a preset takes the icon that its text
  begins with, such as Look at), S2's mesh mirrored along x and upright, as S2 turns the verbs on the
  left half round about y. The text has S2's three looks (white on a black shadow before the first select, black on a
  white shadow while selected, grey on a black shadow after a deselect; S1's select chore turns its text yellow and its
  deselect chore white) with S2's drop shadow of Text Shadow Height 6, in S2's font at S2's Text Offset from the icon
  (0.75 units along the pill, 0.03 above its middle).
- S2's own verb label takes its Text Shadow Color from the scene and is placed as both exes place a text: its offset
  and the snap to its selection box go through the agent's axes (`boundText`). The label of S2's verb, turned half
  round about y, is right of its icon and 0.03 units above its middle. S2's verb icon draws 0.15 units nearer its pill
  than the mesh at rest and shows its picture unmirrored on a verb turned half round, in both seasons, as the shipped
  S2 frames draw it (`ui_mesh.dart`). The pill takes its material's runtime Diffuse Color, which S2's chores key black
  at 0.7 on show, white on select and black on deselect: the binding gives each texture's material colour as
  `col.<stem>` and S1's pill takes the same three colours by its state.
- The play screens (QTEs, struggles, health, death, combat, press and hold, peek, panic meter, frying pan, station,
  inventory, crafting, free build, S1's air bubbles and Harper's VR) are mirrors of their scenes: each module file of
  `mods/ui/<season>/scripts/` (S2's `QuickTimeEvent_UI`, `Health`, `Death`, `CombatPlayer`, `Drag`, `Peek`,
  `PanicMeter`, `Station`, `Inventory`, `Crafting`, `Build`; S1's `QuickTimeEvent_UI`, `Struggle` and the same others
  but `Drag` and `Build`) replaces its scenes, opens a screen per scene and binds each drawn agent at its load with kind
  `agent` and the struggle meters' fills from their paused chores with kind `chore`. No Lua of these module files runs
  after its load and the game's logic and Lua state are those of a game without the mod. An S1 screen's item `scene`
  holds `season` `s1`.
- The presentation screens ([presentation](../formats/telltale/presentation.md)) mirror whole scenes into the screen
  `present`: S2's previously on (`mods/ui/s2/scripts/PreviouslyOn.lua`), S2's credits (`Credits.lua`), both seasons'
  end of episode with the stats (`Menu_EndEpisode.lua`: `ui_menuEndOfEpisode` and `ui_stats`, wherever the game shows
  the stats), S1's next time on (`NextTimeOn.lua`, `VillagePyramidBeacon.lua`). S1's credits (`ui_credits`, a 3D mine
  with lights) and the stats' cube (`ui_cubeStat`) stay with the renderer, below the screens. The scenes that the game
  does not show on a PC get no screen: both title cards, the location card, the letterbox, the vignette, S2's next time
  on card and opening credits scene, S1's previously on and opening credits scenes, the video player.
- The overlay model, which draws a slice's UI texts where the slice has no UI scene files (the treasure room's), leaves
  out the scenes the UI mod draws in their place, `ui_overlay`'s fade and paused text among them.
- Not mirrored: S2's in-world QTE and struggle prompts (`ui_quicktimeEventInWorld_*`, agents that QuickTimeEvent_UI and
  StruggleQTE make in the game's 3D scene, which the renderer still draws in the game's Xbox pictures whatever the pad
  style and bindings; Ep205's `getTheAdmin` and `dodgeSword` chores use them), crowd play (online only), S1's archery
  crosshair (an agent of the 3D scene) and InteractiveTimer's text (in `ui_overlay`, the HUD's scene).

#### Checked

- `corpus.dart replay`, which runs the extensions' `afterTick` after every tick, gives the same fingerprint (events,
  dialog lines, sounds, poses, the shown agents) with the mod as without it for Ep101 A to 600 and 900 s, Ep102 B to
  900 s, the treasure room's reference route of branch 1 to its end (186 s), Ep202's dump route to 159 s (the
  reticle) and, before the pause menu was the player's own, routes that open both pause menus, their settings lists,
  S1's Audio/Video and S2's Audio/Display page, both controls diagrams, both Main Menu popups and S2's brightness
  button.
- `ui_scenes --fp` gives the same fingerprint for Ep203's recap (60 s), Ep202's end of episode with the stats' Continue
  at 8 s (40 s) and Ep101's next time on (60 s).
- Snapshots taken and read mid-screen restore the screens' items of the straight runs: mid-choice in the treasure room,
  mid-card in Ep203's recap (3.0 s), amid Ep202's stats and credits (7.0 s), S2's Audio/Display page, S1's settings,
  S2's popup, S2's panic meter and Ep202's reticle.

### Space

A mod can ask the shown scene for its walls and floors, also where the game has no walk boxes. `packages/mcsm_space` cuts
the space, `packages/lectern_mod/lib/space.dart` answers the questions to it and
`packages/mcsm_game/lib/src/space/session_space.dart` finds the meshes of a session. Nothing is read or cut before a mod
asks. The Lua of a mod has no space.

| Call | Gives |
|---|---|
| `spaceSetOf(session, box: …)` | the meshes that the shown scene has in this tick, for a box of it |
| `SceneSpaces.prepare(set)` | starts to load the space in an isolate |
| `SceneSpaces.take(set)` | the space at once. It reads or cuts it on the spot when it is not there |
| `SpaceGrid.ray`, `sweep`, `room` | the first cell on a line, the free way of a sphere, the distance to the next surface |
| `SpaceGrid.groundAt`, `fits`, `headroom` | the ground under a body, whether it has room, the free height over it |
| `SpaceBody.walk` | a step along walls, up stairs or a block, to an edge, within marked places. The caller does the fall |
| `SpaceFloors.at`, `mark` | the place to stand next to a point, marks such as the limits of a fight |
| `SpaceWays.aim`, `work`, `next` | a field of distances to a goal, computed in parts, and the way of a body down it |
| `SpaceLight.under`, `SpaceBlocks.lightUnder` | the light of the scene's light maps on the floors under a block. Only the meshes of Season One name such maps |
| `SpaceBlocks` | a copy of the space into which whole blocks come and go while it is in use. Its grid, its floors and its ways know of a block at once, and so do copies of other grids, such as that of a camera |

- **Cells.** A cell is a quarter of a block and lines up with the most frequent edges of the blocks. A cell just inside
  of a surface has a kind and the height of its highest surface to a 32nd of the cell, thus a carpet or a path keeps its
  height. A side of a wall that is not on the edge of a cell moves by less than a cell. Bricks of 8 x 8 x 8 cells without a
  surface take no memory. The inside of a closed thing counts as free.
- **Walls and floors.** `mods/base/surfaces.yml` gives the kind of a surface by its base texture: solid, glass, leaves,
  lava, water, veil or nothing. Solid, glass and leaves stop a body, a look goes through glass, and lava and water stop
  nobody and mark the floors. A surface without a record is solid when it is opaque and nothing when it blends. A veil,
  such as hanging vines, stops nobody and covers the view of a camera (`SpaceKind.cover`). Crossed planes with holes are
  plants. Rails, torches, banners, signs and pictures stop nobody. A mesh under 0.6 units on all sides is a thing that
  somebody dropped and is left out. A mod's own `surfaces.yml` comes before the base's.
- **The set of a tick.** A set has the visible meshes without a skeleton that no character holds. `counts` decides for
  other agents: a part of the scene that the story shows later, or a chest or a cart, whose skeleton counts as it was
  built. A thing that moves or breaks stays in the grid as it was, and a thing that comes is missing. The mod then
  prepares a new set, goes on with the old space and takes the new one a fixed number of ticks later. Its ways start
  again with the new floors.
- **Places.** A place is a point at which a person of 0.6 x 1.8 units can stand, in columns half a block apart. A step
  leads to the places around it, up by one and down by three units by default, and not across the corner of a wall. A
  place beside a deeper drop is an edge, and ways keep away from it where they can.
- **Replays and snapshots.** `take` and `work` count ticks and places and not the time, thus a fight is the same on
  every computer. A snapshot keeps the set (`spaceSetToBytes`) and `SpaceWays.state`.
- **The disk.** `cache/space/cells-<version>` in the player's data folder has the spaces (`SpaceStore`), up to 256 MB,
  0.2 to 0.8 MB each. The file's name changes with the meshes, their places, the rules and the box.

A fight's place of about 70 x 70 x 32 units takes 1 to 5 MB in memory. In a compiled build on an M2 Pro its cut takes
30 to 280 ms with the files in the system's cache and up to 1.4 s without, its floors 8 to 50 ms, the light on them 30
to 50 ms and the read from the disk 1 to 6 ms. A ray of 40 units takes 0.3 µs, the camera's sweep 2 µs, a step of a body 0.6 to 0.9 µs and a whole field
of 12,000 to 21,000 places 1.4 to 2.1 ms.

`dart run tool/space_plan.dart <slice> --entry=<n> --out=<png>` of `mcsm_game` draws the floors of a scene from above with
the walk boxes and prints how the two differ.

### Snapshots

- A snapshot is the sim's whole state between two frames: every stateful class has a codec (`snapWrite`/`snapRead` or
  its package's `src/snapshot.dart`) on `prismarine_snap`.
- Slice-owned values are written by origin and found again in the reader's slice; one Lua state is held and a
  snapshot that reaches a closed state fails.
- A set's container value that holds the value of an embedded PropertySet's set, itself or within, is written whole
  without origins, and the set with its keys. The weak table of the embedded sets then finds the same value in the
  reader, as the charLightComposer agents' sets of S2 need (`PropertyStore.snapWritesValue`).
- A restored session keeps what its snapshot holds where a fresh one makes defaults: a material's runtime set keeps
  the values that Lua gave it, and the read of a shipped event store for an event's origin leaves the order of the
  logger's stores as the snapshot wrote it.
- The file is `runs/<stamp>/snapshots/<frames>.snap`: a JSON header (frames, game time, route hash, reason) and a zlib
  body; it belongs to a route when the hash of the route's header and first frames matches.
- A real-time run's snapshots come from `apps/mcsm_shadow`, a separate process replaying the recording
  (prismarine_replay's `shadowMain` with `GameReplay`); captures write in process.
- The player starts the shadow of its own tree, the repository that holds its executable, and the working directory's
  only for a program outside any tree. The shadow refuses an overlay whose format it does not read, with a line that
  says how to fix it. A shadow that fails or ends stops the run's snapshots with one log line, and the run goes on
  (`SnapshotShadowFeed`).
- A snapshot holds the recording build's state and a fix whose effect starts earlier is verified with
  `--snapshots=off`.
- The marks at which an episode's scripts began in the slot's event log are in the snapshot's header. A replay that
  starts at a snapshot thus knows the scripts before it.
- God mode's Lua functions are the session's own: a snapshot holds only S1's and a restored session loads the chunk
  again for S2's without taking object ids.
- A session with extensions sets the header's extensions flag (8), lists each extension by id and version after the
  flags and writes each extension's section after the roots ([snapshot](../formats/port/snapshot.md)). A reader
  refuses a body whose list is not its session's own and a body with the UI flag (4) of the format before extensions.
  A session with the UI mod therefore refuses a snapshot taken without it and the other way round, as its Lua state's
  boot objects differ. A body without extensions has the same bytes as one written before extensions existed.
- S2's own state (the style system's transitions, the scenes' agent priorities, running and free walk, Footsteps2's
  last pose, the bridge's commands held for the next sound frame and its emitter play list) follows S1's fields only
  in S2 sessions and S1's snapshots hold none of it; `test/s2_snapshot_data_test.dart` restores the treasure room
  mid-intro, at the choice and after the click.

### The sim isolate

- In real time the game runs on its own isolate (`--sim=isolate`, default; captures run `--sim=inline`).
- Each frame the sim sends a snapshot of what changed (agent states with packed poses, the property delta, scenes, the
  log tail) and a draw frame; the UI isolate keeps a replica (`GameView`) that the binding and look read.
- The property delta carries each changed set's keys, with the ones inserted since the last delta last, in the set's
  order and the replica moves them to its end to keep the game's key order (a key removed and set again in a frame).
- A property store that a reader asks keeps key marks: a tick that moves with each write or removal of a key in any
  set, and per property key (`PropKeys`, the isolate's dense number of a key's Symbol) the tick of its last change. A
  parent added, a set cleared or made whole by a delta and a snapshot read raise all marks. The builder's readers of an
  agent's keys (the mesh draws' agent keys, S1's agent sets, the particles' emitter keys and VFX group entries, the frame
  source's mesh keys) read again only the keys marked after the tick at which their reads last held.
- Each property set is an entity of a prismarine_ecs store of its property store's own (`props/props.yaml`), from its
  making on. Its row holds its flags, its write target's entity, its version and the memo of its deep version. Its
  parents are a range of entities in order. The answers of its parents for keys that it lacks are a range of found
  records, each with the key's crc64 and the entity of the set that holds the key, dropped at a structure change and at
  a write of the key (`props/prop_set_found.dart`). The set keeps its parents and its write target as Dart objects as
  well, which keeps them alive while the set lives. At its first key the entity gets its records in insertion order
  and an open-addressing index over them. A record holds the crc64 as two words, the type id, the version, the kind and the value's form. A read compares the
  crc64 as one int64. A record's four value words hold a bool, an int, a double, a String's id, a Symbol's or a
  handle's String ids or a list of two to four ints and doubles (`props/prop_words.dart`). Containers, maps of a
  `$type`, typed lists and lists of other element types keep the object form. The words are the data of record. The
  values are also a Dart table beside the records, by the record's place in the pool, which the sim's readers read
  until they read the words. The store's String table gives each String one id while records hold it and frees the id
  after. A removed key keeps its record without a value until the set's next compaction. The store is made again with
  twice the room when a scene outgrows it. A set that is let go frees its entity and its Strings. The snapshot differ
  compares a set's own keys and values in order and its flags and versions, not their places in the store.
- The replicas' property delta is copied from the records. Per changed key it holds the crc64, the form with the type
  id and the value words that the form takes, a value of the object form as itself, and the type names and Strings new
  since the last delta (`props/prop_delta.dart`). A replica gives a value back from its words with the same key order,
  list length and element types. A `List<Object?>` comes back as a `List<dynamic>`, which `is` cannot tell apart.
  `-DMCSM_PROP_WORDS_CHECK=true` reads every value back at its write and fails on a difference. A snapshot (format 16)
  writes a bool, an int, a double and a String as its value and any other value as a reference.
- The sim answers before it runs its audio bridge; frame extraction drains visibility changes and preload requests.
- Agents are found by agent key, the slice's dense number of a case-folded agent name
  ([integer ids](../superpowers/specs/2026-12-10-integer-ids-design.md)). Every isolate gives the manifest's names the
  same keys and the frame message carries the key of each run-time entry, which the replica checks.
- The chore engine keeps each agent name's latest and kept states and its skeleton lookups in one slot per spelling of
  the name, and its joint values in one entity of its pose store per lower-cased name. The world keeps each agent's
  poses, runtime attachment, Mover state and what the last delta sent of them in one record per lower-cased name. The
  snapshots and the deltas keep their order.
- The frame message carries each live agent's scene agent priority. A name on the replica finds the agent of the
  scene with the highest priority, the first of a tie, as on the sim, and the anchor that crosses for a name is that
  agent's.
- The sim writes its frame store's anchors as the agents move, into the slot that it began at the last publish, and
  the rest at the end of each extraction, after the world's delta and before the property delta (`SimStore`,
  [perf](perf.md) "The process model"). Its reads make no property view and no property set, and the game's state
  stays as it was.
- Captures are byte-identical between inline and isolate.

### Seasons

- `GameSeason` comes from the slice manifest's `season`, which `sliceSeasonName` of `mcsm_paths` reads for every
  reader, `SliceIndex`, the player and the tools; a folder without a manifest or a manifest without a season is
  refused with its fix (make it again with `mcsm game update`). Both seasons' slices carry the same kinds of file and
  the runtime takes one path for them: what stays different is each exe's, a field of `GameSeason` (from the
  season's record in `seasons.yml`, its presets from the record's `engine`) or a rule of `EngineRules` with its source
  on both sides, and the formats of each install, which the readers keep apart. S1 holds the Lua exe profile, the first episode set (`Minecraft101`), the "Begin Episode"
  prefix, the new game's Player Choice (4, the male Jesse's first look), the looks of each Jesse (3), the menu texts'
  script (`Menu.lua`) and the player's shared store `saves/default`. S2 holds its Lua profile, `Minecraft201`, Player
  Choice 7, six looks, the new game's previous-season save (39: the save file creator's Start Now,
  [s2/new-game](../formats/s2/new-game.md)) and `MenuUtils.lua`. Entries a season lacks throw `UnsupportedError` until
  they are traced. The [one engine design](../superpowers/specs/2026-12-04-one-engine-design.md) lists every place
  where the seasons differ and why. Snapshots still write a section only where a season has its state (R11); one
  layout for both waits for the next `gameSnapshotVersion` bump that another change needs.
- A new game's start may carry `jesse`, the new playthrough's Player Choice (`bootStart`, `GameSession.bootEpisode`).
  The menu's steps before the episode then run the season's own `PlayerChoice_Set` with it in the menu's script state,
  as each season's character select completes ([SRC Menu_CharacterSelect.lua of S1, Menu_SaveFileCreator.lua of S2]):
  S1 before Episode Select's steps, S2 in the save file creator's Start Now or Import. It writes the slot's `Player
  Choice` and saves the slot's data and the episode's own PlayerChoice.lua then turns the male sets on or off, sets
  `logic_genderSFX` and dresses Jesse when the scene sets its player (`OnSetPlayer`: S1's `skM1_jesse - Texture` A or
  B, S2's skin, hair and clothes A to F). Without `jesse`, as in a debug start, the slot keeps its own. A new slot gets
  the first look of the Jesse that the overlay is made with, 7 on `ep201_male` and 1 on `ep201_female`. In S2 that value
  must match the overlay: the female head has no nose of its own and `PlayerChoice_SetGenderSpecificMesh` shows the mesh
  `skM1_jesse201_nose` and the short sleeves for choices 1 to 6 alone. S2's creator sets the slot's current choice
  again. `jesse_choice_data_test.dart` checks both seasons on the live episodes.
- A session binds the names of its exe's list (the manifest's `engineApi`); a binding traced in Minecraft2.exe only
  carries `tracedIn: GameExe.minecraft2` and an S1 session keeps the stub. Names both exes answer alike bind for both,
  `FileExists`, `GameMode` and six more among them ([frame](../formats/telltale/engine-api/frame.md) "PC retail
  answers").
- The session sets the chore engine's `EngineRules` from its season's preset: S2's are
  - controller time in float and a controller pass that reaches chores played during it;
  - a mirrored resource's absolute mover mirrored after its targeted blocking;
  - the audio bridge's start rules (a line with its resource's contribution and a millisecond into its block, a sound
    event once the time is past its block's start) and a chore's lines ending when it is killed or ends;
  - the style idles of `<guide>-IDLES.prop` (chores or animations) with chores' StyleIdleTransitionsRes transitions,
    style idles and animation base layers that move nothing ([s2/chores](../formats/s2/chores.md));
  - Footsteps2 on the last frame's pose and the bridge's S2 sound frame ([s2/sound-frame](../formats/s2/sound-frame.md));
  - a Location Info that finds its parent in its own scene first (`EngineRules.attachesInOwnScene`): a scene added
    beside another with agents of the same names hangs its props on its own agents ([s2/bindings](../formats/s2/bindings.md)
    "Scene swaps").
- In both seasons the key callbacks Lua put on an agent's props go when the agent goes, as both exes drop them
  ([s2/bindings](../formats/s2/bindings.md) "Scene swaps").
- Everything else is S1's exe trace, checked against S2's on the treasure room's path ([s2](s2.md) "Playback").

## How to check it

- `dart test` in `mcsm_math`, `mcsm_lua`, `mcsm_flow`, `mcsm_chore`, `mcsm_runtime`, `mcsm_space`, `mcsm_game` and
  `mcsm_ui_mod`;
  `-t oracle` runs the Lua traces against the reference build and `slicedata` tests need a live slice
  (`$MCSM_EP10<n>_SLICE`).
- After a change to the S2 profile, rerun its probe in the exe (`mcsm_lua/test/native/s2/probe.lua` through the S2
  harness's `lua` command) and compare with `dart run tool/s2_probe.dart <dir> --oracle=<the exe's output>`.
- `packages/mcsm_game/tool/episode_probe.dart` enters any scene or plays a new game headless; `census.dart` and
  `unbound_census.dart` list engine functions called and unbound.
- `route_check.dart`, `route_bench.dart --fingerprint` and `route_audio.dart` replay a route headless
  ([testing](testing.md)).
- `ui_trace.dart` (in `mcsm_ui_mod`'s `tool/`) `<route> --slice=<episode of a game folder with the mod>` prints the UI
  model's changes along a route; `--snap-at=<s>` goes on from a snapshot taken and read at that time.
- `ui_scenes.dart` (the same folder) `<episode> --script=<Script>|--route=<route>|--episode` logs the presentation
  scenes and chores a run opens; `--trace=<screen>` prints a screen of the UI model as `ui_trace` does, `--snap-at=<s>`
  goes on from a snapshot, `--fp=<file>` writes the corpus fingerprint, `--lua=<t>:<chunk>` presses a hidden button
  at a time (the stats' Continue).
- `snap_check.dart <route> --at=… --diff --then=300`, `snap_compare.dart` and `test/snapshot_data_test.dart` show
  missed snapshot state; bump `gameSnapshotVersion` when the format changes. The differ's rules are in
  `tool/snap_diff.dart`: the fields that a restored session makes again (`snapDiffIgnore`), the values that are never
  changed in place, compared without identity (`snapDiffByValue`), and the sets that only answer membership, compared
  in any order (`snapDiffUnordered`). A new cache of the sim goes into the first list. At Ep201's recap and treasure
  room (60, 150 and 300 s of run 20261129-193704), S1's chasm (Ep104 route A, 270 s), Ep202's damaged town (410 s)
  and Ep205's tower office (1,605 s) a snapshot re-snapshots to the same bytes, diffs the same and plays 300 frames
  the same.
- `route_bench --mirror=<n>` checks the replica against the game every n frames. `--mirror-from=<s>` starts the
  replica at a game time. `--mirror-sets=<k>` compares the property sets at every k-th check only, which makes a check
  of every frame over a whole route take minutes. A pose that the replica misses for one frame shows as `state pose`.

## Open items

- The space of a scene has run in tests and tools alone, in no fight and in no running player. A closed thing has a free
  inside, and a wall that the game never shows from behind can be missing.
- `snap_check --diff` is clean at the six windows that the tools' entry of `snap_check.dart` gives; other episodes
  and windows were not run. No route was found that sets up an agent after a read with a material whose runtime set Lua had changed,
  so that restore is checked by reading alone.
- The season read once (one engine plan A1), not checked in a running player: the main menu's texts through
  `GameSeason.menuTextScript` and a cook of a live S1 episode through `sliceSeasonName`; the unit tests cover both.
- Untraced or inferred rules are marked `[INF]` in the formats docs; each is an open item there.
- A NaN that engine code makes in Dart and pushes into Lua keeps the sign of the CPU that made it, negative on x64 as in
  the exe and positive on arm64. Its text is then `-nan(ind)` on x64 and `nan` on arm64 in S2 (`-1.#IND` and `1.#QNAN`
  in S1). The routes were not searched for such a NaN. Pushing engine numbers through x86's NaN would close it
  ([decisions](../memory/decisions.md) "Portable float").
- S2's engine functions the port lacks are listed in [s2/bindings](../formats/s2/bindings.md). Text chunks are
  compiled with GameApp.exe's constant folding, which differs from Minecraft2.exe's for a constant `%` or `^` (no S2
  dialog text has one).
- The Lua stack boxes every number; the heaviest sim scenes spend much of their tick there (a change to
  prismarine_lua, in prismarine's goals; see [perf](perf.md)).
- The corpus's chunk snapshots and older runs' snapshots taken with the UI mod need taking again, by the refusals
  under "Snapshots", while the routes' fingerprints stay the same.
- A tool that does not register the build-time mods runs a game folder with the UI mod without the mod's code (it logs
  so): only `corpus.dart`, `route_bench.dart` and the mod's own tools register them.
- Not checked: a LoadScript reset with the mod (the model and bindings are cleared and the module file runs again in
  the new state) and UI input from a real widget.
- The presentation screens, not checked: S1's fingerprints and snapshot over its next time on beyond the headless runs
  under "Checked", S2's previously on of Ep202, Ep204 and Ep205 and the end of episode of Ep201, Ep203 to Ep205, a
  real-time run in the player; the stats' Refresh and other buttons beyond Continue.
- The end of episode takes the offline branch in the port, where both exes under Wine take the online one: Ep202's
  stats show "You currently are offline" where Minecraft2.exe shows "Refresh to download the latest choices" with a
  Refresh button and S1's Ep101 shows the offline popup where GameApp.exe shows the stats over the 3D cube
  ([presentation](../formats/telltale/presentation.md)). The port's stand-ins for the network state
  (`MenuUtils_PlatformIsConnectedToInternet` and Menu_Stats' online checks) take another branch; a fix moves logic and
  the corpus. The UI mod leaves both offline pages out (`scripts/Menu_EndEpisode.lua` of each season): S1 goes on to its
  credits, S2 keeps the Continue button beside them and goes on when they end. A game without the mod shows them.
- `PathAgentFacePos` as a level FacePoint ([walking](../formats/telltale/engine-api/walking.md) "Pathing"), not checked against the exe at Ep101 Backstage after `use_axel_1` (the oracle was not run there): the port keeps a pitch of about 2° after the roll goes, which falls under 1° as Jesse turns, by the traced rule.
- Original Game Fixes, not checked: its rules see places and turns, so no comparison covered poses, lenses or lights in
  whole episodes. The autopilot dies in Ep202's Ride A with and without the mod, so the rest of that episode was only
  played in single scenes with it.
- The option Quick Cuts of Original Game Fixes leaves the time to answer as it is. Over the full length of all 13
  episodes the game's clock is 1 to 6 ms ahead at most in a fight, an action scene or a prompt. A recording can still
  get lost with it, as the game is 0.1 to 0.2 s ahead of the recording after some minutes. Recorded presses come too
  late that way in Ep102 (129.5 s) and in Ep201 (1654 s). In a headless run of Ep106 the added frames of a cut take
  3.9 ms in the median and 31 ms at the 90th percentile. Without the clips that are read in place, which the player
  reads ahead, it is 3.9 and 15 ms. The player at 120 Hz showed no more late frames with the option than without it,
  in parts of Ep101, Ep104, Ep106 and Ep201 on an RTX 3090 and in Ep101's first 37 s on an M2 Pro. Not checked there:
  the frame up to the cut, which a cut without a hold adds too. In 35 of 12,572 cuts something still jumps by more
  than 0.3 m after the cut, in 19 of them within 34 ms.
- Quick Cuts show no effect on the spider fight of Ep201. In 49 pairs of runs, each with the autopilot's clicks at
  another time, Jesse dies in 41 without the option and in 46 with it. That is within chance (p = 0.2). He dies after
  41.2 s and 41.6 s on average, and a spider's attack runs 1.04 s and 1.06 s before its hit. The option adds one frame
  of 1 ms at each hit, and the next frame gives it back. The autopilot clicks in a fight every 2 s and reacts to
  nothing, so runs with other reaction times play the same fight.
- Two slides of the port without the mod were not compared with the exe: the shown camera goes to the origin for a
  second in Ep201 (`getSword_10`) and Radar 12 m in Ep202's fireworks. A clip without a place of its own pulls both while
  it fades out.
- The main menu's key art (`ui_keyArt`, a 3D scene with characters, lights and bokeh in both seasons) stays with the
  renderer when an episode's own main menu opens it.
