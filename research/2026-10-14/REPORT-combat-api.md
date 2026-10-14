# Combat and movement bindings: all 12 are implemented and every test passes

**The patch** is at `/Volumes/external/mcsm-data/research/2026-10-14/combat/combat.patch` (983 lines; 5 files, +917 lines, nothing deleted).
- It was built from a worktree at `f93b076`. `git apply --check` passes against `/Users/nk2/Desktop/mcsm`, whose HEAD is now `1ed8275`.
- The worktree has been removed.

**What it changes:**
- New `packages/mcsm_game/lib/src/api/combat.dart`, with `bindCombatApi`, the physics movers, and `facePoint` / `setDirection`.
- New `packages/mcsm_game/test/api_combat_test.dart`: 15 tests.
- `session.dart` (+10 lines): the import, the `bindCombatApi(this)` call, and a `periodics` list of `bool Function()` walked newest-first at the start of the Periodic step.
- `walk_boxes.dart` (+51 lines): a general `ray(origin, dir, {r, height, includeDisabled})`, which is 0x6c4bd0 in its general form. The existing `downRay` is untouched.
- `docs/formats/engine-api.md`: a new section, "Combat and movement".

**Verification:**
- The whole `dart test` run in `packages/mcsm_game` passes (310 tests, including the episode data test that plays through to `adv_wilderness`). That run was before a final comment-only edit; I re-ran `dart analyze` afterwards, and `combat.dart` and the test file are clean and formatted.
- **Git config side effect:** the worktree first showed every file as modified (file modes on exFAT). I set `core.fileMode=false`, which wrote to the shared `/Users/nk2/Desktop/mcsm/.git/config`. I put it back to git's default `filemode = true`; the original was `true` or the default. The other agents' worktrees were affected for those few seconds.

**How I found the addresses.** Binding addresses come from `/Volumes/external/mcsm-data/research/2026-10-12/sp4/lua_bindings.tsv`, the registration table. Everything else was read in `full_text.asm` with `research/2026-10-12/sp4/fn.py`. All facts below are [EXE] unless tagged.

## Per function

**AgentFacePos(a, pos)** 0x783af0 → returns nothing.
- It calls `Node::FacePoint` 0x6b1c80, which:
  1. converts pos into the parent's frame: `conj(parentWorldQ)·(pos − parentWorldPos)`;
  2. subtracts the **local** position;
  3. normalises with the eps rule;
  4. calls `Quaternion::SetDirection` 0x677d10 on an identity quaternion and writes the result as the **local** rotation, at once.
- **SetDirection:** the identity is kept unless `|dir|` is in [0.99999899, 1.00000095] (floats 0xc43f98 / 0xc46db0). Otherwise it is `SetEuler(−asinf(y), (float)atan2(x, z), 0)`.
- So it is a **full look, pitch included, roll 0**. Facing your own position resets the rotation to identity.

**PathAgentFaceAgent(a, b)** 0x726130 → returns nothing; it needs both agents.
- b's world position goes into a's frame (`conj(a.worldQ)·(b − a)`), its local y is set to 0, it goes back to world, then FacePoint.
- **Open item:** `PathAgentFacePos` 0x725c60 does the same thing and also ends in 0x6b1c80. The existing `pathing.dart` version composes a yaw onto the current rotation instead. It agrees for upright agents, but not for pitched or rolled ones, and not in the float details. It could switch to the exported `facePoint`; I left it alone because it is outside this set.

**AgentTurnTowards(a, degPerSec, pos)** 0x787e90 → returns a boolean "done".
- It is one frame's step per call; the Lua calls it every frame.
- The step is `f32(deg·0.0174532924) × [0xdd3cec]`. That address is the frame dt, not scaled by the scene time scale.
- The angle is `(float)atan2(l.x, l.z)`, where l is pos in a's world frame.
- If `step > |angle|`, it turns the whole angle and returns true. Otherwise it turns ±step (0 when the angle is 0) and returns false.
- The new local rotation is `local ⊗ SetEuler(0, turn, 0)`, with no renormalising.
- With no agent it returns false; the boolean is pushed either way.

**PhysicsMoveAgentToByTime(a, pos, T, applyToNode, gravity)** 0x71e490 → 0x6431f0, and **PhysicsMoveAgentToBySpeed(a, pos, speed, …)** 0x71e5c0 → 0x643760. Both return nothing.

*Creating a move:*
- MoveTo always **stops the current move first** (0x642cd0 with no callback). If the squared distance to the target is below f32(1e-8), it stops there.
- Otherwise it creates a new object. It is an ObjData on the node and also a **Periodic** whose constructor 0x642730 prepends it to the Periodic list at 0xdd4d00. The frame walks that list at 0x656241 (newest first), and Update is vtable slot 1, 0x642fd0.
- The start is the node's **local** position (+0x2c); the Lua passes world positions as if they were local.
- Velocity is `Δ·(f32(1/T)·|Δ|/|Δ|)`.
- With gravity: `a.y = −9.8` and `v.y = Δy/T − T·(−4.9)`, a ballistic arc that lands on the target.
- BySpeed computes `T = |Δ|/speed`. **At a distance of exactly 0 it does nothing**, not even a stop.

