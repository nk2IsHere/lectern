# Route recordings (route.jsonl)

A route is a run's input, frame by frame: replayed on the same build and slice with the same seed, it drives the game's own logic to the same state.
`InputRecorder` writes it and `InputReplay` plays it (`packages/mcsm_game/lib/src/persist/recording.dart`, on prismarine_replay's `RouteRecorder` and `RouteReader` with the format `mcsmRoute` 1); the player, `route_check`, `route_bench`, `route_audio`, the corpus and the snapshot shadow read it, and `packages/mcsm_game/tool/episode_probe.dart --record` writes probe routes.
How routes are used is in [player](../../areas/player.md) "Recordings and replays" and [testing](../../areas/testing.md) "Routes and replays".

## Files

- A route is JSON Lines: one header line, then one line per game frame, each a compact JSON object; blank lines are ignored.
- Every player run writes `runs/<stamp>/route.jsonl` under `$MCSM_DATA`; F12 dumps and F5 debug saves carry a copy of the route so far (`dumps/<n>/route.jsonl`, `saves/<n>/route.jsonl`; see [dumps](dumps.md)).
- Probe and corpus routes may be gzip-compressed (`route.jsonl.gz`).
- A run restored from a snapshot writes the route's header and frames up to the snapshot first, then records on (`InputRecorder.resume`), so its route is one continuous recording.

## Header

| key | value |
|---|---|
| `mcsmRoute` | 1; a file whose first line lacks it is not a route |
| `slice` | the slice the run played: the name of an overlay of the game folder, such as `ep201`, or else the slice's folder. A replay finds the overlay of that name in the game folder of its own computer, also for the folder of another computer that older routes hold |
| `seed` | the run's `time()` seed: `os.time` is the seed plus the game clock's whole seconds |
| `start` | how the run started (below) |
| `t0`, `frame0` | the game time and session frame count when recording began |
| `window` | the device size the run booted with, `[width, height]` (absent: 1920 × 1080) |
| `probeChunks` | probe routes only: the Lua chunks the probe ran, in first-use order (below) |
| `dusters` | `true` (the player's runs): the frames carry the renderer's Enlighten duster results (`host` `dust`, below); a player replaying the route drops its own renderer's |
| `mods` | the player's mods of the run, the lowest first, each with its `id`, `version`, `hash` of its files and `options`; absent without mods |

- Runs with no route to take a seed from (captures, headless tools, tests, new-game corpus recordings) use the fixed seed 1793318400.
- The seed is never 0: the exe's `time()` never returns 0, and seed 0 leaves the engine RNG in its all-zero state; see [lua-runtime](../telltale/lua-runtime.md) "The all-zero state".

### start

| `kind` | fields | boot |
|---|---|---|
| `episode` | `choices` (`random`, `A`, `B` or `save`: which earlier episodes' choices the game reads), `choicesAsked` | a new game of the slice's episode |
| `continue` | `save` (a bundle name, optional) | the game's Continue |
| `load` | `bundle` | loads that game-save bundle |
| `debug` | `script`, `command` | a shipped debug-menu entry |
| `treehouse` (or none) | — | the plain boot of a scene slice |

- `store`: the path of a read-only copy of the user store the run booted on, taken at its start (`$MCSM_DATA/saves/snapshots/<stamp>`); a replay reopens that copy instead of the live store.
- A run with saves turned off records no `store`, and a replay of a route without a `start` keeps the store in memory.
- An `episode` start records the choice set the game actually read in `choices` and the one asked for in `choicesAsked`, so a replay takes the same set.

## Frame lines

Each line is the frame's input, applied before that frame's tick.

| key | value | when present |
|---|---|---|
| `dt` | the frame's game dt in seconds | always |
| `window` | `[width, height]`: the device size, changed since the last frame | on a resize |
| `focus` | true: the game takes input this frame (the input gate) | while focused |
| `god` | true: god mode | while on |
| `godNoMash` | true: god mode leaves its "Enable God Mode" pref off this frame (a struggle played by the patient autopilot, [runtime](../../areas/runtime.md)) | while on |
| `cursor` | `[x, y]`: the host cursor in normalised render-area coordinates, top-left origin | while the host has one |
| `keys` | the held keys as Windows virtual-key codes, sorted | while any key is held |
| `pad` | the pad state (below) | once the host has reported a pad |
| `events` | the input events the host posted before this frame (below) | when any |
| `host` | the host's changes to the game since the last frame (below) | when any |
| `ui` | the UI widgets' input before this frame, each `[screen, item, action, value?]` (`UiEvent`), delivered at the frame's input step | when any |
| `probe` | the calls before this frame that no input made: a probe's (below), or `["answer"]` for each time that a run ahead of the player asked the dialog menu for its first answer | when any |

- A replay sets focus, god mode, `godNoMash`, cursor and keys from each line (absent means off or none).
- A replay sets the game's device from `window`, and the player renders at that window's screen while the route lasts ([player](../../areas/player.md) "Recordings and replays").
- A frame line without `pad` leaves the pad as it was.

### events

Each posted event is `{code, type, x?, y?, controller?, agent?, targets?}`:
- `code` and `type`: the engine input event's code and type;
- `x`, `y`: normalised render-area coordinates, written when not 0;
- `controller`: written when not −1;
- `agent`: the event's agent by name, found again in the replaying game's scenes;
- `targets`: the lower-cased names of the only input mappers that see the event.

### pad

- `[buttons, pov, lx, ly, rx, ry, z]`, plus a trailing 0 when the pad is not an Xbox pad.
- The shape is DirectInput's `DIJOYSTATE2` for the Xbox 360 pad the exe's enumeration takes; the exe's poll turns its changes into input events. [EXE 0x576f20, 0x576370]
- `buttons`: bit n is DirectInput button n (0 A, 1 B, 2 X, 3 Y, 4 LB, 5 RB, 6 Back, 7 Start, 8 left stick, 9 right stick).
- `pov`: the hat in hundredths of a degree clockwise from up, or −1 when centred.
- `lx`, `ly`, `rx`, `ry`: the sticks, 0–65535 with 32767 at rest, y growing downwards.
- `z`: both triggers on one axis, 0–65535 with 32767 at rest, the left trigger pushing it up and the right one down.
- Missing trailing entries read as at rest.

### host

The host's changes to the game outside its input, in the order made; a replay makes them again before the frame.
- `[kind, agent, entry?]`: a touch, where the player's copy of the game made a property view (`view`) or an agent set (`set`) on a read; `entry` is the entry index.
- `{renderQuality: n}`: a Render Quality change to level n.
- `{pref: key, value: v}`: a graphics pref the player set (null: removed).
- `{dust: [scene, light, system, at, words]}`: an Enlighten duster pass's result the sim took, the light's visibility words (base64) for one system, dispatched at update `at` ([s2/enlighten](../s2/enlighten.md) "The duster pass"); the replay gives the session these words, so its Enlighten shadows are the recorded run's on any GPU, or headless.
- `{dust: [scene, light, system, at]}`: a duster pass's result with the same words as the last `dust` of its scene, light and system in the route; the replay gives the session those words again. A route recorded before this form has the words in every result.

## Probe routes

`episode_probe --record=<route.jsonl[.gz]>` records a headless driver's run so the corpus and the player replay it exactly.
- The start is `{kind: episode, choices}` for a new game, or `{kind: debug, script, command}` for a debug entry.
- Every Lua chunk the driver runs (reads included) is interned once in the header's `probeChunks`.
- A frame line's `probe` lists the driver's calls made before that frame, in order:
  - an integer `i`: run `probeChunks[i]` in the game's Lua state;
  - `["select", instance, choice]`: select choice `choice` of dialog instance `instance` directly.

## Route hash

- A route's hash after a line is 64-bit FNV-1a over the line's UTF-16 code units and then a line feed (10): from h, each unit c gives h = (h xor c) · 0x100000001b3, and the line end gives h = (h xor 10) · 0x100000001b3.
- The hash starts at 0xcbf29ce484222325 and runs over the header line first, then each frame line as written.
- A snapshot names its route by the hash after the header and its first `frames` lines ([snapshot](snapshot.md)).
