---
name: status-snapshots
description: Game-state snapshots — the whole sim state written to runs/<stamp>/snapshots by a shadow process replaying the recording (no hitch), replays (route_check/bench/audio, player --start-at=t:) start at the latest one before their target; proven exact on Ep105 and D1; Ep105 dump 55 (t 6,063 s) reached in 82 s instead of 36 min
type: project
---

As of 2026-10-30 (agent snap1, branch `fix-snap1`). Spec: `docs/superpowers/specs/2026-10-29-state-snapshots-design.md`; plan `docs/superpowers/plans/2026-10-29-state-snapshots.md`. Decision: [[decision-state-snapshots]].

**What a snapshot is:** the sim's whole state between two frames, as bytes. Every class with state has a hand-written codec beside it (`snapWrite`/`snapRead`, or a codec registered in its package's `src/snapshot.dart`), on `packages/mcsm_snap` (an identity-keeping object-graph writer/reader: shared references and cycles kept, containers with their element types, typed data byte-exact, closures by recipe, records, weak tables). A restore builds a fresh `GameSession` (constructor only, no boot) and reads the snapshot into it: objects the fresh session already has are found by key (property sets by store key or origin, scenes by name, manifest agents by index, a Lua state's boot objects by creation order, chore data and clips by slice key, dialogs by name), the rest are made.

- **Lua:** tables with their raw node layout (pairs order), closures, upvalues, coroutines with their frames, userdata, prototypes by their chunk (reloaded from the slice by name and hash, text chunks carried), object ids, `math.random`'s seed. Several Lua states can be live (a cache can hold an older state's natives: the input map keeps handlers of a closed state, a port bug noted below); each is rebuilt by its generation.
- **Asset values by origin:** a value the manifest or a dialog's rule table holds (nested paths too) is written as its origin and found in the reader's own slice data; patched when the game changed it in place. A scene set whose keys are still the manifest's names its entry (`snapKeysFrom`). Pristine store sets, saves and events read from store files are named, not written.
- **Audio bridge:** its channels, emitters, music, ambience, fades and RNG are the snapshot's tail (`SnapshotTail`), read once the host makes its bridge.
- **Left out:** slice data, caches and memos, the replica side, the preloader, the renderer and mixer.

**File:** `runs/<stamp>/snapshots/<route frames>.snap` — a JSON header line (format, frames, game time, route hash, event-log counts, scene, sizes, reason) then the zlib body. A snapshot belongs to a route when the FNV hash of the route's header and first `frames` lines matches (`InputRecorder.routeHash`, `InputReplay.hashAt`): a dump's or debug save's route finds its run's snapshots (`GameSnapshot.dirsFor`).

**When:** at the first frame after a scene open (at most one per 20 s of game time) and every 180 s, preferring a RenderDelay frame within 30 s (`SnapshotSchedule`; `MCSM_SNAPSHOT_EVERY=<s>` for checks). Pruning keeps the last 600 s of game time and the latest of each 300 s before. A whole Ep105 run (6,181 s) writes 38 (9 at scene opens, 29 periodic); pruning leaves ~25.

**Who writes them (real time):** the *snapshot shadow* — a separate process (`apps/mcsm_shadow`, built by `apps/mcsm_player/tool/build_shadow.sh`, `play.sh` does it and sets `MCSM_SNAPSHOT_SHADOW`) that gets the run's recording line by line (`InputRecorder.onLine`) and replays it at utility QoS. A replay of a route is exact, so its state is the playing game's: at 60 s and 120 s of an Ep105 real-time run the live sim's own snapshot and the shadow's restore to the same session field for field (`tool/snap_compare.dart`). The shadow drains what the player's frame extraction takes (visibility changes, preload requests). Why a process: writing in the sim isolate costs 70–150 ms per snapshot in the player (AOT, 2.7–4.7 MB at Ep105's start, ~8–13 MB late), a hitch; a shadow *isolate* in the player's group made sim.tick spikes of 20–50 ms and a 211 ms stall (group GC). With the process shadow, a real-time Ep105 run (420 s, snapshot every 60 s) has the same frame times as without: gap p99 10.1 vs 10.0 ms, p99.9 16.9 vs 17.6 ms, sim.tick p99 6.2 vs 6.2 ms. Without a built shadow the player logs it and writes none. Captures write in process (`--snapshots=on|write`).

