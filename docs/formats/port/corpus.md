# Regression corpus fingerprints (.fp.gz)

A fingerprint records, per frame, what a headless replay of a corpus run showed and did, as one text line per change, so two builds' runs compare frame by frame.
`packages/mcsm_game/tool/corpus.dart` writes, reads and compares them (the `_Fingerprinter` and `_State` classes); the run list is `packages/mcsm_game/tool/corpus.json`.
How the corpus is run, gated and re-baselined is in [testing](../../areas/testing.md) "The regression corpus".

## Corpus directory

The corpus lives in `$MCSM_DATA/corpus/` (never in git: routes and fingerprints name the game's agents).

| path | what it holds |
|---|---|
| `runs/<id>/route.jsonl.gz` | the run's route ([route](route.md)): a probe route for new games, a copy of the play route otherwise |
| `runs/<id>/store/` | a play route's user-store snapshot, copied with it |
| `runs/<id>/meta.json` | how the route was recorded: for a new game `wall`, `seed`, `probe` (the probe's arguments) and `end` (its last end mark); for a play route `source`, where it was copied from |
| `runs/<id>/probe/`, `runs/<id>/probe.out` | a new game's probe output and log |
| `baseline/<id>.fp.gz` | the baseline fingerprint of each run |
| `baseline/<id>.json` | the baseline replay's result (below) |
| `baseline/BASELINE.json` | `{runs: {<id>: {commit, slice, result}}, commit, made}` |

- A slice's identity in `BASELINE.json` is `<manifest.json size>@<its modification time, UTC ISO 8601>`; a check whose slice identity changed since the baseline says so.

## corpus.json

- `seed`: the `time()` seed of the new games and scripted routes (1793318400); a run's own `seed` overrides it.
- `runs`: one object per run with `id` and either `episode` + `newgame` (`A`, `B` or `random`: the earlier episodes' choices) with the probe's `limit`, `prefer`, `script` and `freewalk`, or `route` (a route path under `$MCSM_DATA`).
- `until` caps a replay at that game time; `nightly: true` leaves the run out of a `--gate` check, and `gateUntil` caps it there; `why` explains a cap.

## Fingerprint file

- A gzip-compressed text file, one line per change, in frame order: `<frame> <t> <kind> <payload>`.
- `<frame>` is the session's frame count and `<t>` the game time with four decimals.
- A line is written only when its value changed since the previous frame (`P`, `G`, `C`, `A±`), at a 30-frame mark (`PA`), or when it happened this frame (`E`, `D`, `S`).
- Positions are in the game's world frame; a rotation is a quaternion `x y z w` printed with w ≥ 0, and −0 prints as 0.

## Line kinds

| kind | payload |
|---|---|
| `G` | the shown 3D scene's name (the first drawn 3D scene of the active scenes), or `-` |
| `C` | the shown scene's camera: `<name> <x> <y> <z> <qx> <qy> <qz> <qw> <fov>`, positions to 0.1 mm (four decimals), rotation to 1e-5, fov (the camera's Field of View × Field of View Scale) to three decimals; or `-` |
| `A+` | a shown agent placed or moved: `<agent> <x> <y> <z> <qx> <qy> <qz> <qw>`, positions to 1 mm, rotation to 1e-4 |
| `A-` | `<agent>`: the agent is no longer shown |
| `P` | a hash of every agent's chore pose and absolute pose, in hex |
| `PA` | `<agent> <hash>`: one agent's pose hash, at frames divisible by 30, when it changed since its last `PA` |
| `E` | a runtime event-log line as compact JSON without its `t` |
| `D` | a dialog event-log line (`line_start`, `line_end`, `choices`, `choice`, `dialog_start`, `dialog_end`) as compact JSON without its `t` |
| `S` | an audio command the bridge sent, as compact JSON without its `id`: `start`, `stop`, `stopChannel`, `paused`, `snapshot`, `stopSnapshot` |

- A shown agent is a `mesh` or `character` agent that is alive and not hidden, in an active scene that is not hidden.
- Agents with the same name in one frame are keyed `<name>`, `<name>#2`, `<name>#3` …; an agent name may hold spaces, so a reader takes the last seven fields of an `A+` line (eight of a `C` line) as the numbers.
- The pose hashes are 64-bit FNV-1a (from 0xcbf29ce484222325, multiplier 0x100000001b3) over exact bits: per agent its name's code units and a −1, then for each pose and absolute-pose entry its key's code units, a −1, and the rotation x, y, z, w and translation x, y, z as the 64-bit patterns of their doubles; `P` hashes the agents' hashes in runtime order.
- Event lines of type `hitch`, `held` and `host` (written only in real time) are left out.
- The `S` payload fields are the command's: `start` `{op, path, seek?, voice?, resync?}`, `stop` `{op, fade}`, `stopChannel` `{op}`, `paused` `{op, value}`, `snapshot` `{op, path}`, `stopSnapshot` `{op}`.

## Comparison

- A check rebuilds both runs' states from their lines and compares them at every frame, by channel: `scene`, `camera`, `agents`, `poses`, `events`, `dialog`, `audio`.
- A camera matches within 0.001 m (`--cam-tol`), 0.05° (`--cam-deg`) and 0.05 in fov; an agent within 0.005 m (`--agent-tol`) and 0.2° (`--agent-deg`); angles come from the printed quaternions after normalising them.
- Pose hashes and each frame's `E`, `D` and `S` lines must match exactly; a pose divergence names the agents at the next 30-frame mark.
- A replay's result JSON holds `route`, `frames`, `end` (game time), `wall` (seconds), `sliceEnded`, `stopped`, and against a baseline `baselineLeft` and `first`, the first divergence per channel as `{channel, frame, t, scene, detail}`.
