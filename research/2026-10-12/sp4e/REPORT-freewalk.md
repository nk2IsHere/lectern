# SP4e research: free walk on the treehouse (S1 GameApp.exe) — walk boxes, pathing, direct control, walk animator, reticle and use, nav cameras, triggers, the path to the trapdoor

Researcher's report, 2026-10-12. Read-only: nothing in the repo was changed. One lead and six helpers: A walk boxes/pathing, B walk animator/direct control, C reticle/selection/LookHere, D nav cameras, E the treehouse path, F triggers. The lead re-read the load-bearing claims:
- the WalkAnimator priority globals (0x6db470 and the .data values −549/−548, −1000/−1001, 1e-4, 0.001);
- the PathMover update and the facing slerp (0x9c7bc0; 0x9c7410 reads Turn Dampen at WalkAnimator+0xa8, default [0xc42ee4]);
- the walk-box dispatcher (0x6c50b0: down-ray with radius 0 via `fldz`);
- the NavCam creation gate (0x8163f0, module_camera check);
- the trigger loop's enabled skip (0x6d83d6) and Selectable lookup (0x6d83f2);
- LookHere in `module_walk_animator.prop`;
- `kBGChorePriority` = −999.

**Tags.**
- `[EXE 0x…]` is an address in S1 GOG GameApp.exe. PROVEN means read in code; INFERRED means deduced.
- `[LOCAL file:line]` is game data, slice typed JSON, or a decompiled view (`…/slices/adv_forestTreehouse/scripts/view/X.lua:line`, written `X.lua:line`).
- `[SIM]` is our headless `GameSession` (`tool/eval.dart`, dt 1/30). Free walk starts at f ≈ 4777.

**Scratch:** `/Volumes/external/mcsm-data/research/2026-10-12/sp4e/`
- `A/`:
  - `treehouse_wbox_dump.txt`;
  - `wbox_ref.py` (a float64 model of FindTri, nearest, raycast, A* and string-pull, written from the disassembly; a reading aid, not an oracle);
  - `example_paths.txt`;
  - the `f_*`/`b_*` disassembly.
- `B/`: WalkAnimator dumps; `dumpprop.py`; `crc.py`.
- `C/`: pick/selectable dumps and probes.
- `D/`: `upd.txt` (0x8115f0), `track.txt` (0x8106e0), `symdict.json`.
- `E/`:
  - `tree.txt` (the env_forestTreehouse flow dump);
  - `probe/probe.dart`, a multi-step session probe: `dart --packages=/Users/nk2/Desktop/mcsm/.dart_tool/package_config.json run probe.dart <slice> N1 lua1 N2 lua2 …`;
  - `probe/use_run2.txt`.
- `F/`: `trig.asm`, the probes.

## Headlines (facts that change assumptions)

1. **Free-walk motion is all Lua plus `AgentSetPos`. The walk clip's root motion never moves the agent.**
   - DirectControl.lua steps Jesse by `speedScale · AgentGetForwardAnimVelocity · GetFrameTime()`. It clamps with `WalkBoxesPosOnWalkBoxes(…, 0, wb, 1)` and snaps facing with `PathAgentFacePos`.
   - The WalkAnimator links its forward clip with flags −3, which clears the Mover-routing bit 0x2 [EXE 0x95fae0/0x95fbd8 PROVEN].
   - The PathMover places the agent absolutely, from path samples.
2. **The WalkAnimator follows the motion; it does not drive it.**
   - Step 20 (0x6dc1c0 → 0x6db930) measures the local velocity from the previous position.
   - It fades the forward clip in or out (0.1 s) and advances its time at `measured z / clip z` (minimum 1.0 in Navigate mode).
   - Jesse's forward clip is `skM1_move_minecraftGMWalkFast.anm`, with a constant `relativeNode` velocity of (0, 0, 2.7167282) m/s.
   - **Walk and run use the same clip.** "Player - Walk/Run Anim" are empty, so Navigate's swap is a no-op. Only `PathAgentSetSpeedScale` 1.0 / 1.5 changes, so the clip plays at 1× or 1.5×.
   - There are no turn animations.
3. **"LookHere" is a runtime node made by the WalkAnimator, not a bone** [EXE 0x6dfa80, 0x6916a0 PROVEN].
   - `module_walk_animator.prop`: "Look-at Target Node Name" = "LookHere", "Look-at Target Node Position" = (0, 1.5, 0).
   - The node is find-or-created as a skeleton "additional node", given that local position and parented to the agent root.
   - `AgentGetWorldPos(a, node)` searches the bones, then the additional nodes. Missing → nil (silent).
4. **`cam_nav_treeHouse` is a Lua "pan cam", not a NavCam.**
   - Props: module_camera + cam_pan.
   - ReticleCameraControl.lua makes two hidden NavCams, `cam_reticleH`/`cam_reticleV`, in eAnimation_Track over the H/V chores. Every post-update, `SyncCamera` copies cam_reticleV's world pose onto cam_nav_treeHouse.
   - The NavCam track solver samples the chore for the time that best centres the target in the frustum, then damps toward it with α = Dampen·dt (4·dt).
   - [SIM] Today the camera sits at (0,0,0): LookHere is nil, and runtime-attached agents get no world transform.
5. **Pathing:** A* over triangle portals (cost = crossing-point distance), then a line-of-sight prune (no funnel). PathTo always passes radius 0.
   - The mover walks the polyline at the forward clip's `relativeNode` z × the controller time scale × the speed scale.
   - It faces by slerp with `min(frameDt · Turn Dampen 12.5, 1)`.
   - Arrival is seen the frame after `dist ≥ length` and Kills the controller; waiters resume inside step 19.
6. **Walk boxes are world-space, and everything except geometry and material is recomputed at load.**
   - The treehouse box: 19 tris on a flat floor at y = 16, one connected component.
   - Agents use the scene agent's "Walk Boxes" (a key callback writes scene+0x134). Jesse's "Walk Animator - Walk Boxes" is null.
7. **Picking walks the global Selectable list, not render objects** (corrects REPORT-api-rest D3) [EXE 0x81a560, 0x81ca60 PROVEN]. The list is partitioned with selectables first, and a selectable-only pick stops at the first non-selectable.
8. **On PC you use something by clicking its verb icon, not the object.**
   - The reticle is moved by the mouse delta, and the OS cursor is re-centred every frame.
   - Hovering a useable shows the noun and verb and one icon (ui_reticle_icon1..4 by verb preset).
   - Clicking the icon: OnDoVerb → `Navigate_PathToAndUseAgent` → `PathAgentToAndWait` → `Game_UseAgent` → `Dialog_Run(sceneDlg, "use_<Useable - Name>")`.
9. **The whole use chain already runs in our session when `Game_UseAgent` is called directly** [SIM]: chests → trapdoor reveal → use_trapDoor → cs_letsRoll → cs_forestWalk → cs_resourceMontage. A player is blocked by:
   1. pathing and walk boxes;
   2. the reticle's screen tests, because the camera is at the origin;
   3. **a session bug**: writing "Runtime: Visible" doesn't run SetVisible, so the revealed trapdoor stays hidden and never becomes a useable;
   4. **no trigger system** (`session.dart:865` `_step('triggers')` is only a label). So the nav-cam depth dolly never runs, and the Lua camera stack is never pushed to cam_nav_treeHouse.
10. **Triggers are box-vs-box overlap with an inside-list.** A target already overlapping gets Enter on the first update. Both treehouse triggers should fire Enter about 4 frames into the scene and stay "inside" through free walk.
11. **The slice ends at `LoadScript("ForestStage.lua")`.** `adv_forestStage.scene` is not in the slice. Separately, the resourceMontage struggle ("Death Blow Required") needs input before `Game_EndScene("ForestStage")`.

**Corrections to earlier reports**
- REPORT-api-rest D6:
  - PathTo sets the path controller's **length** to 1.0 (ctrl+0x3c), not its contribution.
  - The mover's speed is PathMover+0x74 `mSpeed`; "+0x2c" was relative to the Periodic sub-object at +0x48.
  - The path controller priority is **−549** after `WalkAnimatorUsePrioritiesVer2`, which Project.lua:52 calls at boot.