*Each update:*
- `dt = (GetTotalTime − last) × S`, where `[0xdd3cf8]` is the total time and S is the scene time scale at agent+0x54 → +0x20.
- elapsed += dt. When elapsed ≥ T the move is marked done and **the last position write is skipped**, so the agent stops one step short of the target. This is a faithful quirk; the tests cover it.
- Otherwise it writes `start + (v·t + ½·a·t·t)` to the local position, when applyToNode (arg 4) is set.
- A finished move stays in place. The exe re-fires the done-moving callbacks every update; S1 registers none.
- A destroyed agent's move is dropped. In the exe the destructor calls Stop.

*Port:* `PhysicsWorld` is kept per session through an Expando, so it survives LoadScript. Updates go through `session.periodics`.

**PhysicsStopMovingAgent(a [, fireDone])** 0x71f940 → 0x642cd0(a, fireDone, 1). Arg 2 is read only when there are 2 or more arguments.

**ControllerFadeIn(c, t [, eased])** 0x74b9d0 → 0x5fd080.
- If t > 0 and the effective contribution (+0x1c, own × the parents') is not 0: set the contribution to 0, then fade back to **that value**, not to 1. The existing `Controller.fadeIn` fades to 1, so I didn't use it.
- If t > 0 and it is 0: set it to 0 and cancel any fade.
- Then, whatever t is: activate (0x5fd750(1)), set fresh and unpaused.
- Eased (arg 3) is not modelled: S1 never passes it and `Controller` has no public eased fade.

**AgentIsUnderCursor(a)** 0x77ce00 → 0x655430 → 0x6551f0.
- It finds a's Selectable in the global list (0xdd5740) and hit-tests it at cursor 0's integer pixel (0x566f60) through the agent's scene camera (0x81af90).
- There is no hidden or occlusion test; the Lua checks `AgentIsHidden` itself.
- It returns false when there is no agent, Selectable or camera.

**ChoreGetBlockingKeysTable(chore, agentName)** 0x76d640.
- No chore agent → nil.
- The resource is `"<agent> blocking"` (0x6f4e50, ' blocking' at 0xc4d4b4), matched by Symbol among **all** the chore's resources.
- **The exe creates an empty one when it is missing (create flag 1).** I don't replicate that mutation; the result is nil either way.
- For each value whose `flags & 0xff000000 == 0x04000000` and that dynamic-casts to `KeyframedValue<Transform>`, it makes one table. Each key adds 9 numbers: time, tangent, translation xyz, rotation xyzw.
- Indices **start at 1 and continue across tables**. All tables are returned; nil is pushed when nothing was written.
- [INFERRED] Our model keeps CPBV paths apart from controls, so walk paths are listed after the plain controls.

**AgentGetControllers(a)** 0x7888f0.
- It walks the AnimationManager's controller `std::set` (pointer order) into a 1-based table, or `{}`.
- Ours: the resource controllers of every playing chore (nested ones included) whose binding targets the agent, in play order [INFERRED order].
- It is only reached under `IsToolBuild()`, so it is dead in retail.

**WalkBoxesGetClickPos([wbox | _, scene])** 0x72e500.
- One argument: that walk box and the bottom scene. Two: arg 1 is ignored and the scene's own boxes are used (0x724ae0). Otherwise: the bottom scene's boxes.
- No walk boxes or scene → ScriptError and nil.
- The ray starts at the camera's world position and goes through the cursor pixel (0x5f9d10 → 0x5f9040: pixel clamped to the render area, `(W/2 − px, H/2 − py, (H/2)/tan(…))` rotated and normalised).
- The ray test is 0x6c4bd0, called as `(origin*, dir, radius 0, out*, includeDisabled 0, height −1)`:
  - each tri's plane hit is `o − dir·(n·(o−v0))/(n·dir)`, or (0,0,0) when that denominator is 0;
  - the hit is clamped into the tri and ranked by 3D distance (xz distance with a height test when height ≠ −1);
  - a distance under 1e-5 returns at once, and tri 0 seeds the best.
- With no camera I return (0,0,0) [INFERRED]; the exe would dereference null.

**CameraGetWorldPosFromLogicalScreenPos(cam, pos, depth)** 0x7738d0 → 0x5f8b20.
- pos goes through LuaToVector2.
- The depth is raised to the near clip (+0x174) when below it. There is no "agent depth below 0.001" rule here.
- The camera-space point is `(depth/f)·(−W·x + W/2, −H·y + H/2)` at that depth, then placed in the world.
- No agent or no Camera → (0,0,0). The near clip is read from "Clip Plane - Near", as `rest.dart` does [INFERRED key].

## Open items
1. `PathAgentFacePos` should use FacePoint, as described above.
2. Periodic order is approximate: the physics movers run first in the Periodic step, ahead of subtitles and PathMovers. The exe interleaves every Periodic newest-first by creation time.
3. Not modelled:
   - the done-moving callbacks (`PhysicsSetDoneMovingCallback` is unbound; 0x642c70 fires the Callbacks object at 0xdd8cbc with the agent's name);
   - the ground-bounce branch (+0x81), and the Through*/mode-1 movers;
   - eased fade-in;
   - the empty resource that ChoreGetBlockingKeysTable creates when one is missing.
4. When the "Clip Plane - Near" key is missing, the Camera's real default at +0x174 isn't known.
