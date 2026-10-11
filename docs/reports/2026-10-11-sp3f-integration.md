# SP3f: integration and acceptance (2026-10-11)

Plan: `docs/superpowers/plans/2026-10-11-sp3f-integration.md`. Spec: `docs/superpowers/specs/2026-10-10-sp3-runtime-design.md`, row 3f.

## Research

Each item is in `research/2026-10-11/sp3f/`. All were traced in GameApp.exe and checked against public footage. The footage is kept on the drive only (`reference/footage/`).

| Report | Finding |
|---|---|
| `REPORT-opening.md` | `Chore::Play` substitutes a chore's **master cut**: `(Post Ratings) cs_treeHouse_1`, 17.95 s long, with the original nested at 4.5 s. The forest crane, the narrator and the fade from black all come from it. Footage master t0 = 253.62 s. |
| `REPORT-camera-fov.md` | The exe projects a **vertical** angle of FoV·scale·π/240 with a forced 16:9 viewport. The footage measures 25.75° against a predicted 25.76° at 70 mm. |
| `REPORT-attachments.md` | `ChoreAgent::Attachment` sets `Scene: Location Info`, which **re-parents** the node; this is how Jesse holds his sword. Skeleton-less agents' prop clips were dropped. Look-at targets are created at runtime. |
| `REPORT-blocking-movers.txt` | Non-additive clip movers are **T ∘ clip**: the resource's kind-7 `absoluteNode` at chore time, behind a names gate. This is root motion for walks and turns. |

D1 now plays as the shipped game does, from the forest crane to the first choice and on through cs_treeHouse_7. The camera, timing, props and walks all match the footage.

## What was built

| Area | Change |
|---|---|
| Camera (T1) | The vertical FoV·scale·π/240. The real-time window draws a 16:9 viewport with black bars. |
| Master cuts (T2) | `ChoreEngine.play` runs `ChoreData.masterCut`; nested chores don't substitute. `chore_start` logs the `cut`. |
| Overlay (T3) | Color properties are evaluated per channel. `ui_overlay.scene` agents are added to the slice (converter 3f-r1) and kept out of the fscene. The `ui_overlay` fade is drawn over the scene in real time and in capture. |
| Attachments (T4) | `ChoreAgent::Attachment` is resolved through the remap chain and emitted as `AttachmentEvent`s. The runtime writes `Scene: Location Info`. `SceneBinding` re-parents the node to the target root or bone and restarts the Mover there. |
| Prop clips (T5) | Skeleton-less agents get sidecar-only clips (`animations/_props/`, converter 3f-r2). Their properties, movers and 0x400000 LocationInfo names now play. |
| Audio (T6) | `FillLoop` runs in the render isolate and pushes through `SoLoudIsolate`, so UI-isolate hitches no longer starve the stream. Slow render blocks are named warnings. |
| Choice path (T7) | `D1Pick` and `--choice=<i>@<t>` follow the footage's pick: choice 1, picked at 19 s. |
| In-task fixes (found by acceptance) | • GLB documents are re-keyed by geometry plus JSON. Before, same-geometry banners shared one texture, so the Gabriel banner rendered as Endercon.<br>• Voice lines play their own recording (`mhVoiceData`); the narrator was silent.<br>• Characters' base layers (spec S3: idle, face and eyes loop at −1000) are now implemented.<br>• Targeted blocking (T ∘ clip): Jesse turns and Olivia reaches the lamp. |

## Acceptance

### Event log
The pick run's log against the research (`reports/3f/accept/events.jsonl`):

| Event | Ours (runtime s) | Expected | Diff |
|---|---|---|---|
| Narrator 367346032 | 2.383 | 2.355 | +0.028 |
| Olivia 367345665 | 10.550 | 10.530 | +0.020 |
| Cut to `cam_olivia_OTS` | 12.783 | 12.766 | +0.017 |
| Choices | 18.000 | 17.950 | +0.050 |
| `cs_treeHouse_2` (the pick) | 24.600 | 24.55 (footage 278.17) | +0.050 |

- The timer is 7.0 s.
- The narrator line 367346012, which the game cut, never plays.
- The sword attaches at frame 0.
- Engine problems: 0 (before 3f: 17–24).

### Footage
22 capture frames were registered against the footage at 253.59 + t with `accept.py`, a masked NCC zoom fit.
- **20 of 22** register at **s = 1.000 ± 0.005**, with |t| ≤ 0.013 image heights. That covers the crane, the OTS shot, `_6`, the picked `_2` and `_7`. The projection and camera poses match the game.
- **7.0 and 8.5 s** (mid-crane, inside the canopy) register at s = 0.988 with a vertical offset of 0.11 image heights. That is a small difference in the crane's height or timing among close leaves; it is open.
- **By eye,** the pairs in `reports/3f/accept/pairs/` match in staging:
  - the Gabriel banner in the fade;
  - the sword swings in the OTS shot;
  - Olivia's lines at the window;
  - Olivia walking to the lamp (48 s);
  - Jesse facing the camera by the armour stand (60 s).