- REPORT-api-rest D3: the pick core iterates the Selectable list `[0xdd5740]`. The Selectable box comes from "Extents Min/Max" (callbacks 0x81a520/0x81a540); this is now PROVEN, with `max = max(max, min + 0.001)` per axis at setup.
- `AgentGetLookAtPosition` 0x756800 reads "Look-at Target Node Name" and **creates** the additional node if it is missing. Our Dart version searches rest-pose bones (`transforms.dart:204–214`), which is wrong.
- Base-layer priorities after Ver2:
  - eyes **−548** (ours −598) and idle face **−1001** (ours −1000);
  - the idle gets a **random time scale in [0.85, 1.15] and a random start** when "Idle Force Start" < 0 (`runtime.dart:209–212` uses scale 1 from t = 0).
- REPORT-engine step 18's "unidentified 0x815a70" is **NavCam::UpdateAll**. Step 20's 0x6dc1c0 is **WalkAnimator::UpdateAll**.

## Q1. Walk boxes

### Format (`.wbox`, class WalkBoxes) [EXE 0x4db640, 0x6c8490, 0x6c70a0 PROVEN; LOCAL json/wbox]
In memory:
- `mName`;
- `mTris` (count +0x20, data +0x28);
- `mVerts` (+0x2c);
- `mNormals` (+0x3c);
- `mQuads` (+0x4c).

| Record | Fields |
|---|---|
| Tri (0x8c bytes) | `mFootstepMaterial` +0, `mFlags` +4, `mNormal` +8 (index into mNormals), `mQuadBuddy` +0xc, `mMaxRadius` +0x10, `mVerts[3]` +0x14, `mEdgeInfo[3]` +0x20 (stride 0x1c), `mVertOffsets[3]` +0x74 (indices into mNormals), `mVertScales[3]` +0x80 |
| Edge (0x1c bytes) | runtime flags +0 (not serialized; bit 2 = connected), `mV1`, `mV2`, `mEdgeDest` (neighbour tri or −1), `mEdgeDestEdge`, `mEdgeDir` (index into mNormals), `mMaxRadius` |
| Vert (0x10 bytes) | `mFlags`, `mPos` (world space) |

**Load** (0x6c8490):
1. Serialize.
2. Each quad {a,b,c,d} becomes tris (a,b,c) and (d,c,b); the quad count is set to 0.
3. **Fixup 0x6c70a0**:
   - `mNormals` is cleared and rebuilt. AddNormal 0x6c1a60 reuses an entry within squared distance 1e-6.
   - Tri normal = `n(n(v1−v0) × n(v2−v0))`, with the eps-rule normalize.
   - Flag **0x40 (degenerate)** is set iff `dot(â, b̂) ≥ 0.99999` [0xc43764].
   - `mEdgeDir[j] = n(V[v_{j+1}] − V[v_j])`.
   - O(n²) edge adjacency, matching either orientation, sets bit 2, `mEdgeDest` and `mEdgeDestEdge`. **Border edges keep the file's value**, so the JSON's 0xFEEDFACE (−17958194) is harmless.
   - Corner offset `mVertOffsets[j]` = AddNormal(n(â + b̂)), with â, b̂ the unit vectors to the next and previous corners. `mVertScales[j]` = 1/sin(acos(â·b̂)/2).
   - Border vertices get a second pass from inset border lines (0x6c3060/0x6c3c50; Open 1).
   - Tri `mMaxRadius` = 100000 [0xc4adb4] for every tri. Edge `mMaxRadius`, `mQuadBuddy` and Vert `mFlags` have no reader on any traced path (INFERRED unused).
   - Helper A's recomputation reproduces the stored interior-corner data exactly, so the stored arrays are the engine's own output.
- **Port:** load the stored normals, offsets and scales; rebuild or trust the adjacency.

**Tri flags** [PROVEN]

| Bit | Meaning | Set / cleared by |
|---|---|---|
| 0x10 | A* visited (transient) | cleared every path build; set when popped |
| 0x20 | script-disabled | DisableTri / DisableAreaAroundAgent set it; EnableAll / EnableAreaAroundAgent clear it |
| 0x40 | degenerate | set at load |

- The 0x60 mask means unusable for nearest, raycast, A* neighbours and IsBlocked.
- FindTri ignores 0x20.

**Treehouse box** [LOCAL]
- 19 tris and 20 verts, all at y = 16.000; x −2.908..4.409, z −2.908..4.317; 45.7 m².
- Material 1, flags 0, normal (0,1,0). One connected component; 13 tris fan around v2 (1.835, 16, 1.286).
- The boundary is convex except two notches: west (v14, v5, v8, v7; x ≈ −1.6..−2.0, z −1..1.5) and east (v12, v11; x ≈ 3.99, z 0.72..2.39).

### Which walk boxes an agent uses [EXE PROVEN; LOCAL]
- PathMover::PathTo 0x9c83d0 uses the agent prop **"Walk Animator - Walk Boxes"** (Symbol `[0xdd59e8]`, CRC 1eb9b64c8d84f5c1) if that handle loads. Otherwise it uses `scene+0x134` (0x724ae0).
- In the slice it is the null handle (module_walk_animator.prop), with no override, so every agent uses the scene's box.
- **scene+0x134** is a `Handle<WalkBoxes>` written by the callback 0x497950 on the scene agent's **"Walk Boxes"** key (registered at 0x49ff88).
  - `SceneSetWalkBoxes(scene, wbox)` 0x73cb70 only writes that prop (0x6e10f0).
  - Treehouse: `adv_forestTreehouse.prop` "Walk Boxes" = `adv_forestTreeHouse.wbox`.
  - The initial firing at scene load is INFERRED (Open 2).
- **No transform:** raw `mPos` is compared with node world positions.

### Lua-facing queries [EXE PROVEN unless marked]
**Called on the path:**
- Navigate.lua: :60/:66 SetSpeedScale; :90 Stop; :136 AgentPathToAgent; :142 FacePos; :252 IsPathing.
- Agent.lua: :84–96.
- DirectControl.lua: :152, :153, :155, :179.
- Game.lua: :734–737.
- Trigger.lua: :355, :460.

**Not called** in the slice Lua, dlogs or flows: SceneSetWalkBoxes, WalkBoxesDisableTri/EnableAll/ValidatePosition/SetVertexPos/Disable-/EnableAreaAroundAgent, WalkBoxesGetClickPos (only via the unused AgentPathToCursor), PathAgentFaceAgent, AgentPathToPosition.

| Binding | Args → returns | Semantics |
|---|---|---|
| **WalkBoxesPosOnWalkBoxes** 0x72e9d0 | (pos, radius [, wbox [, height = −1]]) → Vector3, always | Output starts (0,0,0) and stays so with no or empty boxes. Calls 0x6c50b0(pos, r, out, 0, height); see below. Argument forms per D6 |
| PathAgentGetWalkBoxes 0x727fe0 | (a) → Handle HOI or nil | Same resolution as PathTo |
| **PathAgentGetUsePosition** 0x727790 | (a, target) → Vector3 | `t.worldPos + n(t.worldQuat · t.PathTo.UseDirection) · (a.PathTo.WalkRadius + t.PathTo.WalkRadius)`. Missing PathTo → radius 0 and direction (0,0,1) |
| **PathAgentGetSpeedScale** 0x7275f0 | (a) → number | PathMover+0x70, **get-or-create**. Default 1.0 [0x9c78b4]. No agent → 0 |
| PathAgentDoesPathReachDestination 0x728160 | (a) → boolean | A path exists and \|requested end − snapped end\| < 0.01. No path → false. Quirk: true after the unreachable-end fallback |
| PathAgentGetPathDistanceRemaining 0x7283d0 | (a) → number | length − mDistanceAlongPath; no path → 0 |
| PathAgentIsBlocked 0x728230 | (a) → boolean | Any path tri now has flags & 0x60; no path → false |
| PathAgentSetMaxPathLength 0x727f00 | (a, n) → nothing | Writes "Max Path Length"; effective at the next PathTo |
| PathAgentSamplePath 0x7284b0 | (a, d) → Vector3 | Sample at d; no path → (0,0,0) |
| WalkBoxesValidatePosition 0x72ee40 | (wb, pos) → boolean | FindTri ≥ 0 and no 0x20; no boxes → false |
| WalkBoxesDisableTri 0x72ecc0 / EnableAll 0x72ebe0 | (wb, i [, disable = true]) / (wb) | i is trunc and **0-based**; out of range is ignored |
| WalkBoxesDisable/EnableAreaAroundAgent 0x72f130/0x72f530 | (wb, agent [, pad]) | 0x20 on tris overlapping the agent's box (outline only) |

