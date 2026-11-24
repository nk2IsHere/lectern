# Debug dumps, issues and frame recordings

The player's debug tools write what a run looked like at a moment: an F12 dump (state, screenshot, route), an F7 review issue beside a dump, and an F6 frame recording.
`apps/mcsm_player/lib/src/app/debug/dump.dart` writes dumps, prismarine_debug's `issue.dart` and `review_view.dart` issues (with the README's replay lines from `debug/issue_replay.dart`), its `glitch_catcher.dart` the shown frames and `debug/frame_recorder.dart` frame recordings; `packages/mcsm_game/tool/route_check.dart` reads a dump's `state.json` and route.
How the tools are used is in [player](../../areas/player.md) "Debug tools".

## The run folder

A real-time run writes into `$MCSM_DATA/runs/<yyyymmdd-hhmmss>/`:

| path | what it holds |
|---|---|
| `route.jsonl` | the run's recording ([route](route.md)) |
| `trace.jsonl` | one line per tick for diagnosis (times, window and game focus, keys, cursor, the player agent, the camera) |
| `events.jsonl` | the game's event log, rewritten every 10 s |
| `dumps/<n>/` | F12 dumps and saved issues, numbered from 1 |
| `saves/<n>/` | F5 debug saves: `save.json` and `route.jsonl` (below) |
| `frames/<n>/` | F6 frame recordings, numbered from 0 |
| `snapshots/` | state snapshots ([snapshot](snapshot.md)) |
| `caught/`, `caught.jsonl` | `--catch=on` glitch sheets and one line per catch |

## Dump folder (`dumps/<n>/`)

| file | what it holds |
|---|---|
| `state.json` | the game's state at the dump's frame (below) |
| `screenshot.png` | the frame re-rendered from game state, 1280 wide in the window's shape; on a frame held by RenderDelay, the window's image instead |
| `route.jsonl` | the run's route up to the dump |
| `README` | the command that reproduces the moment: `prismarine run --app=apps/mcsm_player -- --route=<dir>/route.jsonl --start-at=t:<time>`, and the slice |
| `shown_<k>_f<frame>.png` | the newest eight frames of the history ring as the window was given them, `k` = 0 the newest, `<frame>` the game frame (640 × 360) |

- `--dump-at=<t>` writes the same folder without a screenshot at the frame that reaches t.
- The shown frames exist because the screenshot is re-rendered: a glitch on the GPU or in compositing shows only in them.

### state.json

| key | value |
|---|---|
| `time`, `frame`, `clock` | game time, session frame count, game clock |
| `focused` | whether the game takes input |
| `cursor`, `hostCursor` | cursor 0 and the host's cursor, normalised render-area coordinates |
| `cursorHidden` | whether the game hides the cursor |
| `keysDown` | held keys as Windows virtual-key codes |
| `rollover` | the rollover agent's name |
| `camera` | the camera director's current camera agent |
| `scenes` | every scene: `name`, `active`, and for an active one `hidden`, `renderPriority`, `timeScale`, `time`, `agents` (a count), `camera` |
| `bottomScene` | the bottom scene's name |
| `chores` | every playing chore: `name`, `time`, `length`, `priority`, `contribution`, `looping`, `paused`, `sceneScale`, `agents` |
| `agents` | every live agent of the active scenes: `name`, `scene`, `hidden`, `position`, `rotation` (x, y, z, w; four decimals, Telltale frame), `attachedTo` when attached |
| `log` | the last 300 event-log lines |
| `notes` | when set: the debug speed, `debug-paused`, an issue's note |

## Issue (`issue.json`)

Saving a review (F7, then ⌘S) writes an F12 dump whose screenshot is the first marked frame, then into the same folder `issue.json`, each marked frame as `frame_<frame>.png` and `frame_<frame>.marked.png`, and README lines per marked frame.