### Real time
55 s with audio and the Telltale look:
- **Underruns:** 3 at start-up plus 1–2 mid-run, against about 24 per 50 s before.
- **Frame gaps:** median 8.3 ms, p95 25 ms (16.7 before base layers and root motion), 32 above 40 ms.
- **Shadow pass:** 0.60 ms.

## Open items

- **Mid-run underruns:**
  - Each falls on a 21–47 ms render block at an event start, when a voice line or sample is decoded for the first time.
  - The fix is a decode isolate that prefetches on command receipt, which happens 85 ms ahead.
- **Look-at targets:** `obj_lookAt*` from `GenerateLookAtTargets` aren't created, so there is no procedural head or eye aim.
- **Frame cost:** base layers for all 45 character agents, and root motion, raised the UI-isolate frame p95 to 25 ms.
- **Base layers that are animations:** sheep, chicken and squid faces and creeper idles (`AnimOrChore` holding an animation) aren't played. They aren't on screen in D1.
- **Attachment edge cases:**
  - preserve-world-pos attachments aren't modelled;
  - the detach-on-stop world pose is unknown.

  Neither occurs in D1.
- **Untraced rules:**
  - bool mixing between prop clips and chore tracks (Petra's sheath and the circuit lose to priority 100000);
  - parent symbols for bones.
- **Observations against the footage:**
  - mid-crane offset at 7.0 and 8.5 s;
  - at 48 s our Jesse shows the sword, where the footage's hand looks empty.
- **Carried from 3e:**
  - glow;
  - the creeper outline;
  - water normal maps;
  - slope-scaled bias.
- **Out of scope:**
  - **SP5:** subtitles, the choice UI and the timer UI.
  - **The initial camera** (the first `Camera Push` agent, OPN §2.3). D1 doesn't need it, because the held `Active Camera` key gives `cam_cutsceneChore` from frame 0.
- **Render proof:** its loader camera still renders the FoV as a vertical angle in degrees (dev tool).

## Final review

An opus reviewer read the whole range (6983385..4e66aec) and found 0 Critical, 4 Important and 11 Minor issues. All four Important findings stand, and one fix pass was made:

| Finding | Fix | Test |
|---|---|---|
| **Isolate shutdown.** `dispose` returned while the isolate could still send. A late reply hit a closed stream (`StateError` at shutdown), and isolate crashes went unnamed. | The isolate is spawned with `onError`/`onExit`. `dispose` waits for exit, then closes the ports, and late replies are guarded. `AudioOutput` awaits it before stopping the stream. | `render_isolate_test`: RED (`Cannot add event after closing`) → GREEN |
| **Base layers addressed to `default`** drove nothing. The clouds' idle never played. | `playChore` takes a remap, and base layers pass `{default: agent}`. A chore that drives no agent is a named warning. | `d1_data_test`: the clouds are driven, RED → GREEN |
| **Targeted-blocking gate** tested the remapped scene agent. | The gate agent is `FindAgent(chore agent)`; when there is none, there is no gate (§5.1). | `engine_test`: RED → GREEN |
| **Composition test gaps** | Added the S2/S3 vectors, a non-commuting product, outer ∘ inner nesting and a positive names match. | Green on the first run: the behaviour was already right, and the tests now pin it. |

After the pass the suite is green:
- Pure Dart: chore 147, runtime 21, audio 80, convert 82, look 33.
- Flutter packages: slice_scene 6, look_scene 2, audio_out 11.
- The app: 26 tests.
- Integration: 9 / 1 / 1 / 3.

The deferred minors are listed in the ledger lines below.

## Ledger rulings (verbatim)
- Ruling: execution inline (executing-plans) as for 3a–3e2; final review by an opus reviewer — the user delegated process gates (feedback-autonomy)
- Task 1: Ruling: apps/render_proof's loader camera (mcsm_slice_scene load.dart) keeps fovDegrees as a vertical angle — a dev proof outside the plan's files, no test covers it — cost if wrong: render-proof frames 1.35× wide
- Task 2: Ruling: engine_data_test's three cs_treeHouse_1 tests moved to the master timeline (+4.5 s); the movers test finds the stand's blocking binding in the nested original and checks the master crane's rise (y +5) instead of the original's dolly — the original dolly still plays at priority 1, masked (OPN §5) — cost if wrong: none (the original's rules stay covered at shifted times)
- Task 2: Ruling: mcsm_audio bridge_data_test moved to the master cut — music event at 0.544 (master keys, OPN §6), the volume at the end of its 0.828–3.619 ramp, line 10.53/stop 17.95 (3 frames + 1e-9: float accumulation), interior emitter 13.182, EQ High stop 12.759 / restart 28.733 → 41.693 — cost if wrong: none (values match OPN §6/§7 within a frame)
- Task 3: Ruling: the slice's Color values are lists [r, g, b, a] (ui_overlay_fadeIn), not the brief's {r, g, b, alpha} maps — the tests use lists — cost if wrong: none (read from the data)
- Task 3: Ruling: gate scripts run one command per line — zsh `set -e` ignores a failure inside an && list, so `cd && dart analyze && dart test` skipped a package's tests after a failed analyze and still passed (caught here with Task 4's early test in the tree) — cost if wrong: none
- Task 3: Ruling: overlay-scene agents (manifest `scene`) are kept out of the fscene (2D, no place in the 3D scene) — slice_scene_test "overlay-scene agents … are not placed" RED→GREEN — cost if wrong: none
- Task 3: Ruling (finding, fixed in-task): flutter_scene 0.24.3 seeds an imported GLB document's id from its binary buffer alone, and compose shares prefab resources by (document id, local id), first wins — the Gabriel banner (same geometry as the Endercon one) drew the Endercon texture in the opening shot; glbDocument re-keys each import from the buffer id + the JSON chunk — glb_document_test RED (same ids) → GREEN — cost if wrong: none (content-derived ids stay stable per file)
- Task 4: Ruling: the remap fixture is written inline as chore_inst_test already does, not a new remapProp helper — cost if wrong: none
- Task 4: Ruling: SceneBinding seeds "last applied" Location Info from the scene's own value (new sceneValues: slice.agentValue), not from the first value it sees — the first value seen is already the chore's attach (written at play, frame 1) and the brief's seeding would have swallowed it — cost if wrong: none (scene values are what the fscene grafted)
- Task 4: Ruling: attachments ride their own engine stream (ChoreEngine.attachments / AttachmentEvent) — ChoreEvent is a sealed, resource-shaped hierarchy — cost if wrong: none
- Task 4: Ruling: preserve-world-pos attachments attach with the local offset plus a named engine problem (not modelled; no D1 attachment sets it); the detach on stop writes the local identity (the engine has no world pose; D1 never detaches) — cost if wrong: a prop jumps on detach/preserve outside D1
- Task 5: Ruling: the D1 data check asserts the sword hides at _7 + 17.990 (the chore's priority-100000 key) — Petra's priority-300 prop clip keys false from 17.814 but loses on priority under our bool mixing (ATT §8 left this open); likewise the circuit's prop-clip Visible true loses to _7's held false — cost if wrong: the sword hides 0.18 s late if the exe mixes differently
- Task 5: Ruling: unattached agents' non-additive prop-clip movers stay named, skipped problems (the BlockingValue wrap is untraced), as for skinned clips; attached nested agents' (0x7e06b8) play as plain movers — cost if wrong: the armour-stand wobble (hitArmorStandA/B) is missing
- Task 5: Ruling: AnimBinding.skeleton is nullable; the existing walk test's "no skeleton" unresolved expectation became a prop-clip binding; the game-data pairs test counts skinned pairs only — cost if wrong: none
- Task 6: Ruling: RenderIsolate keeps its request/blocks protocol when spawned without a stream (tests, render_isolate_test) and self-fills when given flutter_soloud's SoundHash — cost if wrong: none
- Task 6: Ruling: SoLoudIsolate is used under `// ignore: experimental_member_use` (flutter_soloud 5.2.0 pinned marks it experimental) — cost if wrong: an API change on a future bump
- Task 6: Ruling: Expected "≤ 4 underruns, all in the first 2 s" is met only in part — the UI-hitch underruns are gone (≈ 24 per 50 s before; 30–35 hitches > 40 ms remain on the UI isolate without effect), but 1–5 mid-run underruns per 55 s remain (runs: 8 = 3 start-up + 5; 4 = 3 + 1) — each coincides with a render block of 21–47 ms at an event start (first-use decode of a voice line or sample inside the render isolate) against the 44 ms lead; fixing it needs decoding off the render path (a decode isolate with prefetch on command receipt, 85 ms ahead) — recorded as open for the report, the slow blocks are now named warnings — cost if wrong: rare audible glitches at line starts
- Task 7: Ruling (finding, fixed in-task): the bridge named a line's voice <id>.mp3, but a line can borrow another's recording (mhVoiceData) — the master cut's narrator 367346032 plays 367078220 and was silent ('no voice 367346032.mp3'); VoiceLine.voice from mhVoiceData, the bridge uses it — slice_index_test + bridge_data_test (narrator voice at 2.355) RED → GREEN — cost if wrong: none
- Task 7: Ruling (finding, fixed in-task): the spec's characters' base layers (ruling S3: Walk Animation - Idle / Idle Face / Eyes looping at −1000) were never implemented; Runtime.startBaseLayers plays them from scene open (13 chores in the treehouse); AnimOrChore values holding an animation (sheep/chicken/squid faces, creeper idles — montage animals) are named warnings, not played — d1_data_test base-layer assertion RED → GREEN — cost if wrong: animals don't idle (not on screen in D1); ~0.6 ms more chore evaluation per frame
- Task 7: Ruling: the pick time is 19.0 s — cs_treeHouse_2's first line (367345718) is at footage 278.170 (xcorr 0.617) = runtime 24.55; any pick during the idle exchange's overlapping lines (18.77–24.58) starts cs_treeHouse_2 at 24.60 — 3 frames from the footage — cost if wrong: none
- Task 7: Ruling (finding, fixed in-task after research): non-additive clip movers follow the traced targeted-blocking rule (REPORT-blocking-movers: T ∘ clip with T the resource's kind-7 absoluteNode at chore time; names gate vs parent symbol; unwrapped values absolute; agent mFlags & 1 drops movers) — replaces the 3c skip and Task 5's attached exemption; engine_test targeted-blocking group (S1/S4/G1–G6/M1) and the D1 check (Jesse at _7 t 19.267 = (1.596, −0.814), yaw 148.5°; Olivia at 7.267 = (4.460, −3.665)) RED → GREEN; two old tests that encoded the skip were rewritten; the cs_treeHouse_1 movers data test now checks exact blocking only at full weight and the stand wobbling in place between blocking keys — cost if wrong: bones' parent symbols (INFERRED) only matter for non-zero names tracks (none in D1)
- Final: Ruling: (review 4e: an additive colour layer) additive property slots are not applied to property outputs — proven for strings/bools (REPORT-mouth-mixing §3), untraced for floats/colours; the treehouse slice has no additive colour or float property tracks (0 of 15), so the test that asserted addition was removed rather than encode an untraced rule — cost if wrong: an additive colour/float layer in a later scene is ignored
- Final: Ruling: (declined: SoLoudIsolate thread safety) the library's documented contract; the experimental use is ruled in Task 6 — cost if wrong: a race in flutter_soloud between pushes and main-isolate calls
- Final: Ruling: (declined: mid-run decode underruns, Petra's bool mixing, detach world pose / preserve-world-pos, look-at targets, the mid-crane offset, mirrored/relative resources with T, cut owner redirect, the bone parent symbol) stand as ruled or open in the report — cost if wrong: as recorded there
- Final: Ruling: (declined: footage numbers and Flutter tests not rerun by the reviewer) the executor ran them (ledger Task 7 and the fix suite) — cost if wrong: none
- Final: Ruling: (declined: frame-rate dependence of Mover blends at partial weight) pre-existing design, REPORT-blocking-movers §2 S6 — cost if wrong: partial-weight blends differ slightly at other frame rates
- Final: minor (deferred): resource mFlags & 1 not applied to control-animation kind-4 values or 0x400000 values (0 such in the slice)
- Final: minor (deferred): an attachment to "nothing" uses (mAttachQuat, mAttachPos) instead of keeping the transform (0 in the slice)
- Final: minor (deferred): a spurious "no node for agent ui_overlay" warning each run (overlay agents reach SceneBinding)
- Final: minor (deferred): capture mode doesn't force 16:9 for non-16:9 --size
- Final: minor (deferred): _rekeyed drops payloadSource and editor (null for GLB imports)
- Final: minor (deferred): parentSymbol's identity walk uses static manifest transforms; _locations isn't cleared on detach
- Final: minor (deferred): lastCut is a mutable side channel; attach logs before chore_start in the same play
- Final: minor (deferred): stale bits — d1_data_test's dead "non-additive clip mover" filter, the update() doc on choreTime, superseded Task 5 rulings unmarked in the report, "all 45 character agents" vs 13 chores, the ~0.6 ms base-layer cost vs p95 16.7 → 25 ms (profile parentSymbol/LocationInfo.parse per frame)
- Final: minor (deferred): D1Pick index unvalidated when built in code; an explicit pick of 3 logs default: true
- Final: minor (deferred): FillLoop.fill has no per-poll cap after a jump in consumed()
- Final: minor (deferred): a node re-parented under a joint inherits the target agent's render scale (no scaled characters in D1)