### Algorithms [EXE PROVEN]
**`closest_in_tri(i, p, r, out, insideOnly)` 0x6c1c60**
1. Flag 0x40 → false.
2. `p' = p − n·(n·p − n·V0)`.
3. `C_k = V_k + r·scale_k·offset_k`.
4. For each edge (0,1), (1,2), (2,0): if `n·((C_b−C_a) × (p'−C_a)) < −1e-5`, add the closest point on [C_a, C_b] as a candidate.
5. Return:
   - out == null → (no candidates);
   - insideOnly → p′ and (no candidates);
   - no candidates → p′, true;
   - else the candidate nearest p′ (first wins ties), true.

**FindTri 0x6c56a0:** every tri, disabled ones included, `closest_in_tri(i, p, 0, insideOnly)`. Among the "inside" tris, take the minimum \|p′ − p\| (strict <). None → −1.

**0x6c50b0(pos, r, out, includeDisabled, height)**
- No tris → false, out untouched.
- **height ≠ −1** → 0x6c4bd0, a down-ray from `pos + (0, height, 0)` with radius **0** (the caller's r is dropped; lead re-read).
  1. Hit per tri = vertical projection onto its plane.
  2. **Tri 0 seeds the best without the disabled check.** Its distance is XZ if \|pos.y − hit.y\| ≤ height, else FLT_MAX.
  3. Tris 1…n−1: skip 0x60, and skip if \|pos.y − hit.y\| > height. d = XZ distance from the closest point to the hit. d < 1e-5 → return it. d < best → keep it.
  4. Return the best.
  - DirectControl uses height 1, so an off-box step slides to the nearest edge point in XZ (free wall sliding).
- **height == −1** (nearest):
  1. For each non-0x60 tri: project vertically (skip if n.y == 0); `c = closest_in_tri(i, p_i, r)`; d = \|c − p_i\|.
  2. d < 1e-5 → c.
  3. Otherwise keep the best by d. The best starts as pos itself.

**Path build 0x6c65b0(start, end, r, path, noFallback)**
1. Clear the path and the 0x10 flags.
2. FindTri for both ends. A miss snaps the point with nearest mode and retries; still a miss → fail.
3. Same tri → one segment.
4. Otherwise **A* over portals**. Node = (tri T, edge e, crossing x, g, h, parent).
   - Portal = edge e with its ends pulled in by r (0x6c15a0).
   - x = the closest point on the portal to the segment [parent.x or start, end] (0x9b7490).
   - g = parent.g + \|parent.x − x\|; h = \|x − end\|.
   - **Open set = std::set keyed by f = g + h. Equal-f nodes are dropped** (0x6c8b90).
   - Start nodes: one per connected edge of startTri whose neighbour is non-0x60.
   - Loop: pop the minimum f; mark T visited; track the minimum h ("closest tri"). Neighbour U == endTri → build. Otherwise push U's connected edges whose neighbour is non-0x60 and unvisited.
5. **Build 0x6c5ad0/0x6c5770/0x6c47b0 (LOS prune, not a funnel):**
   - Walk back from the goal (the goal's x is not a waypoint).
   - From each waypoint, advance to farther ancestors' x while LOS holds. LOS = every intermediate r-inset portal has its ends on opposite sides of the XZ line.
   - Snap to start if LOS holds; this pull is only done when \|Δy\|/XZ < 0.009999.
   - Segments are prepended (start → end).
6. **Failure** (open set empty): retry once to `closest_in_tri(closestTri, end, r)` with noFallback.
7. No maximum length in the build.
8. Length = Σ segment lengths (0x6e8e40).
9. SampleAtDist 0x6e8ed0: walk the segments while `d − len > −1e-6`, then lerp with clamp; past the end → the last end.
10. **PathTo passes r = 0.0** [0x9c87a8].
- [model] Jesse's free-walk position → trapdoor use position (0, 16, −0.4): one segment, length 1.8676.

## Q2. Pathing (PathMover, PathTo) [EXE PROVEN]
**PathTo component** (MCD 0x725110, `module_path_to.prop`, defaults at 0x819790)

| Prop | Field | Default |
|---|---|---|
| "Enable Pathing" | +4 | true |
| "Distance Traveled" | +8 | 0 |
| "Max Path Length" | +0xc | 1000 |
| "Walk Radius" | +0x10 | 0.5 |
| "Use Direction" | +0x14 | (0,0,1) |

- Slice values: player 0.5; character 0.75; trapdoor 0.6 with (0,0,−1).

**PathMover** (MCD 0x725560, size 0xa0)

| Offset | Field |
|---|---|
| +0x54 | agent |
| +0x58 | path |
| +0x5c | WalkAnimator |
| +0x64 | path controller |
| +0x68 | PathTo |
| +0x6d | 3D-facing byte (0) |
| +0x70 | mScale (1.0) |
| +0x74 | mSpeed (5.0) |
| +0x78 | dist |
| +0x7c | max |
| +0x80 | target rotation |
| +0x90 | `absoluteNode` Transform value → the Mover |
| +0x94 | private "<agent> - Path mover forward velocity controller" |
| +0x98 | `relativeNode` |

- It is a Periodic (step 19).

**PathTo 0x9c83d0**
1. SetPath(null): Stop + **Kill** (waiters resume); "Distance Traveled" += dist.
2. max = "Max Path Length"; "Enable Pathing" false → nil.
3. Build from the node world position with r = 0. Failure or length ≤ 0 → nil.
4. Create the controller `"<agent> - Path mover controller"`: priority `[0xd892dc]` = **−549**, flags 0x40000 | 0x40, **length 1.0**, scene timing; linked to the WalkAnimator (0x95fae0).
5. SetPath, dist = 0.
6. **Place-and-face now.**
7. Play; return the controller table.
- AndWait yields on the +0x8c end list (D6).

**Update 0x9c7bc0 (step 19)**
1. `dt' = [0xdd3cec] · scene time scale`.
2. If `dist ≥ length` or `dist ≥ max` → SetPath(null) (Kill; waiters resume nested) and **no move that frame**.
3. Speed: if the +0x98 value exists:
   - advance the private controller by dt' (looping);
   - sample `relativeNode` (0x9c8b40), with the WalkAnimator forward controller force-enabled (0x6db750);
   - `mSpeed = vel.z × path-controller time scale` (0x5fc620).
   - Otherwise mSpeed = 1.0.
4. `dist += mSpeed · dt' · mScale`, clamped to [0, max] (not to the length).
5. Place-and-face.

**Place-and-face 0x9c7410**
1. `p = Sample(dist)`; `dir = Sample(dist + 0.01) − p`; `y = 0` unless +0x6d; normalize.
2. If \|dir\| > 0.01: target = yaw atan2(x, z) (0x677d10).
3. `rot = slerp(curWorldRot, target, min([0xdd3cec]·TurnDampen, 1))` (0x675830). TurnDampen = WalkAnimator+0xa8, default 12.5.
4. Write (rot, p) **absolutely**; height is linear between waypoints.
- Jesse: 2.7167 × (1.0 walk / 1.5 run).
- `PathAgentFacePos` is instant (D6).

## Q3. Direct control (a held W, one frame) [LOCAL DirectControl.lua, Navigate.lua; EXE as cited]
1. **Step 6.** `Navigate_OnButtonUp` sets `mDiscreteDir.y = 1` → `DirectControl_SetDPadDirection(mDiscreteDir)`.
   - mJoystickDir is **the same Vector object**. Diagonals are (±1, ±1), unnormalised; releasing either key of a pair zeroes that axis.
   - A direction key stops pathing (`SetDiscreteDirection` → StopPathing).
2. **Step 11.** The DirectControl thread runs `Yield(); UpdateMovement()`. It is started by DirectControl_Enable ← Navigate_Enable ← OnSetPlayer.
3. **Camera.** `AgentGetCamera(agent)` = the scene camera (cam_nav_treeHouse [SIM]). It is cached until the stick centres (dot < 0.25).
   - No `directControl_axis.prop` on this camera, and mouse mode is never active.
4. **Axes.** `right = AgentGetRightVec(cam, true)`, `fwd = AgentGetForwardVec(cam, true)` (world). `joy = right·x + fwd·y`, `joy.y = 0`. `cur` = agent world forward with y = 0.
5. **Turn.**
   - `δ = acos(clamp(n(joy)·n(cur), −1, 1))·180/π`; `turnSpeed = 270 + 270·δ/180` deg/s; `turnAmount = turnSpeed·GetFrameTime()`.
   - If δ > turnAmount: `newF = n(MathRotateAroundAxis(cur, up, sign·turnAmount))`, with sign = sgn(cross(cur, joy).y). If \|cross.y\| < 1e-4: 0 when δ < 90, else `math.random` ±1.
   - Otherwise newF = n(joy).
6. **Step.** `move = newF · PathAgentGetSpeedScale · AgentGetForwardAnimVelocity · GetFrameTime()`.
   - Jesse walks at 2.7167 m/s and runs (Shift) at 4.0751.
   - `GetFrameTime` = `[0xdd3cec]`, not scene-scaled.
   - `AgentGetForwardAnimVelocity` = \|relativeNode t\| × "Walk Speed Scale" (0x6db7c0).
7. **Clamp.** `legal = WalkBoxesPosOnWalkBoxes(cur + move, 0, wb, 1)` (down-ray).
8. **Moving.** `|legal − cur|/dt > 0.375`.
   - If moving: fade out a playing settle controller (over "Walk Animation - Fade In Time"), then `AgentSetPos(a, legal)`.
   - Otherwise PlaySettleAnimation, which is a no-op for Jesse ("Settle Anim - Enabled" false).
9. **Face.** `PathAgentFacePos(a, (moving ? legal : cur) + newF)`, an instant horizontal snap. The `AgentRotateToLocal` result is unused.
10. **Collision.** Walk boxes only; no agent-vs-agent collision (INFERRED from the code read).
11. **Run.** Shift 0x10 begin/end → `Navigate_OnButtonRun` (locks to the key code).

## Q4. The walk animator (MCD 0x4f05c0) [EXE PROVEN unless marked]
**Instances**
- `.?AVWalkAnimator@@`, 0xe0 bytes, no vtable.
- Global list: head `[0xdd5a7c]`, tail `[0xdd5a80]`, count `[0xdd5a78]`.
- Created by `AgentModules_Setup` 0x56e950 → 0x6e0bd0 when the props inherit `module_walk_animator.prop`. Jesse: skM1_jesse → player → character → module_walk_animator.
- `SetAgent` 0x6dfca0 registers key callbacks and runs them with the current values.

| Key | Field / effect | Jesse |
|---|---|---|
| Walk Animation - Forward (`kWalkAnim`, Constants.lua:18) | forward controller +0x60, clip +0x5c, `relativeNode` +0x64 | skM1_move_minecraftGMWalkFast.anm (0.6 s; one key t = (0,0,2.7167282)) |
| Walk Animation - Idle / Idle Face / Eyes | +0x10 / +0x14 / +0x18 | adv_everywhere_jesse / jesse_face_default / jesse_eyes_default chores |
| Walk Animation - Blend Animations | +0x94 | true |
| Fade In / Fade Out Time | +0xb8 / +0xbc | 0.1 / 0.1 |
| Walk Speed Scale | +0xa4 | 1.0 |
| Turn Dampen | +0xa8 (read by the PathMover) | 12.5 |
| Idle Scale Range / Idle Force Start | +0xb0..b4 / +0xd8 | [0.85, 1.15] / −1 |
| Walk Animator - Enabled / Max Walk Speed | +0x8c / +0x90 | true / 10 |
| Use Forward Scale Min Clamp / Forward Scale Min Clamp | +0x9c / +0xa0 | **true in eModeNavigate** (Game.lua:163; false on leave, :139) / 1.0 |
| Look-at Target Node Name / Position | the LookHere node (Q5) | "LookHere" / (0,1.5,0) |
| Walk Animator - Walk Boxes | Q1 | null |

**Update 0x6db930** (step 20, 0x6dc1c0: after the Mover step 18 and the PathMover step 19, before EnginePostUpdate)
```
dtS = [0xd892e4]·[0xdd3cec]·sceneScale ; sceneScale 0 → return
v = conj(node.worldQuat)·(node.worldPos − prevPos)/dtS ; s = |v|
moving = !choreMoved(+0x6c) && Enabled && s <= MaxWalkSpeed && s > 1e-4
moving: Pause(fwd) (flags |= 0x24: UpdateAll never advances it)
        c' = c < 1 ? (Blend ? min(c + dtS/FadeIn, 1) : 1) : c
        scale = v.z / clipVel.z   (relativeNode at current time, contribution forced 1)
        if UseMinClamp && MinClamp > scale: scale = MinClamp
        SetTime(t + (finite && 0.001 < |scale| < 1e30 ? scale : 1)·dtS)   (looping)
        SetContribution(c')
else:   c > 0 && !choreMoved → c = Blend ? max(c − min(dtS/FadeOut,1), 0) : 0
        else → SetTime(0), Stop
end: choreMoved = 0; prevPos = node.worldPos
```
- `choreMoved` is set by ChoreAgentInst 0x7deb10 when a chore drives the agent's `absoluteNode`.
- **Walk and run:** Navigate's write of an empty "Player - Run/Walk Anim" pushes **nil**, so it is a no-op. The clip stays WalkFast and plays at 1.0× / 1.5×.
  - [SIM] our session pushes empty AnimOrChores as a generic "T3 Object", not nil.
- **Forward change** (0x6ddbb0):
  - equal → return;
  - otherwise kill the old controller and create a new looping one (priority `[0xd892dc]`, length = clip length), linked with flags −3 (no Mover); contribution 0;
  - hidden agents defer (0x6dc5c0, not traced).
- **Priorities:** Project.lua:51–52 calls `WalkAnimatorUseCurrentPriorities` 0x74e9f0 (`[0xdd5a84] |= 3`) and `…PrioritiesVer2` 0x74ea10 (also `[0xd892dc]/[0xd892e0]` = −549/−548).

| Controller | Priority |
|---|---|
| Forward | −549 |
| Path controller | −549 |
| Idle | −1000 |
| Idle Face | −1001 (chore path: −1001 if flag & 1, else −1000) |
| Eyes | −548 |
| DirectControl settle | forward − 1 |

- **Idle randomisation** [0x6dd513–0x6dd5e1]: if Force Start < 0 and min ≠ max, scale = min + (max − min)·u and start = u′·length (u = rand32·2⁻³²). Otherwise scale 1, start = max(forceStart, 0).
- **Getters:** `AgentGetWalkAnimatorForwardController` 0x756590 (+0x60) and `…IdleController` 0x756440 (+0x10) return a table or nil. `AgentSetWalkAnimatorPrevPos` 0x756330 writes +0x70.
- **Layers:** idle, face and eyes are base layers; the walk (−549) blends over the idle by contribution; chores (≥ 0) override.

## Q5. Selection, use and the PC reticle; LookHere
### The reticle on PC [LOCAL Reticle*.lua; json/scene/ui_reticle.scene.json]
**Setup**
- `Callback_OnGameSceneOpen` → `SceneAdd("ui_reticle", "Reticle_OnSceneAdd")` (Reticle.lua:725–728).
- `Reticle_OnSceneAdd` (:761–784):
  - OnSetInputMode(true): buttons = ui_reticle_icon1..4; the PC keyboard texture; the pad face-button meshes blanked;
  - activates Reticle.imap;
  - "UI Scene - Chore Open/Close" = `ui_reticle_expandDefaultShow/Hide.chore`.
- `Game_StartScene` → `Reticle_Enable(true)` (Game.lua:493) → the ReticleUpdate thread.
- eModeNavigate → `Reticle_EnableSelection(true)` (Game.lua:186).
- ui_reticle.scene has 29 agents:
  - scene priority 100;
  - the verb icons `ui_reticle_icon1..4` (ui_reticle_verbBacking.prop → ui_icon → module_selectable; Game Selectable true; Extents (−0.25..1.75, ±0.275, 0));
  - textNoun / textVerb; cursor parents.

**Per frame** (Reticle.lua:518–536): ReticleController_Update → ReticleCameraControl_Update → ReticleUpdatePositions → ReticleSelection_Update → ReticleUpdateInterface.

**Movement** (ReticleController.lua:92–146)
- `delta = CursorGetPos() − prev`. Non-zero → `ReticleSelection_Lock(false)`.
- `CursorSetAtScreenCenter()` while selection is enabled, then `prev = centre`.
- Reticle += delta, clamped to x [0.04, 0.96], y [0.08, 0.92]. The cursor parent is placed with `AgentSetWorldPosFromScreenPos`.
- So the player needs **relative mouse motion**.

**Registry and dots** (ReticleSelection.lua:227–263, 49–150)
- An agent-setup callback on agents with parent "useable" adds key callbacks for "Game Selectable", "Runtime: Visible", Token Attach Node / Offset and Extents. AddAgent runs if the agent is not hidden and is selectable; the dot is `ui_dot_…`.
- **Valid** = dot and not hidden and selectable and `AgentIsOnScreen` and not occluded. Occlusion is Lua (:29–48): `AgentAtScreenPos` at the selection centre, origin and extents corners.
- Each valid candidate gets `Game_PreloadAgentDialog`.
- `alpha = max(0, 1 − AgentDistanceToScreenPos/"Useable - Token Fade Distance" (0.35))`.
- T (0x54) / pad L → FadeDots, ±5/s.

**Hover** (:336–367)
- `AgentAtLogicalScreenPos(reticlePos, true, gameScene)`, only if its dot is valid. The selection is kept while the reticle is over the expand parent or an icon (Reticle.lua:850–864).
- SetFocus plays "Useable - Chore Select/Deselect". Look_SetFocus is an empty stub.
- `ReticleUpdateInterface` (:427–514): BuildVerbData, noun and verb text, the icon unhidden with "Text String", Chore Open / Close.
- Icon hover: an unfiltered `AgentAtLogicalScreenPos` (UI priority 100 wins) → iconSelect/iconDeselect.

**Verbs** (ReticleVerb.lua:102–197)
- Node = `"use_" .. ("Useable - Name" or the name after the first "_")`. It must be visible via `Game_GetDialog`: the scene dlog, the player dlog, then Speaker.
- The treehouse has no "Choices - Reticle" nodes, so there is one verb from "Useable - Verb Node", else "Useable - Verb Preset" → `ui_text` `verb_<preset>`.
- Icon slot:

| Presets | Icon |
|---|---|
| Use / Open / Search / … | icon1 |
| Look At / Examine | icon4 |
| Talk To | icon3 |
| Kick / Punch | icon2 |

- Noun: "Useable - Noun Node", else the name (Game.lua:665).

**Click → use**
1. 0x330/0 → `Reticle_OnMouseLDown` (:924). `AgentAtLogicalScreenPos(reticlePos)`; if the hit is the verb's icon: `Yield(); OnDoVerb(dir)` (:937–938). **Clicking the object does nothing.**
2. OnDoVerb (:630–709): UI shown, 0.1 s debounce, verb found. Then `ReticleSelection_Lock(true)`, SetActiveVerb, **`Navigate_PathToAndUseAgent`**.
3. PathToAndUseAgent (Navigate.lua:106–148):
   - Play mode only.
   - Pathing condition (:254): navigation enabled, "Useable - Path To", not `PlayerWithinAgentUseRadius`, not choice-disables-pathing.
   - Target = "Useable - Use Agent" (empty in the treehouse) or the agent.
   - `AgentPathToAgent` (Agent.lua:84): `WalkBoxesPosOnWalkBoxes(PathAgentGetUsePosition)`; < 0.25 → done; else **PathAgentToAndWait**; success iff < 0.25.
   - Re-check "Game Selectable" and that Navigate.imap is active; SetRunning(false); `PathAgentFacePos(p, AgentGetSelectionCenter(t, true))`.
4. `Game_UseAgent` (Game.lua:631 → :261–285): `Dialog_Run(sceneDlg, node)` if `DlgIsObjVisible`, else the player dlog, else Speaker, else `use_all`. Nil bWait → DlgWait.

### Engine bindings
| Binding | Semantics |
|---|---|
| **AgentAtLogicalScreenPos** 0x77bf40 → 0x81a560 [PROVEN] | Walks the **Selectable list**: head `[0xdd5740]`, tail `[0xdd5744]`, count `[0xdd573c]`; entry +0x10/+0x1c box, +0x28 agent, +0x30 flag (key callback 0x81e290 re-inserts). Ray from 0x5f8b20 vs the local box. Skips hidden agents and scenes, scenes with +0x32 = 0, the camera's own agent, and the scene filter. Highest scene priority wins (start −10000). **Selectable-only stops at the first flag-0 entry.** Insertion 0x81ca60: selectables first, newest first, after a leading "blocker*" run; non-selectables at the tail (order INFERRED) |
| SceneGetSelectableAgents 0x73e230 [PROVEN] | 1..n in list order with flag set and agent.scene == scene; no hidden or camera test |
| SceneGetSelectableAgentsInCamera 0x73e9d0 [PROVEN] | Also not hidden and frustum 0x5f7260; no camera → empty |
| AgentSelectionIsOccluded 0x77cfd0 | 0x81e7e0 (internals Open); no Lua caller |
| RulesAddAgentSelectionFilter 0x728920 | **No-op in retail** |
| **AgentGetLookAtPosition** 0x756800 [PROVEN] | "Look-at Target Node Name" (via parents), else nil; skeleton, else nil; `FindOrCreateAdditionalNode(name, 1)` 0x6916a0 → world position |
| **AgentGetWorldPos(a [, node])** 0x78a2f0 [PROVEN] | FindNode 0x690710: **bones**, then **additional nodes** (+0x2c). Missing → silent ScriptError and **nil** |
| AgentHasNode 0x78aab0 | Skeleton bones only |

### LookHere [EXE 0x6dfca0, 0x6dfa80, 0x6916a0, 0x6b1ff0 PROVEN]
- **Callers:**
  - ReticleCameraControl.lua:107 (every frame) and :231, with the name from cam_reticleH's "NavCam - Target Agent Node" = "LookHere";
  - Look.lua:25 via AgentGetLookAtPosition;
  - procedural look-at defaults.
- **Creation:** WalkAnimator::SetAgent registers 0x6dfa80 on "Look-at Target Node Position" and runs it at once:
  1. skeleton (none → return);
  2. name;
  3. `FindOrCreateAdditionalNode`;
  4. local position = the vector; invalidate;
  5. `Node_AttachTo(node, agent root, keepWorld = 0)`.
- **Result:** `world(LookHere) = agentPos + agentQuat·(0, 1.5, 0)`. "Look-at Target Node Offset" is never read.
- The CRC 70b3908f91f2d5b4 = "LookHere" appears only in prop values (module_walk_animator, module_nav_cam, module_procedual_look_at), never in a skeleton.

### [SIM] at f5000
- The reticle is enabled and shown, mode Navigate, at (0.5, 0.5).
- 6 useables registered, **0 valid**: AgentIsOnScreen fails because the camera is at the origin.
- `SceneGetSelectableAgents` is not implemented.
- `AgentGetWorldPos(Jesse, "LookHere")` → nil, about 529× per run.

## Q6. Nav cameras
### NavCam (MCD 0x772200) [EXE PROVEN unless marked]
**Creation and list**
- 0x8163f0 (agent setup, from 0x56ea27) creates a NavCam (0x180 bytes, ctor 0x80f990) iff the props inherit **module_nav_cam.prop and module_camera.prop**.
- List: head `[0xdd5c80]`, tail `[0xdd5c84]`, next +0x5c, in creation order.
- On this path: cam_reticleH and cam_reticleV (`cam_nav.prop`).

**Enum** (0x5cec32): 1 eNone, 2 eLookAt, 3 eOrbit, 4 eAnimation_Track, 5 eAnimation_Time, 6 eAnimation_Pos_ProceduralLookAt, 7 eScenePosition, 8 eDynamicConversationCamera. Lua writes Mode as **strings**, so the session must coerce.

**Keys** ("NavCam - …"; setters 0x814fa7–0x81575c):

| Key | Field |
|---|---|
| Mode | +0x64 |
| Home Position | +0x68 |
| Trigger Horizontal/Vertical % | +0x10c / +0x110 (0.25 / 0.25) |
| Target Agent / Target Agent Node | +0x78 / +0x94 (clear "resolved" +0x74) |
| Target Offset | +0xb4 |
| Animation | anim +0xf4, Transform value +0x104, FOV value +0x108; controller +0xc4 length = anim length; dirty +0xe3. Chore: agent named like this cam, else "default", else agent 0 |
| Animation Time | +0xf8 |
| Animation Min / Max Time | +0xfc / +0x100 (0 / 1000) |
| Dampen | +0x114 (5.0) |
| Locked | +0x118 |
| Reset on Activate | +0xe1 (true; also sets +0xe2) |
| Always Active | +0xe0 (false) |

- Settle thresholds: 0.1 position, 1.5°.

**UpdateAll 0x815a70 = step 18.** For each NavCam:
- no Camera → skip;
- not alwaysActive and not the scene camera → pause the controller; `e2 = 1` if resetOnActivate; skip;
- else Update 0x8115f0, then e2 = 0.

**Update 0x8115f0**
1. Locked → return. eNone → pause and return.
2. Unresolved → AgentFind(Target Agent); e2 = 1 if resetOnActivate (a target write snaps).
3. Scene time scale ≤ 0 → return.
4. **T** = node(Target Agent Node, else root).worldPos + quat·Target Offset (target anim applied first, 0x95f390).
5. moving = e2 or T's screen position outside [trig, 1 − trig].
6. Mode:
   - **Time**: t = clamp(Animation Time, min, max), always.
   - **Track**: t = Solve(T), only if moving or e3.
   - Both: Play + SetTime, and write "NavCam - Animation Time".
7. Desired local pose = the anim Transform at t.
8. **Damp**:
   - α = Dampen·frameDt·sceneScale (≤ 1; ≤ 0 → snap). Snap also when resetOnActivate && e2.
   - Otherwise `pos += (d − pos)·α`, `quat = slerp(cur, d, α)`.
   - Settled when \|d − pos\| < 0.1 and angle < 1.5° (or > 358.5°). FOV lerps only with an FOV channel (none here).
9. Write the internal Transform value +0xc8, applied by "<agent> - Internal NavCam controller": at once if e2 (0x615540), else at the next step 16 (INFERRED; Open 5).
10. e3 = !settled.

**Track solver 0x8106e0**
- Frustum: vfov = FOV·scale·0.75π/180; hfov = vfov·aspect (cam+0x164 if > 0, else W/H); near cam+0x174; far cam+0x178 (INFERRED).
- **Pass 1:** for t = 0; t < len; t += 0.1:
  - camW = parentWorld ∘ anim(t);
  - `l = conj(camW.q)·(T − camW.p)`;
  - `dist = sqrt(lx² + ly² + (lz > 0 ? 0 : 1e12))`;
  - keep the overall best and the inside-frustum best (both start at 9999999).
- **Refine** around the inside best with step ×0.1 while step > 1e-4.
- Result = clamp(tIn, min, max), else clamp(tAny, min, max).

**Bindings**
- **CameraSettle(cam [, b = true])** 0x7728c0: e2 = b; if b, Update now (0x815a50). Step 18 snaps again.
- **CameraGetSettled** 0x7736a0: true if no NavCam, else !e3. [SIM] not implemented.
- CameraSetNavTarget / TargetOffset / Home / Mode / ResetOnActivate / Chore (0x772c70 / 0x772d70 / 0x772e90 / 0x772fb0 / 0x7734b0 / 0x773590) write the props. SetNavMode maps strings 1–6.
- ChoreGetResetNavCamsOnExit 0x770250 = chore.mFlags & 1.
- NavCam::ResetAll 0x80f960 (from ChoreInst 0x7dcfdb for flag-1 chores; render-skip ≥ 1). No treehouse-path chore has the flag.
- CameraActivate, Push and Pop never touch the NavCam.

### ReticleCameraControl and the pan cam [LOCAL ReticleCameraControl.lua; json]
**cam_nav_treeHouse**
- Props: module_camera + **cam_pan**; lens_61mm.
- H chore = `cam_nav_treeHouse_forestTreehouse_horizontalHideExit.chore` (→ `…horizontalShowExit` after the reveal); V = `…_vertical.chore`.
- Keep Agent On Screen true; Dampening 4; min/max % 0/1; Initial 0.5; Screen Lead 0.15; Sticks to World true.
- Attached with identity local to `cam_nav_treeHouse_parent`: (0.5212, 19.0964, −7.6056), about 17° pitch.
- The chores are 1.0 long, with an embedded `absoluteNode` animation on agent cam_nav_treeHouse:
  - H: truck plus yaw +36° → −31°;
  - ShowExit: x 1.89 → −2.20;
  - V: pitch 0.2° → 5.4°.

**SetCamera**
- The H/V NavCams get "NavCam - Animation" = the H/V chores; min/max = %·length; Dampen 4.
- H targets `obj_reticleProxyPlayer`; V targets `obj_reticleProxyV`.
- H is attached to the player cam's parent node; V is attached to H. Both in Track; RenderDelay(1), Yield, Reset.

**ResetThreaded** (:169–252)
1. V pinned to 0.5.
2. Settle V and H.
3. Proxy at LookHere; settle; place the proxy for x = 0.5; settle.
4. Lock; reticle to (0.5, 0.5).
5. Proxies at the reticle point at depth 7 via cam_reticleV.
6. SyncCamera(true).
- CameraSettle calls are at :220, 221, 233, 234, 236, 237.

**Update** (:387–466, step 11)
- Player proxy `P = LookHere + right·(scale·facing.x) + right·((x − 0.5)·1.4·(−scale))`, with `scale = 0.15/(sp(LookHere).x − sp(LookHere + camRight).x)` (max 0.7).
- Sticks-to-world: reticle = (lspH.x, lspV.y); both proxies re-placed at depth 7.
- **H centres the player (with a lead in the facing direction); V pitches to centre the reticle's world point.** Smoothing comes only from the NavCam (4·dt).

**SyncCamera** (Callback_OnPostUpdate, step 21): cam_nav_treeHouse world pos/rot = cam_reticleV's.

**Depth** is the trigger chore (Q6b).

**Slice coverage:** complete (chores, props, ui_reticle). The engine-made LookHere is the only missing input.

**[SIM] gaps:**
- cam_reticleH/V have the right props, but their **world position is (0,0,0)** (runtime-attached agents get no parent transform).
- The proxies are at (0,0,7); cam_nav_treeHouse is synced to (0,0,0).
- CameraGetSettled is not implemented.

### Q6b. Triggers [EXE PROVEN unless marked; LOCAL Trigger.lua]
**Component and keys**
- `.?AVTrigger@@` (0x74 bytes, ctor 0x6d75b0), created by `AgentModules_Setup` 0x56e950 → 0x6d76a0 iff the props inherit **module_trigger.prop** (whose parent is module_selectable). This happens at agent creation, before the Lua agent-setup callbacks.
- Global list: count 0xdd5800, head 0xdd5804, tail 0xdd5808, link +4, in creation order (scene agent order: cam trigger, then chore trigger).
- Fields: +0x8 agent; +0xc..0x14 the inside-list (std::list of Selectable*); +0x1c Enter name; +0x38 Exit name; +0x54 target name; +0x70 enabled (ctor 1).
- `SetAgent` 0x6d7030 binds four key callbacks (table 0xda973c), then calls 0x42c6a0:

| Key | Callback |
|---|---|
| "Trigger Entered Callback" | 0x6d6ec0 |
| "Trigger Exited Callback" | 0x6d6ee0 |
| "Trigger Target Name" | 0x6d6f00 |
| "Trigger Enabled" | 0x6d6d80 |

- The box comes **only** from the agent's Selectable (Extents).
- Defaults (module_trigger): Game Selectable false; Extents (−.5, 0, −.5)..(.5, .25, .5); Enabled true.
  - trigger.prop: Target "default".
  - trigger_camera.prop: Enter/Exit `Trigger_OnEnterCamera` / `Trigger_OnExitCamera`.
  - trigger_chore.prop: `Trigger_OnEnterChore` / `Trigger_OnExitChore`, Dampen 2.0, Advance Only false.

**Treehouse triggers**

| Agent | Position | Rotation | Extents | Other |
|---|---|---|---|---|
| `trigger_cam_nav_treeHouse` | (0.33, 16, −1.03823) | identity | x ±5, y 0..0.25, z ±6 | Camera Name = cam_nav_treeHouse |
| `trigger_chore_cam_nav_treeHouse` | same | yaw 180° | x ±4.5, y 0..0.3, z ±5.5 | Chore `…depthHideExit.chore` (1.0 s, animates only `cam_nav_treeHouse_parent`) |

- Jesse's box (character.prop): (−.525, 0, −.3)..(.525, 2.1, .3).

**Per frame: step 18, 0x6d83a0, head → tail**
1. Enabled 0 → **skip**: no Exit, list kept.
2. trigSel = its own Selectable.
3. Target name empty → test every Selectable in `[0xdd5740]` of the trigger's scene except itself.
4. Otherwise `Scene_FindAgentInfo(name)` 0x498990 in the trigger's scene → that agent's Selectable. Missing → nothing tested.
5. Test 0x6d7d90:
   - `inside = !target.hidden && OBBoverlap(trigBox@trigWorld, tgtBox@tgtWorld)` (0x9b9330, as AgentCollide: a sphere reject with r = sqrt(max(\|min\|², \|max\|²)), then SAT; SAT internals Open).
   - inside && not listed → push, then **Enter**. Not inside && listed → erase, then **Exit**.
   - The list is updated before the call.
- **Edges:**
  - Empty initial list → a target already overlapping gets Enter on the first resolved update.
  - Only the target's hidden flag counts.
  - A target-name change only swaps the string: the old entry stays, with no Exit (Trigger.lua re-enters itself, :304–308).
  - Agent destroy (0x6d74c0) and `Scene_RemoveAll` (0x6d6fc0) remove entries with no Exit.

**Lua call 0x6d79b0**
- If the Enter/Exit name is non-empty and `GlobalIsFunction`: named-target mode calls `fn(triggerAgent)`; empty-target mode calls `fn(targetAgent, triggerAgent)`.
- The call is a new ScriptThread, resumed immediately inside the loop (0x513790 / 0x518af0 / 0x512b40).
- An empty name calls `_G[targetName .. "Entered"/"Exited" .. triggerName]()` if that global exists.

**Target resolution** [LOCAL; SIM]
- `OnAgentSetupTrigger` sets "player". `Callback_OnSetPlayer` → `Trigger_SetDefaultTarget(Jesse)` → "default" → key callback → "Jesse" (f3).
- Jesse overlaps both boxes from f4 through free walk. So in the exe both Enters fire at about f4, cam trigger first (INFERRED from the run plus the rules).

**Lua handlers**
- `Trigger_OnEnterCamera` (:226): if `cam ≠ name(Camera_GetSceneCamera or SceneGetCamera)` → `CameraPush(cam)` (plus CameraPop only when Exit is ""), then `RenderDelay(3)`.
- `Trigger_OnExitCamera` (:253): a hidden-target wait loop, then CameraPop + RenderDelay(3).
- `Trigger_OnEnterChore` (:280): returns if a thread exists. Adds key callbacks once (Chore change → Exit + Enter; Target change → Exit, then re-Enter if overlapping; Extents / Advance Only / Dampen cache updates). Then `mChoreThread = ThreadStart(MonitorChoreTrigger, trigger, agent)`.
- `Trigger_OnExitChore`: ThreadKill + ControllerKill.
- **MonitorChoreTrigger** (exact):
```
c = ChorePlay(chore, kBGChorePriority = -999); ControllerPause(c)
loop: Yield()
  P = AgentGetWorldPos(trigger); A = AgentGetWorldPos(agent); F = AgentGetForwardVec(trigger, true)
  Zmin = P + F*ExtentsMin.z ; T = F*(ExtentsMax.z − ExtentsMin.z)
  pct = Clamp(|VectorProject(A − Zmin, T)| / |T|, 0, 1)        -- unsigned: mirrors behind Zmin
  L = |T|; cur = mPercent*L; d = pct*L − cur; k = Clamp(dampen*GetFrameTime(), 0, 1)
  if synced and k > 0 and |d| > 0.001 then mPercent = (cur + d*k)/L else mPercent = pct; synced = true end
  mMaxPercent = max(mMaxPercent, mPercent)
  ControllerSetTimePercent(c, advanceOnly and mMaxPercent or mPercent)
```
- Treehouse: F = (0,0,−1), Zmin = (0.33, 16, 4.462), length 11. Jesse at free walk → pct ≈ 0.362.

**[SIM]**
- No trigger system: `mChoreThread` is nil.
- The only `CameraPush` is Game_NewScene's `cam_fx`. This is why `Camera_GetSceneCamera` says "cam_fx": the Lua stack is [cam_fx, Spin, Chore] from the "Camera Push" scene props, and cutscene cuts go through "Active Camera", not the stack.
- In the exe the f4 Enter pushes cam_nav_treeHouse onto the Lua stack.

## Q7. The treehouse free-walk path concretely [LOCAL flows/env_forestTreehouse.flow.json, E/tree.txt; SIM]
**Entering free walk**
- `cs_dragonCostume_19` → Jump `logic_freeWalk` (folder Logic, Background). It sets "Game Selectable" = true on Reuben, obj_bannerBuilder, obj_bannerGabrielForestTreehouseB, obj_chestForestStageTreehouseA/B and obj_standArmor, and "Inventory - Sword Wooden" = 1.
- Then a non-blocking script: `Notification_ShowTutorial( "tut_navigation", 1, 6 ); Wait( 8 ); Notification_ShowTutorial( "tut_walkFast", 0, 6 );`.
- The instance ends at f ≈ 4777; `Dialog_OnEnd` pops Cutscene, so the mode is Navigate.
- Start names confirmed by CRC64: `11dacc1f9ac736c6` = use_trapDoor, `4b6f8b637db4f65d` = use_bannerGabriel.

**Use targets** (all run as Cutscene)

| Agent → node | Verb / icon | World pos | Walk Radius; use dir (world) | Use position (on box) | Effects |
|---|---|---|---|---|---|
| obj_chestForestStageTreehouseA → use_chestA | Search / icon1 | (5.098, 16, 1.5) | 0.5; (−1,0,0) | (4.098, 1.5) → (3.987, 1.5) | Flint and Steel = 1; unselectable; jump-and-return → reveal `#6766e5d0bb8712c1`; use_chestA_1 (5.6 s) |
| obj_chestForestStageTreehouseB → use_chestB | Open / icon1 | (0.5, 16, 5.5) | 0.5; (0,0,−1) | (0.5, 4.5) → (0.5, 4.312) | Shears = 1; same jump; use_chestB_1 (6.03 s) |
| Reveal `#6766…` (iff Flint == 1 AND Shears == 1) | — | — | — | — | "Pan Cam - Chore Horizontal" = `…horizontalShowExit.chore`; **obj_logicalTrapDoor "Runtime: Visible" = true**; trigger_chore "Trigger - Chore" = `…depthShowExit.chore` (restart via the Lua key callback, only if Enter already happened) |
| obj_standArmor → use_armorStand | Look At / icon4 | (−3.366, 16, 3.643) | **2.0**; (0.967,0,−0.254) | (−0.948, 3.008), inside | use_armorStand_1 (5.5 s) |
| obj_bannerBuilder → use_bannerBuilder | Look At | (−1.496, 19, 6) | 0.5; (0,0,−1) | → (−1.497, 4.316) | use_bannerBuilder_1 (14.1 s) |
| obj_bannerGabrielForestTreehouseB → use_bannerGabriel | Look At | (3, 19, 6) | 0.5; (−1,0,0) | → (1.997, 4.309) | use_poster_1 (10.7 s) |
| Reuben → use_reuben | Talk To / icon3 | (−3.206, 16.06, 0.883) | 0.75; (0.999,0,−0.053) | → (−1.617, 0.821) | use_reuben_1 (9.4 s) |
| **obj_logicalTrapDoor → use_trapDoor** (useable_logical, no mesh, Extents (−1,−.05,−.5)..(1,.05,.5); "Scene: Start Visibility" false) | Use / icon1 | (0, 16, −1.5), yaw 180° | 0.6; (0,0,1) | **(0, 16, −0.4)**, inside tri 1 | "Runtime: Visible" = false → Jump `cs_letsRoll` |

- Every optional target sets itself unselectable.
- All targets are reachable from Jesse's start (1.648, 16.004, 0.479), in tri 0.
- Use chores drive `cam_cutsceneChore` and put Jesse on an absoluteNode. [SIM] use_chestA left him at (3.996, 16.004, 1.486), which is the snapped use position.

**After the trapdoor**
1. cs_letsRoll_1 (24.04 s) → `cs_forestWalk`: three choice rounds; Build Choice 1/2/3.
2. → `cs_resourceMontage`: Combat Mode, struggles and QTEs, `Game_PreloadScene("ForestStage")`.
3. → `Struggle_Exit()` → … → **`Game_EndScene( "ForestStage" );`**.
4. `EndScene` (Game.lua:385–402):
   - Navigate popped; UI input off; reticle off; CursorHide;
   - RenderDelay(1); Yield; wait while paused;
   - `SoundStartMusicDriftForSceneChange`; SceneHide; RenderDelay(10);
   - `LoadScript("ForestStage.lua")` → `SceneOpen("adv_forestStage", "ForestStage")`.
- adv_forestStage.scene is not in the slice.

**[SIM] today**
- Direct `Game_UseAgent` on chestA, then chestB: both work, and the reveal fires. **But `AgentIsHidden(trapdoor)` stays true** ("Runtime: Visible" → SetVisible is missing).
- Trapdoor: cs_letsRoll (f5511) → cs_forestWalk (f6235) → resourceMontage (f10755). It is stuck at the punchTrees struggle at f17510.
- The faithful path logs "PathAgentGetUsePosition / WalkBoxesPosOnWalkBoxes not implemented" and does nothing.

**Minimal requirements:**
1. Walk boxes and the path bindings.
2. WalkAnimator velocity.
3. LookHere, NavCam Track and attached-agent world transforms.
4. Reticle on-screen, pick and occlusion.
5. "Runtime: Visible" → SetVisible (REPORT-api-engine: Agent_Setup 0x4ee612–0x4ee683).
6. Triggers.
7. A slice-end ruling.

## Implementation checklist (Dart)
**Slice (tools/mcsm)**
- [ ] Keep `json/wbox` (present) and the scene agent's "Walk Boxes" handle.
- [ ] Rule the slice end: add `adv_forestStage.scene`'s closure, or define a "slice end" at `LoadScript("ForestStage.lua")` / `SceneOpen("adv_forestStage")`.
- [ ] Nothing else is missing for free walk.

**mcsm_game: walk boxes and pathing**
- [ ] A WalkBoxes model:
  - load the stored data; rebuild adjacency (both orientations);
  - flags 0x20 and 0x40 (0.99999); 0x10 is transient.
- [ ] closest_in_tri, FindTri, nearest (−1), and down-ray (radius dropped, the tri-0 quirk), in float32.
- [ ] Portal A* (equal f dropped), LOS prune, the fallback retry, r = 0; length; SampleAtDist.
- [ ] A PathMover per agent (get-or-create from every PathAgent* call):
  - PathTo props; a controller (priority −549, length 1.0) with waiters;
  - step 19: the arrival check first (Kill, no move), then speed = forward `relativeNode` z × time scale × mScale;
  - place at Sample(dist); slerp facing with `min(dt·12.5, 1)`.
- [ ] Bindings:
  - on the path: PathAgentGetUsePosition, WalkBoxesPosOnWalkBoxes, PathAgentGetWalkBoxes, Get/SetSpeedScale, To/ToAndWait/Stop/IsPathing, FacePos;
  - cheap extras: DoesPathReachDestination, GetPathDistanceRemaining, IsBlocked, SamplePath, SetMaxPathLength, ValidatePosition, DisableTri, EnableAll;
  - SceneSetWalkBoxes → write the prop and let the key callback act.

**mcsm_game / mcsm_runtime: WalkAnimator**
- [ ] A component for module_walk_animator agents with the Q4 key callbacks. The forward controller is paused, looping and contribution 0, with **no root motion to the Mover**.
- [ ] A step-20 update exactly as in Q4 (measured velocity, fades, time advance with the min clamp, Stop at zero, chore-moved flag).
- [ ] `AgentGetForwardAnimVelocity` (2.7167 for Jesse), the Forward/Idle controller getters, SetWalkAnimatorPrevPos.
- [ ] Base layers: eyes −548, face −1001, idle random scale and start; walk −549.
- [ ] Don't apply the walk .glb's root translation. Map `v.z` consistently through the left-handed mirror (SP2d-2).
- [ ] **LookHere:**
  - an additional node per WalkAnimator agent, local (0, 1.5, 0), child of the root;
  - AgentGetWorldPos searches bones, then additional nodes, and returns nil if missing;
  - AgentGetLookAtPosition uses find-or-create (replace transforms.dart's `_restNode`);
  - AgentHasNode checks bones only.
- [ ] Push empty AnimOrChore values as **nil**.

**mcsm_game: direct control**
- [ ] Nothing beyond the bindings above, plus MathRotateAroundAxis (degrees), AgentRotateToLocal, and GetFrameTime = unscaled frame dt.

**mcsm_game: selection and reticle**
- [ ] A global Selectable list, partitioned and re-inserted on "Game Selectable" changes. The box is Extents with `max = max(max, min + 0.001)`.
- [ ] AgentAtLogicalScreenPos / AgentAtScreenPos (ray vs box, scene priority, selectable-only early stop); SceneGetSelectableAgents(InCamera); AgentIsOnScreen; AgentDistanceToScreenPos; AgentGetPixelScale; IsAgentAtLogicalScreenPos; AgentSetWorldPosFrom(Logical)ScreenPos; RulesAddAgentSelectionFilter (no-op).
- [ ] **The "Runtime: Visible" → SetVisible key callback at agent setup**, registered before the Lua setup callbacks.
- [ ] The virtual cursor: CursorSetAtScreenCenter warps; relative motion.

**mcsm_game / mcsm_runtime: cameras**
- [ ] NavCam for module_nav_cam + module_camera agents:
  - keys, Mode string coercion;
  - step 18 UpdateAll (inactive pause, Track solver, Time mode, damping, settle, e2/e3);
  - CameraSettle, CameraGetSettled, CameraSetNav*.
- [ ] World transforms for runtime-created agents attached with AgentAttach/AttachToNode (cam_reticleH/V, proxies, dots).
- [ ] Callback_OnPostUpdate (SyncCamera) in step 21; the player renders cam_nav_treeHouse's pose.

**mcsm_game: triggers**
- [ ] A Trigger component for module_trigger agents; the four key callbacks.
- [ ] Step 18 (after NavCam, before the Periodic list):
  - named lookup in the trigger's scene, else every scene Selectable;
  - target-hidden check; OBB overlap (our AgentCollide);
  - an ordered inside-list; Enter/Exit as new threads `(trigger)` or `(target, trigger)`, plus the name-concat fallback;
  - disabled = skip;
  - clear on Scene_RemoveAll; remove on destroy, with no Exit.

**Player (apps/mcsm_player)**
- [ ] Pointer lock / relative mouse in free walk; 0x310 moves; left button 0x1080 with the picked agent.
- [ ] Draw the reticle UI from the ui_reticle agents (cursor, icons, noun and verb text).

## Open
1. The border-vertex corner offsets (0x6c3060/0x6c3c50) are not fully decoded. They matter only for radius > 0, and the treehouse always uses 0. Load the stored values.
2. The initial firing of scene+0x134's "Walk Boxes" callback at scene load (INFERRED).
3. 0x481730 in the velocity sampling (treated as compose with identity), and `[0xe0e560]`.
4. The pick tie-break within one priority, the "blocker*" insertion rule (0x81ca60), and AgentSelectionIsOccluded's internals 0x81e7e0.
5. The NavCam one-frame lag (+0xc8 applied at the next step 16?), and which frame's pose SyncCamera reads.
6. NavCam solver details: anim length 1.0 vs 2.0 (same result for keys 0..1), the far plane cam+0x178, and the aspect source.
7. How often ChoreAgentInst sets the WalkAnimator's chore-moved flag, and whether idle/base chores set it.
8. Whether forward `relativeNode` velocity varies over the cycle for other characters (constant for Jesse).
9. The order of "Runtime: Visible" callbacks (SetVisible, then the reticle's Lua callback) is INFERRED.
10. Mover flag bit 0x2 (Mover SetAgent 0x7dbab0) has no reader found.
11. The 0x9b9330 SAT internals (axes; does touching count?). Treehouse boxes rotate only about Y.
12. Whether a chore's "Active Camera" outranks the layer in `Scene::GetCamera` (0x499cf0/0x49adb0). This decides whether the f4 `CameraPush(cam_nav_treeHouse)` triggers `Camera_OnChange` hiding during the cutscene; the footage contradicts that.
13. Whether ControllerKill on chore-trigger Exit restores cam_nav_treeHouse_parent's pose.
14. The PathMover 3D-facing byte +0x6d and its defaults without a PathTo component.
15. The resourceMontage struggle needs input to reach Game_EndScene (another topic), and the slice end needs a ruling.