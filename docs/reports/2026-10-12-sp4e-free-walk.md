# SP4e: free walk (2026-10-12 – 2026-10-13)

The treehouse free walk runs on S1's own Lua: Jesse walks the walk boxes with WASD and Shift, the reticle's verb icons use the chests and the trapdoor, and the use chain runs on into cs_letsRoll and cs_forestWalk. The user's play tests of the whole treehouse added a second half of fixes, each from exe research. Plan: `docs/superpowers/plans/2026-10-12-sp4e-free-walk.md`; research: `research/2026-10-12/sp4e/REPORT-{freewalk,dlgnodes,property-restore,agent-duplicate,pause,style}.md`, `research/2026-10-13/REPORT-text2.md`; status: `docs/memory/status-sp4e.md`; facts: `docs/formats/engine-api.md`, `visual.md`, `dialog-runtime.md`.

## Result

- **Free walk** (Tasks 1–7):
  - walk boxes (the exe's FindTri, nearest and down-ray, portal A* with the line-of-sight prune and the one fallback retry);
  - PathTo and the PathMover (−549, the length-1 looping controller, kill on arrival);
  - the WalkAnimator (measured velocity drives the walk clip, LookHere, Ver2 base layers, randomized idles);
  - NavCams (track solver, damping);
  - triggers (box overlap with an inside list);
  - "Runtime: Visible" → SetVisible;
  - selection listings;
  - DlgCollectNodesOfType;
  - input scripts with hold/move/aim.
  - Evidence: `free_walk_data_test`, plus a scripted player capture (`/Volumes/external/mcsm-data/captures/sp4e-freewalk`).
- **Play-test fixes**, user reports → research → failing test:
  - **Values and cameras:**
    - transient (0x100000) chore values in the agent's E, restored at the chore's end (Axel visible again);
    - the Chore camera layer with its render skip (no one-frame camera pops).
  - **Pause menu:**
    - scene time scale through the controller root;
    - AgentDuplicate and per-scene agent names (the menu opens and closes, and the game freezes).
  - **Moods:** style idles (style guides read losslessly; faces keep their mood across chores).
  - **The dragon costume:**
    - the "Scene: Location Info" key callback (clips' persistent attach tracks);
    - the targeted-blocking gate reading the live attachment;
    - unknown attach targets keep the node.
  - **Wings and joints:**
    - skeleton joints blend from their current value, so the wings hold between clips;
    - FadeIn restarts at 0 (style crossfades).
  - **Hints:** Text2 dialog text, so the tutorial hints show ("Use the mouse to look around and WASD to move.").
  - **Smaller fixes:**
    - the host mouse with input scripts;
    - OS pointer warps;
    - no music from unopened scenes;
    - AgentGetAttachments returns {};
    - PropertyHasKeyCallback's two-argument form.
- **Slice:** adds the pause menu's widget templates, the style guides and their idle chores, and `ui_notification.scene` (`RESLICE_COMMAND.txt`).
- **Regression:** compare_d1 has 31 events within a frame and the same 2 offsets as before. Its 9 "missing" are the ruled Ver2 base-layer priorities and SP4c's −500 blocker. Our extra events are the style idles and the tutorial notification. `d1_test` is green.
- **Tests:**
  - mcsm_game 264;
  - mcsm_chore 194;
  - mcsm_runtime 47;
  - mcsm_flow 105;
  - mcsm_audio 83;
  - telltale 202;
  - mcsm_convert 104;
  - tools/mcsm 60;
  - mcsm_player 39 (toolchain).
- **Open:**
  - The UI scenes are drawn as a plain overlay (panel art, inventory icons, verb glyphs), which is SP5 unless the user moves it forward.
  - The user's real-time free-walk retest.
  - 4f: the montage, the struggle and ForestStage.

## Final review

A fresh Opus reviewer read the whole branch and found nothing Critical. It raised five Important findings; all are fixed, and the fixes are in the same commit:

- **I1:** a destroyed pathing agent hung its waiter. Test: path_mover_test "destroying a pathing agent…", RED→GREEN.
- **I2:** a destroyed styled agent left its idles orphaned, and they doubled on re-create. Test: style_test "a destroyed agent's idles stop…", RED→GREEN.
- **I3:** the skeleton hold survived agent destruction. Test: engine_test "a forgotten agent…", RED→GREEN.
- **I4:** this report.
- **I5:** coverage for the path fallback and a nil PathAgentToAndWait.

Suites were green after the pass.

## Rulings (in the order made)

Each: what was decided — why — what it costs if wrong.

- Task 1: Ruling: geometry runs in float64 like the reference model (the exe's float32 would differ below 1e-6 m) — cost if wrong: a borderline FindTri/epsilon case flips
- Task 1: Ruling: SceneSetWalkBoxes writes the scene agent's "Walk Boxes" locally (creating it); the scene's boxes are read from that key each query rather than through a cached scene+0x134 — cost if wrong: none observable
- Task 2: Ruling: path movers update in the Periodic step after the subtitles and before the DlgManager (newest-first order between the Periodic objects is not traced for runtime-made PathMovers) — cost if wrong: a one-frame order difference between a path arrival and dialog/subtitle updates
- Task 2: Ruling: the path controller loops (flag 0x40 = loop, as PlayAnimation's dossier reads it), so only arrival/Stop/a new PathTo end it — cost if wrong: none (arrival kills first)
- Task 3: Ruling: the walk clip plays through a new ChoreEngine clip layer (pose + properties at the controller's time and contribution, no Mover), not a synthetic chore — cost if wrong: none for the pose; a clip's property tracks apply at the walk priority
- Task 3: Ruling: the WalkAnimator reads its keys each update instead of through key callbacks (same values; the forward clip change kills and recreates the controller as 0x6ddbb0 does); "chore-moved" is taken from this frame's chore output having a mover for the agent — cost if wrong: a one-frame difference after a key change
- Task 3: Ruling: compare_d1 now differs in the face/eyes chore_start priorities (−1001/−548 vs D1's −1000/−598): the traced Ver2 values (REPORT-freewalk Q4 correction) — cost if wrong: none for D1 frames (base layers sit under every chore)
- Task 4: Ruling: the pick keeps its per-scene walk (highest scene priority, then nearest hit) instead of a global partitioned Selectable list: with selectables-first order and the selectable-only early stop the candidates are the same; the tie-break within a priority (RF Open 4) stays nearest-hit — cost if wrong: overlapping same-priority selectables pick a different one
- Task 4: Ruling: SceneGetSelectableAgents lists newest first by reversing the scene's creation order (the list inserts selectables at its head; the "blocker*" lead run is not modelled) — cost if wrong: Lua iterating them in another order
- Task 5: Ruling: the NavCam reads its keys each update; key callbacks only for Target Agent/Node (unresolve), Reset on Activate and Animation (reload, unsettled) — same values as the exe's setters — cost if wrong: a one-frame difference after a key write
- Task 5: Ruling: the pose is written to the node at once every update, not through "<agent> - Internal NavCam controller" at the next step 16 (RF Open 5, INFERRED either way) — cost if wrong: SyncCamera (step 21) reads V one frame early, a one-frame camera lead
- Task 5: Ruling: only Track and Time are modelled (LookAt/Orbit/ScenePosition/DynamicConversation update nothing); only chore animations (an .anm "NavCam - Animation" is ignored) — cost if wrong: none on the treehouse path (only cam_reticleH/V are NavCams, both Track over chores)
- Task 5: Ruling: the six frustum planes are modelled as near/far plus the ±x/±y half-angle planes (|l.x|·cos(h/2) ≤ l.z·sin(h/2)), hfov = vfov·aspect per RF Q6; the planes' exact construction (0x8106e0 head) isn't transcribed — cost if wrong: a target at a frustum edge counts inside/outside differently
- Task 5: Ruling: Lua writes of enum value names (the "NavCam - Mode" strings) convert by the enum's name list (FromString assumed for NavCam::EnumMode) — cost if wrong: none observable (cam_nav.prop is already eAnimation_Track)
- Task 6: Ruling: trigger keys are read each update (no key callbacks); a target-name change thus only swaps the string, as the exe's — cost if wrong: none observable
- Task 6: Ruling: the overlap is our SAT (the exe's sphere pre-reject can't change a SAT result); RF Open: SAT internals — cost if wrong: a touching-faces case decided differently
- Task 6: Ruling: the D1 opening gains two log events: the f5 camera-trigger CameraPush re-announces the scene camera (Scene_OnCameraChanged, still cam_cutsceneChore: the chore's Active Camera outranks the Lua layer) and the depth chore start @-999 (animates only cam_nav_treeHouse_parent, not rendered then); compare_d1 otherwise identical — cost if wrong: Camera_OnChange callbacks see one extra call during the opening (RF Open 12)
- Task 7: Ruling: "aim" reads the game's ReticleController_GetScreenPos to compute the relative move (an input-script convenience emulating a player aiming; the engine path is still mouse deltas through CursorGetPos) — cost if wrong: none for the game; scripts are tied to the reticle's Lua API
- Task 7: Ruling: the runner's host cursor is one-shot (cleared each beforeTick) so the reticle's per-frame CursorSetAtScreenCenter warps stand; clicks no longer pin the cursor — cost if wrong: a script relying on a persistent click position re-aims
- Task 7: Ruling: PropertyHasKeyCallback(set, key) with ≤ 2 arguments = any callback on the key (0x749c00 → 0x428910 with a null fn) — fixes the triple depthShowExit start at the reveal — cost if wrong: none (traced)
- Task 7: Ruling: the player draws ui_reticle's mesh agents as marks (rings/boxes); UI scenes are not rendered in 3D (no UI .fscene) — cost if wrong: the reticle looks schematic until UI scenes render
- Task 7: Ruling: a transient key is kept in E exactly while some chore outputs it with contribution ≠ 0 (the exe keeps the node while registered and writes R's base into E at zero contribution — same visible value) — cost if wrong: a Lua write to R during a zero-contribution window shows a frame early
- Task 7: Ruling: the slice gains the pause menu's widget template scenes (ui_header/ListButton/ListSlider/ListToggle/popup/popupButton (+Big), ui_tooltipDisplay) — the pause-menu scene addition the user approved in 4d-2 is unusable without its Clone templates; ui_navHelp_button.scene does not resolve in S1; command in /Volumes/external/mcsm-data/converted/s1/slices/RESLICE_COMMAND.txt — cost if wrong: a larger slice
- Task 7: Ruling: Exchange/Chore dialog nodes are not bound to the bottom scene before Play; Chore::Play's first-agent binding applies instead (the same scene in the treehouse except while the menu hides the game scenes) — cost if wrong: a cutscene started while the menu is open would pause
- Task 7: Ruling: SP3b's 'released to rest' engine tests contradict REPORT-property-restore Q6b (0x68cf70: w = 0 holds, blend from current) — rewrote them to the exe rule and made the engine hold per-agent current joints — cost if wrong: props without base layers keep stale poses instead of rest. db27cbf
- Task 7: Ruling: the dragon costume's capture/footage check is visual (hat on Reuben in every _11/_12/_19 frame; footage shows it on through the walk-off) plus the headless hat-to-head distance (< 0.6 m, 129.5–175 s) — no frame registration — cost if wrong: a small offset of the hat would go unnoticed
- Task 7: Ruling: dirty dialog texts resolve at the render step for shown agents of shown active scenes (the exe's per-frame caller 0x6d2760 is INFERRED) and synchronously in TextGetExtents; a name not found takes no context id here (the exe takes one before the lookup) and TextGetWidth/Height(str) don't re-dirty — cost if wrong: dialog instance ids drift by one per unresolved name, case scripts run a frame earlier/later
- Final: Ruling: AgentStyle.dispose runs each owner's removal before disposing (the exe's destruction removes the agent's controllers, 0x95f260 → Style::RemoveController), so "Style Idles On" turns false in R and a re-created agent's next style chore re-applies — cost if wrong: a re-created agent keeps idles off until a style chore writes Idles On again
- Final: Ruling: (declined) A* seeds next = start tri, so a first-level failure falls back into the start tri — matches the research's reference model; stands — cost if wrong: a failed path stops in the start tri instead of an adjacent one
- Final: Ruling: (declined) same-named agents of different scenes share one name-keyed props set X — predates SP4e; stands until a per-scene agent props design is needed — cost if wrong: a Visible/Location Info write reaches both (the pause menu's duplicates)
- Final: Ruling: (declined) the macOS pointer warp uses the first screen — manual-test only; stands — cost if wrong: the warp lands on the wrong monitor on multi-monitor setups
- Final: Ruling: (declined) choreLayer() per-call cost — not a correctness issue at the slice's scale — cost if wrong: frame time

## Deferred minors

- base layers and style idles never bind to a scene (Chore::Play binding reads raw chore agent names, not remapped) — they don't pause
- PathAgentDoesPathReachDestination always true (compares the snapped end with itself); unused by S1's Lua
- the chore-attachment listener detaches on an unknown target (the key callback and AgentWorld keep the node) and applies Location Info twice
- key callbacks of setUpAgent/AgentText/NavCam/Scene Time Scale pile up on name-keyed props across re-creations (Visible/Location Info guard alive)
- the PathMover samples relativeNode on the WalkAnimator's controller time, not a private dt'-advanced controller (equal for S1's constant-velocity walk clip)