- `issue.json` is `{note, openedAt, ring: {width, height}, frames}`; `note` joins the frames' notes, `openedAt` is the game time the review opened, `ring` the history frame size.
- Each entry of `frames` (oldest first; the shown frame when none is marked):
  - `frame`, `t` (game time), `wall` (the player's clock), `offset` (seconds before the review opened, ≤ 0), `scene`;
  - `render`: what the 3D frame was drawn with: `eye`, `target`, `fovY`, `near`, `far`, and the scene fog's `fogOn`, `fogNear`, `fogFar`;
  - `note`, `image` and `marked` (the two PNG names);
  - `marks`: `[{tool, points, label?}]`, `tool` one of `point`, `arrow`, `pen`, `box`.
- A mark's points are `[x, y]` fractions (0–1, four decimals) of the 16:9 frame, x to the right and y down; a point mark's `label` is its number.
- The README lines give, per marked frame, the commands that re-render it at full quality (`--capture=<dir>/full --at=<t>`) and write its state (`--dump-at=<t>`), both replaying the dump's route from 3 s earlier.

## Debug save (`saves/<n>/`)

- `save.json`: `{label, t, frame, scene, slice}`; `label` is `<scene> <t> s (<run> #<n>)`.
- `route.jsonl`: the run's route up to the save.
- `store/`: the moment's game save (`bundles/_mcsm_moment.bundle.json`), the start a load falls back on when the route no longer replays: `{kind: load, bundle: _mcsm_moment.bundle, store: <save>/store}`.

## Frame recording (`frames/<n>/`)

F6 (or `--record-frames=<t>[:<s>]`) records about 2 s of wall-clock time.

- `NNNN.png`: each painted frame, half the presented size and at most 1280 wide, RGB; `NNNN` is the record's `n`, zero-padded to four digits.
- `NNNN.ui<i>.png`: each UI scene drawn over that frame, from its own surface, in draw order, RGBA with straight alpha.
- At most 240 images are kept per recording; later frames are logged without one (`pngDropped`).
- `frames.jsonl`: one line per applied game frame.

### frames.jsonl

| key | value |
|---|---|
| `n` | the record's index in the recording |
| `frame`, `t` | game frame and game time |
| `dt` | the frame's game dt (after debug speed and pause) |
| `wall` | the frame dt from the wall clock, as the exe computes it [EXE 0x5ab110] |
| `presented` | false while RenderDelay holds the frame |
| `painted` | true when the frame was painted |
| `png` / `pngDropped` | the frame's image name, or true when the image limit dropped it |
| `paced` | true when the paint repeated a frame for pacing |
| `paintMismatch` | object id → packed keys whose material value differed at paint time |
| `camera` | `agent`, and `eye`, `forward`, `up`, `fovY` (degrees), `near`, `far` |
| `exposure` | the look's exposure |
| `renderQuality` | the Render Quality level the look drew (0 the top) |
| `lights` | every light: `name`, `type`, `on`, `groups`, `color`, `final`, `intensity`, `dimmer`, `diffuse`, `pos`, `dir` |
| `objects` | every shown look object in the camera's view, lightmapped sets excluded (below) |
| `shadow` | the shadow pass as painted: `count`, `casters` (atlas tile order), `drawn`, `dir`, `intensity`, `fits` (caster → `min`, `max`, `near`, `far`) |

- Numbers are rounded to five decimals; positions and directions are in Telltale's frame.
- Each `objects` entry holds `agent`, `group`, `lightmapped`, `center`, `radius`, `reused` (the light solve was reused), `prevSlot0`, `probe` (`cell`, `at`), `slots` (`[{light, fade, lit}]`), `sh` (the SH coefficients), `shMin`, `shadowLight`, `packed` (constant name → value packed for its materials), and:
  - `mismatch`: packed keys whose value differs from what the object's materials hold (another writer);
  - `sharedWith`: other objects (`<agent>|<group>`) that use one of its materials.