**Who reads them:**
- `route_check` starts at the latest snapshot before its first dump or `--until` (from the route's run, or `--snapshots=<dir>`; `--snapshots=off` for the full replay) and compares `--compare-events` from it; `--write-snapshots=<dir> [--keep-snapshots]` writes a replay's own (with an audio bridge made as the player makes it), for a run recorded before snapshots.
- `route_bench --snapshot=<file>` (fingerprints from there), `route_audio --snapshot=<file>` (bridge commands from there; `--frames`, `--write-snapshots`).
- The player: `--start-at=t:<s>` along a recording (command line, F1 restart, debug-save load) restores the latest snapshot before the target and fast-forwards the rest; its own recording goes on from the route's prefix (`InputRecorder.resume`). `--snapshots=on|off|read|write` (real time on, captures read).
- A fast-forward now runs the audio bridge into a sink that drops its commands and resyncs the output at the target, from a snapshot or from the start alike: what was playing at that moment plays on.

**Proven (Ep105 run 20261027-213511, 6,181 s, 593,812 frames):**
- `tool/snap_check.dart` (restore in-process, mirrors diff, re-snapshot bytes, 300 frames forward) at 19 points from 192 s to 5,600 s: every point restores field for field and plays 300 frames identically; two fixes came out of it (a style slot's empty stack; non-empty const maps).
- Writing 38 snapshots along the whole route leaves the event log unchanged (59,135 lines, line for line).
- From 12 snapshots (mid-line, cutscenes, open choices, free walk, scene opens; 180–5,695 s), 300 s each: events line for line against the straight replay (`route_check --compare-events`), `route_bench` fingerprints and `route_audio` bridge commands identical from the snapshot's frame on: all 12 the same (20,000–38,000 fingerprint lines and 29,000–74,000 command lines each).
- Treehouse D1 capture with 9 snapshots written (every 5 s): every frame PNG, audio.wav and events.jsonl byte-identical to the capture without.
- The player (capture along the dump-55 route, `--start-at=t:1185`, a choice open): from the snapshot at 1,180.8 s vs the full fast-forward, both frames, audio.wav and the event log (all 512 lines the restored game logged, its 400-line tail included) byte-identical; 16 s vs 380 s.
- `route_check` to dump 55: the dump comparison's output from the snapshot at 5,940 s is the full replay's, line for line.
- `test/snapshot_data_test.dart`: a treehouse run restored mid-cutscene, mid-dialog and in free walk re-snapshots to the same bytes and plays on to the same log and placement.

**Numbers (M2 Pro, measure.sh unless noted):**
- Time to a late dump (Ep105 dump 55, t 6,063.6 s): real-time player `--route=<dump>/route.jsonl --start-at=t:6063.5` 2,146 s (36 min; fast-forward 585,515 frames in 2,125 s) → 82 s (snapshot read 1.3 s, 8,884 frames in 62 s); `route_check` with the dump (JIT, heavy.sh) 1,961 s → 71 s.
- Write (encode) time and size per snapshot: AOT shadow process 70–170 ms for 2.7–4.7 MB in Ep105's first 7 minutes; JIT headless (route_check, loaded machine) median 187 ms, max 410 ms, body median 8.0 MB, max 13.1 MB (late Ep105: crowds of property sets); zlib on disk 1.0–3.0 MB (a whole run unpruned: 70 MB). Read (restore) 0.5–1.3 s.
- Real time with the shadow on vs off (420 s of Ep105): frame gap p50 8.34/8.34 ms, p99 10.14/9.99, p99.9 16.9/17.6, sim.tick p99 6.21/6.24 ms.

- After rebasing onto main ae92dcfc (its pose-mixer order needed a codec): snap_check at 120/600/1,185/1,600 s, events from snapshots at 300/600/900 s against the straight replay to 1,500 s, D1 on/off, and the four suites plus the player's tests all pass.

**How to apply (new state):** a field the sim keeps between frames goes into its class's codec (`snapWrite`/`snapRead` or the package's `src/snapshot.dart`), a closure kept in state gets a recipe (`snapFn`). `test/snapshot_data_test.dart` and `tool/snap_check.dart <route> --at=… --diff --then=300` show what was missed (a field path, or the first frame that differs); `tool/snap_compare.dart` diffs two snapshots; `tool/snap_bench.dart` times writes AOT. Bump `gameSnapshotVersion` when the format changes (older snapshots are then skipped for the full replay).

**Caveats:**
- A snapshot holds the state the *recording build* computed. A fix whose effect starts before the snapshot isn't seen by a replay from it: replay with `--snapshots=off` (or delete the run's snapshots) when verifying such a fix.
- The mixer's state isn't in a snapshot: after a restore (and after any fast-forward) the playing sounds restart at their positions (resync), not sample-exact.
- Port bug found on the way (not fixed): the input map keeps handlers resolved in a closed Lua state (maps pending at a LoadScript reset aren't deactivated), so a dispatch before the next activation runs the old state's function. Snapshots carry the older state to stay exact.

Related: [[status-debug-tools]], [[status-save-load]], [[status-perf-thread-ownership]].
