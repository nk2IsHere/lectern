# SP4e: free walk — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A player can walk the treehouse at free walk (WASD/arrows, mouse-driven reticle), use the chests to reveal the trapdoor and use the trapdoor, reaching `cs_letsRoll` → `cs_forestWalk` on S1's own Lua — headless (scripted) and in the player.

**Architecture:** The engine parts under the game's Navigate/DirectControl/Reticle/Use Lua, each a component the exe creates from module props at agent setup and updates at its traced frame step: walk boxes and their queries; the PathMover/PathTo (step 19); the WalkAnimator (step 20) with its LookHere node; "Runtime: Visible" → SetVisible and the global Selectable list the pick walks; NavCams (step 18); triggers (step 18). The player adds relative mouse motion and draws the reticle UI from its scene.

**Tech Stack:** Dart 3.10 (`mcsm_game`, `mcsm_runtime`, `mcsm_chore`), Flutter player on flutter_scene, our Lua 5.2 VM.

**Spec:** `docs/superpowers/specs/2026-10-12-sp4-logic-flow-design.md` (plan row 4e; "Free walk (4e) and montage (4f)"). Research: `research/2026-10-12/sp4e/REPORT-freewalk.md` (cited RF §Qn), `research/2026-10-12/sp4d2/REPORT-input.md`, `research/2026-10-12/sp4d/REPORT-api-rest.md` (D3, D6).

## Global Constraints

- Data output only under `/Volumes/external/mcsm-data/`; never touch other files on that drive.
- Never commit game files or anything extracted or derived from them.
- Flutter builds and tests only on `/Volumes/mcsm-toolchain`; pure-Dart packages run `dart test` in the repo.
- Fidelity to GameApp.exe beats convenience; behaviours cite `[EXE 0x…]`/RF; deviations are ledgered rulings.
- Lua sees silent failures (nil/""/nothing); no Dart exception leaves a binding or the frame.
- Commit messages end with `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`; explicit paths; local merges only.
- Arithmetic that the exe does in float32 stays float32 (`f32`, `Vec`/`Quat` in `math3d.dart`).
- The slice ends at `LoadScript("ForestStage.lua")` for 4e; ForestStage and the montage are 4f.

## Review Focus

1. **A path that fails** (target off the box, disabled tris): PathTo returns nil, waiters don't hang, the fallback retry to the closest tri runs once (RF Q1 step 6). Tested in Task 2.
2. **Holding two opposite keys / releasing one of a pair** zeroes that axis (Navigate.lua) and the walk animator fades out cleanly with no NaN when velocity is 0. Tested in Task 3.
3. **A use while walking** (DirectControl input during PathAgentToAndWait): a direction key stops pathing and the waiter resumes (Kill). Tested in Task 2.
4. **Agents created at run time and attached** (cam_reticleH/V, proxies, dots) get world transforms through their parents. Tested in Task 5.
5. **Trigger targets that change or are destroyed**: no Exit on destroy/RemoveAll, a target-name change keeps the old entry (RF Q6b edges). Tested in Task 6.

---

### Task 1: Walk boxes — the model and its queries

