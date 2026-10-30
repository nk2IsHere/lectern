# Game-state snapshots

User decision, 2026-10-28 ([[decision-state-snapshots]]): dump replays don't scale. Every reproduction fast-forwards the run from the episode start (~12 min for a late Ep105 dump, several per bug). The sim writes its full state at scene changes and every few minutes; a replay loads the last snapshot before its target and plays only the route from there. Approved to start once the Ep105 fixes landed (main 174517f6, 2026-10-29). Agent snap1.

## Brainstorm: how to save a Dart game's state

The game is ~60 k lines of Dart over many packages (mcsm_lua, mcsm_chore, mcsm_runtime, mcsm_flow, mcsm_game, the audio bridge in mcsm_audio). Its state is a graph of ~1.3 M reachable objects at an Ep105 moment, most of them slice data (clips, chore resources, prototypes), wired together with closures.

- **Generic reflection.** Dart has no reflection in AOT (the player is a Flutter AOT app); `dart:mirrors` only runs in the JIT VM. Rejected for the writer and reader. Kept as the *checker* (below).
- **The VM's own serialisers** (isolate messages, heap snapshots) can't write a graph to bytes and read it back. Rejected.
- **Generated codecs.** Dart can't make an object without running a constructor, and most state classes have `final` fields set by constructors, so generated code would still need hand-written construction per class. Rejected.
- **Hand-written codecs per class, beside the class** (private fields), on a small framework that keeps identity (shared references, cycles), plus a reflection-based checker in the JIT tools that compares a restored session with the original field by field. **Chosen.** The checker turns "a missed piece of state shows up as drift" into a list of field paths.

The second big choice is how a reader gets the objects it can't make from data: closures, the engine's natives in Lua, the session's wiring.

- **Restore into a fresh session.** The reader builds a `GameSession` the normal way (constructor only, no boot): that makes all wiring, the current Lua state's libraries and engine natives, the scene manager's scenes, the dialog library. The snapshot then sets every object's state, finds the objects the fresh session already has (scenes by name, manifest agents by index, `.prop` sets by key, a Lua state's boot objects by creation order) and makes the rest. **Chosen.**
- **Closures in state** (controller end callbacks, key callbacks the engine binds per agent, periodics, script-thread release hooks, chore roots' scene time scales) are each made through `snapFn(fn, kind, args)`: the closure keeps a recipe, the writer writes the recipe, the reader calls the kind's factory with the arguments. A closure without a recipe is a write error, so a new one can't slip past unnoticed.

## R1. What a snapshot holds

Everything the next frame of the sim reads, at a frame boundary (after the tick and the audio bridge's update for that frame):

- **Lua** (mcsm_lua): every table with its raw node layout (pairs order), closures, shared upvalues, coroutines with their stacks and call frames, userdata, prototypes (named by their chunk, which the reader loads again from the slice, or carried for text chunks), the closure caches, the VM's type metatables; object ids (tables hash objects by them); the process counters (next id, the stock `math.random` seed). A Lua state's boot objects (made while its owner built it) are named by creation order.
- **Runtime** (mcsm_runtime): the property store (every set, its keys in order, parents, write target, flags, key-callback records with their Lua or engine callbacks, the clocks), property views, the world (movers, attachments, poses the look-at reads), the camera director, the idle manager, the event log's tail.
- **Chores** (mcsm_chore): playing chore instances, controllers (time, fades, flags, callbacks), per-agent state, clip layers, look-at state, the engine's lists and counters.
- **Dialogs** (mcsm_flow): the manager, instances, execution state, choices, rules, visit counts, callbacks.
- **Game** (mcsm_game): scenes and agents, the script manager and its threads, the object cache between Lua and engine objects, walk animators, path movers, nav cams, triggers, texts, style, subtitles, input maps and queue, pad poll, store-backed bundles and saves, resource sets, the engine RNG, render-delay state, everything else on `GameSession`.
- **Audio** (mcsm_audio's bridge, the sim side of the sound system): channels, watched chore blocks, emitters, music and ambience tracks, fades, reverb and listener, its RNG and id counter. The renderer (the native mixer or the Dart engine) is not sim state.

Left out on purpose, with why: slice data (read again), caches and memos that recompute the same answers, the replication state toward the player's replica (the replica starts fresh and gets everything), the preloader (proved not to change the game, fix-replay5), profiling counters.

## R2. When and where

- Written by the sim (the sim isolate in real time; headless tools on request) at the first frame after a scene open is processed (at most one per 20 s of game time, so a recap's quick cuts don't pile them up), and every **180 s of game time** otherwise.
- `runs/<stamp>/snapshots/<frame>.snap`: one JSON header line (format version, frame, game time, route position, the hash of the route up to that frame, event-log base, sizes), then the zlib-compressed body.
- **Validity**: a snapshot belongs to a route when the hash of that route's lines up to the snapshot's frame matches (a dump's route is a prefix of its run's). A different build that can't read it, or reads a hash that doesn't match, falls back to the full replay with a log line.
- **Pruning** (product call): a run keeps every snapshot from its last 10 minutes of game time and, before that, the latest one of each 5-minute span. A replay to any moment then plays at most ~5 minutes of route (~40 s at the replay's speed), and an Ep105-length run keeps ~25 snapshots.

## R3. Loading

- `route_check`, `route_bench`, `route_audio`: with a route that has snapshots (the route's run dir, found from the route's own location: `<run>/route.jsonl`, `<run>/dumps/<n>/route.jsonl`, `<run>/saves/<n>/route.jsonl`; or `--snapshots=<dir>`), the latest valid snapshot at or before the target frame (the first dump's frame, `--from`, `--until`) is loaded and the route plays from the frame after it. `--snapshots=off` forces the full replay. `--compare-events` compares from the snapshot's event-log base on.
- Player: `--start-at=t:<s>` with a `.jsonl` route and `--dump-at` / `--capture` along it load the latest snapshot before the target, then fast-forward the rest. The player's own recording of that run starts with the source route's lines up to the snapshot, so its dumps reproduce.
- An old run without snapshots replays in full, as today. `route_check --write-snapshots` adds snapshots to a run it replays (useful once for a run recorded before this, when it still replays).
- After a restore the audio bridge re-sends the channels it holds to a fresh output (`AudioBridge.resync`: each restarts at its position), so music and ambience play on. As built, every fast-forward also runs the bridge (commands dropped) and resyncs at the target, so a fast-forward from a snapshot and one from the route's start give the same audio (a capture's audio.wav starts there).

## R4. Exactness

A replay from a snapshot must match the straight replay:
- the reflection checker (`tool/snap_check.dart`, JIT): at several frames, restore the written snapshot into a fresh session and compare it with the original field by field (caches and replication state excepted by name); then
- forward: state dumps `same` (route_check), the event log line for line (`--compare-events`), `route_bench --fingerprint` per frame, and the audio bridge's command stream (`route_audio`) identical from the snapshot's frame on.
- Proved on a long Ep105 route at snapshot points mid-cutscene, mid-dialog, in a timed choice and in free walk, and on the treehouse D1 capture: frames and audio byte-identical with snapshots on and off.
- A test in mcsm_game restores snapshots along a short route and runs the checker's forward comparison, so a field added later without its codec fails the suite.

## R5. Cost

- ~~The write is split: the sim encodes the state at the frame boundary, a worker isolate compresses and writes the file, and periodic snapshots wait for a held frame.~~ Measured, that isn't enough: the encode costs 70–150 ms in the player's sim isolate at Ep105's start (2.7–4.7 MB) and grows with the episode (8–13 MB late), so even at held frames it is a hitch. A shadow *isolate* in the player's group was tried too: its collections stop the whole group (sim.tick spikes of 20–50 ms, a 211 ms UI stall).
- **As built: the snapshot shadow.** A separate process (`apps/mcsm_shadow`) gets the run's recording line by line as it is made and replays it at utility QoS; it writes the snapshots. A replay of a route is exact, so its state is the playing game's (checked field for field against the live sim's own snapshots). The playing game never stops for one; with the shadow on, a real-time Ep105 run's frame times are those of a run without it. Captures (which wait for every frame anyway) write in process.
- Size and write time per snapshot are measured and reported (status-snapshots).

## Product calls (made by the agent, no check-ins)

- 180 s of game time between periodic snapshots, plus scene opens (20 s apart at least).
- Pruning as in R2.
- Snapshots carry no build id: validity is the route hash; a build whose codecs can't read one falls back to the full replay.
- The renderer's state isn't snapshotted (the bridge re-sends its channels instead).

## Outcome (2026-10-30)

Built as above with these changes found on the way:
- **Multiple Lua states.** A cache (the input map) can hold natives of a closed Lua state, so a snapshot carries every live state; each is rebuilt by its generation (the first state stubs every engine name, later ones only the unbound). The input map's stale handlers are a port bug, reported, not fixed here. (Outcome 2026-10-30, fix-input1: fixed; a snapshot now holds only the current state and fails on an object of a closed one.)
- **Origins.** Values the game holds out of the slice's manifest or a dialog's rule table are written as their origin and found in the reader's data (patched when changed in place); a scene set whose keys are still the manifest's names its entry; store sets, saves and events read from store files are named.
- **Weak tables** are listed for the keys the strong graph holds; non-empty const maps are written as the unmodifiable maps they read back as.
- **The Lua boot check** hashes object kinds: a Type's hashCode differs between programs.
- **Real-time writes by a shadow process** (R5).
- **Fast-forward runs the audio bridge** and resyncs at the target (R3).
Numbers and proofs: status-snapshots.