**Files:** Create `packages/mcsm_game/lib/src/walk_boxes.dart`; modify `lib/src/session.dart` (scene "Walk Boxes" key → the scene's boxes); bindings in `lib/src/api/pathing.dart` (new; move the path stubs out of `rest.dart`); tests `test/walk_boxes_test.dart`, `test/walk_boxes_data_test.dart` (slicedata).

**Interfaces — Produces:** `class WalkBoxes { static WalkBoxes? load(Map json); int findTri(Vec p); (Vec, bool) closestInTri(int i, Vec p, double r, {bool insideOnly}); Vec? nearest(Vec p, double r, {bool includeDisabled}); Vec? downRay(Vec p, double height); WalkPath? path(Vec start, Vec end, {double r = 0}); void disableTri(int i, [bool on = true]); void enableAll(); }`, `class WalkPath { final List<Vec> points; double get length; Vec sample(double d); final Set<int> tris; }`; `GameSession.walkBoxesOf(GameAgent a)` ("Walk Animator - Walk Boxes" if it loads, else the agent's scene's "Walk Boxes" handle).

- [ ] **Step 1: failing tests.** Synthetic: a unit square of 2 tris + a disconnected tri; FindTri inside/outside/disabled-ignored; closest_in_tri candidate rule (−1e-5); flag 0x40 for a degenerate tri (dot ≥ 0.99999); nearest skips 0x60; downRay with height 1 slides to the nearest edge point in XZ and keeps tri 0's seed quirk; path in one tri = one segment; across tris = A* + LOS prune; unreachable end → fallback to the closest tri's point; SampleAtDist clamps. Data (treehouse `json/wbox`): 19 tris, 20 verts, y = 16; Jesse's free-walk position (1.648, 16.004, 0.479) is in tri 0; the trapdoor use position (0, 16, −0.4) path length 1.8676 ± 1e-3 (RF Q1 [model]); `WalkBoxesPosOnWalkBoxes` of an off-box point returns an on-box point.
- [ ] **Step 2: run** `cd packages/mcsm_game && dart test test/walk_boxes_test.dart` — FAIL.
- [ ] **Step 3: implement** per RF Q1 (load stored normals/offsets/scales, rebuild adjacency in both orientations, border edges keep the file value; equal-f nodes dropped in A*; PathTo r = 0) and the bindings WalkBoxesPosOnWalkBoxes (always a Vector3; (0,0,0) without boxes), WalkBoxesValidatePosition, WalkBoxesDisableTri/EnableAll, PathAgentGetWalkBoxes, SceneSetWalkBoxes (writes the prop).
- [ ] **Step 4: run** — PASS; whole package green.
- [ ] **Step 5: commit** `sp4e: walk boxes — the model, nearest/down-ray/FindTri, portal A* with the LOS prune, the queries`.

### Task 2: PathMover and PathTo (frame step 19)

**Files:** Create `lib/src/path_mover.dart`; modify `session.dart` (the PathMover is a Periodic, frame step 19: newest runtime objects first in the Periodic list — run path movers before the DlgManager and ledger the order), `api/pathing.dart`; tests `test/path_mover_test.dart`.

**Interfaces — Produces:** `class PathMover { PathMover(GameSession s, GameAgent a); Controller? pathTo(Vec target); void stop(); bool get isPathing; double speedScale; void update(double dt); }`; `GameSession.pathMover(GameAgent a)` get-or-create.

- [ ] **Step 1: failing tests** (fixture walk box + a walker agent with a forward clip velocity 2.0): PathAgentTo returns a controller table (priority −549, length 1.0); positions advance by `vel.z · dt · scale` along the path; facing slerps by `min(dt·12.5, 1)`; arrival: the frame after `dist ≥ length` the controller is killed and `PathAgentToAndWait` resumes inside the step, no move that frame; `PathAgentStop` kills (waiters resume); a new PathTo replaces the old (Kill); PathAgentGetUsePosition = `t.pos + n(t.q·UseDirection)·(rA + rT)`; Get/SetSpeedScale get-or-create (default 1.0); PathAgentFacePos instant horizontal snap; PathAgentIsPathing; PathAgentDoesPathReachDestination; GetPathDistanceRemaining; "Enable Pathing" false → nil.
- [ ] **Steps 2–4:** run (FAIL), implement per RF Q2 (place-and-face writes the node absolutely; speed from the WalkAnimator forward clip's `relativeNode` z × the path controller's time scale; 1.0 without one), run (PASS).
- [ ] **Step 5: commit** `sp4e: PathMover and PathTo — paths along the walk boxes at the walk clip's speed, arrival kills, the path bindings`.

### Task 3: The WalkAnimator (step 20), LookHere, base-layer priorities

**Files:** Create `lib/src/walk_animator.dart`; modify `session.dart` (component at agent setup for module_walk_animator agents; step 20 after the periodics), `api/transforms.dart` (AgentGetWorldPos node lookup: bones, then additional nodes; AgentGetLookAtPosition find-or-create), `api/chores.dart`/objects (empty AnimOrChore → nil), `mcsm_runtime` base layers (eyes −548, face −1001, idle random scale/start); `mcsm_chore` (a clip played without Mover routing); tests `test/walk_animator_test.dart`.

**Interfaces — Produces:** `class WalkAnimator { Controller? forward; double get forwardVelocity; void update(double dt); Vec lookHere(); }`; bindings AgentGetForwardAnimVelocity, AgentGetWalkAnimatorForwardController/IdleController, AgentSetWalkAnimatorPrevPos.

- [ ] **Step 1: failing tests:** an agent moved by AgentSetPos at 2.7167 m/s fades the forward clip in over 0.1 s and advances its time at scale 1 (min clamp in Navigate); stopping fades it out and Stops at 0 contribution; a chore driving absoluteNode sets chore-moved (no walk); `AgentGetWorldPos(a, "LookHere")` = pos + q·(0,1.5,0) once the WalkAnimator exists, nil for an unknown node; AgentGetLookAtPosition creates it; AgentHasNode bones only; empty "Player - Run Anim" pushes nil; base layer priorities and the idle's random time scale in [0.85, 1.15] (session RNG).
- [ ] **Steps 2–4:** run (FAIL), implement per RF Q4/Q5, run (PASS); census and compare_d1 unchanged except ledgered base-layer priority effects.
- [ ] **Step 5: commit** `sp4e: the WalkAnimator — measured velocity drives the walk clip, LookHere, base-layer priorities`.

### Task 4: Visibility and selection — SetVisible, the Selectable list, the pick

**Files:** modify `session.dart` (an engine "Runtime: Visible" key callback → the agent's hidden flag, registered before the Lua setup callbacks; a global Selectable list), `api/selectable.dart` (pick over the list: selectables first, newest first, selectable-only stops at the first non-selectable; `max = max(max, min + 0.001)`), new bindings SceneGetSelectableAgents(InCamera), IsAgentAtLogicalScreenPos, RulesAddAgentSelectionFilter (no-op); tests `test/selection_test.dart`.

- [ ] **Step 1: failing tests:** writing "Runtime: Visible" false/true on an agent hides/shows it (AgentIsHidden, the render state, the pick) after the flush; the pick order rules; SceneGetSelectableAgents order and filters; the box clamp.
- [ ] **Steps 2–4:** run (FAIL), implement per RF Q5 bindings table, run (PASS).
- [ ] **Step 5: commit** `sp4e: "Runtime: Visible" drives visibility; the Selectable list and the pick over it`.

### Task 5: NavCams (step 18) and attached runtime agents' transforms

**Files:** Create `lib/src/nav_cam.dart`; modify `session.dart` (NavCam for module_nav_cam + module_camera agents; step 18 before triggers), `scenes.dart`/transforms (world transforms for runtime-created agents attached by AgentAttach/AttachToNode), bindings CameraSettle, CameraGetSettled, CameraSetNavTarget/TargetOffset/Home/Mode/ResetOnActivate/Chore; tests `test/nav_cam_test.dart`.

- [ ] **Step 1: failing tests:** a created agent attached to a moved parent reports the composed world position; a NavCam in Track mode over a 1 s chore picks the time that centres a target (synthetic straight-line chore); damping `α = Dampen·dt`; Time mode clamps; inactive (not the scene camera, not Always Active) pauses; CameraSettle snaps; CameraGetSettled; Mode strings coerced.
- [ ] **Steps 2–4:** run (FAIL), implement per RF Q6, run (PASS). Headless check: at free walk cam_nav_treeHouse's world position is near (0.5, 19.1, −7.6) (not the origin), and `AgentIsOnScreen(Jesse)` is true.
- [ ] **Step 5: commit** `sp4e: NavCams — the track solver, damping, settle; attached runtime agents' world transforms`.

### Task 6: Triggers (step 18)

**Files:** Create `lib/src/triggers.dart`; modify `session.dart` (`_step('triggers')` runs them); tests `test/triggers_test.dart`.

- [ ] **Step 1: failing tests:** an overlapping target gets Enter on the first update (a new thread with `(trigger)` in named mode), leaving gets Exit; disabled → skipped, list kept; hidden target → not inside; empty target name → every scene Selectable with `(target, trigger)`; the name-concat fallback; target-name change keeps the entry; destroy/RemoveAll drop entries with no Exit. Slicedata: both treehouse triggers Enter about 4 frames into the scene; at free walk the Lua camera stack has cam_nav_treeHouse pushed and the chore trigger's depth chore thread runs.
- [ ] **Steps 2–4:** run (FAIL), implement per RF Q6b, run (PASS); census, compare_d1 and the D1 footage camera unchanged (ledger any Camera_OnChange effect during the opening — RF Open 12).
- [ ] **Step 5: commit** `sp4e: triggers — box overlap with an inside-list, Enter/Exit threads`.

### Task 7: Free walk end to end — scripted, then in the player

**Files:** `packages/mcsm_game/lib/src/input_script.dart` (actions: `"hold": [vk, seconds]`, `"move": [dx, dy]` relative cursor motion, `"click": agent` already), `test/free_walk_data_test.dart` (slicedata); player: relative mouse while the cursor is hidden (the virtual cursor already re-bases on warps), the reticle drawn from ui_reticle's agents (the overlay already lists its text agents; icons drawn as their boxes); `tool/` input script on the drive.

- [ ] **Step 1: failing test** (slicedata, headless): from free walk, an input script walks Jesse with W for 1 s (his position moves ≥ 2 m, stays on the walk box), hovers chest A's reticle and clicks its verb icon → he paths there and `use_chestA` runs; same for chest B; the trapdoor becomes visible and selectable; using it runs `cs_letsRoll` and then `cs_forestWalk` starts.
- [ ] **Steps 2–4:** run (FAIL), fix what the run shows, run (PASS). Player: a capture with the same script (frames at the walk, the reticle on a chest, the trapdoor reveal, cs_forestWalk) and a real-time smoke run.
- [ ] **Step 5: commit** `sp4e: free walk end to end — walk, the reticle, the chests, the trapdoor, cs_forestWalk`.

### Task 8: Docs and memory

**Files:** `docs/formats/engine-api.md` (walk boxes, pathing, the WalkAnimator, LookHere, NavCams, triggers, selection list, SetVisible), `docs/memory/status-sp4e.md`, `CLAUDE.md`, `docs/reports/2026-10-12-sp4e-free-walk.md`.

- [ ] **Step 1:** format facts with tags (RF corrections to REPORT-api-rest D3/D6 included).
- [ ] **Step 2:** status memory and the report (rulings, deferred minors); commit `sp4e: docs and status for free walk`.
