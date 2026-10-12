# Chore-driven property values: apply, restore, direct writes (and Q6: movers and pose at chore end)

S1 `GameApp.exe`, read-only RE. Raw dumps (off-repo): `/Volumes/external/mcsm-data/research/2026-10-12/sp4e/H/` (`f_960530.asm`, `f_95ed30.asm`, `f_95fae0.asm`, `f_95f5f0.asm`, `f_95f0a0_etc.asm`, `f_42c200.asm`, `f_42ca00.asm`, `f_68d910.asm`, `f_7dad10.asm`, `f_7dbc90.asm`, `rtti.py`, `propflags.py`, `propflags_all.tsv`).

Tags: **[EXE addr]** read in the code; **[LOCAL]** data or earlier repo reports; **[INFERRED]** fits the code, last step not traced.

**Short answer.** No saved "original value", but a restore exists, chosen per value by flag **0x100000 ("transient")**:
- Transient values are written into the agent's transient set **E** (agent+0x5c), which shadows the runtime props **R**. When the last controller driving the key is removed, the key is **deleted from E** and the agent falls back to R's live value.
- Persistent values (no 0x100000) are written straight into R and never restored.

Axel's track in cs_treeHouse_1's master cut is transient: when the cut ends he is visible again (R = true from "Scene: Start Visibility").

Agent property chain [LOCAL REPORT-api-rest]: `agent.mProps` **X** (agent+0x58) → parents **E** (agent+0x5c, embedded transient set, 0x4a9660) → **R** (runtime props, agent+0xac) → **S** (scene AgentInfo props) → class .prop files. X's write target (+0x4c) is R: Lua writes land in R.

## Q1. How keyframed property values reach PropertySets

**Registration at chore play.** `AnimationManager::AddAnimation` 0x95fae0 (from 0x7de43c, with the top-level ChoreInst controller `ChoreAgentInst+0xc`) walks the ChoreAgentInst's mixer Animation. For each value with kind 5 (`flags & 0xff000000 == 0x05000000`) [0x95ffa5–0x95ffb4]:
1. The key must exist in X (parents searched, 0x42a490(name, 1)); else one retry after 0x6a6a30 on component 0x4eb830; else skipped [0x95ffc0–0x96004c].
2. Target by bit 0x100000 [0x960061–0x960147]: set → **E**, map AnimationManager+0x44; clear → **R**, map +0x38.
3. Copy-down `0x42d6b0(target, name)`: an inherited key gets a local copy in the target [0x960157; 0x42d771–0x42d818] (no-op on E [INFERRED]).
4. Per-key **AnimatedPropertyValue** node (0x20 bytes) in the map [0x960295–0x9603bd]: key Symbol (+0x10), an `AnimationMixer<T>` (+0x18), a `PropertyKeyFunction` bound to (target, key) (+0x1c). **No base value is stored.**
5. `mixer->vt[10](controller, value, …)` adds the chore's per-name mixer as an entry; `mixer.flags |= 0x2000` (force-write next apply) [0x96040d–0x960458].
6. Hooks `0x95f5f0` into controller+0x90 (kill/finish list) [0x960479–0x9604b3].

**Every frame, step 16:** `0x960530(−2)` [call 0x656211] runs `0x95ed30(dst, src, map)` for map +0x38 (dst R, src R) and +0x44 (dst E, src **R**) [0x9606f9–0x960789]. Per node:
1. `base` = the key's current value from **src with parents** (0x42b150(…, 4)).
2. `cv` = the mixer's computed value; `c = cv->vt[3]()` (1.0 when the mixed contribution ≠ 0, else 0.0 — Q4).
3. c ≥ 1 → out = mixed value; c ≤ 0 → out = **base** [0x95ee97–0x95eede].
4. Unless force (0x2000): skip when equal to dst's value (MetaOp 9) [0x95eee0–0x95ef3c].
5. Write via the key function (0x432c80 → `KeyInfo::SetValue`, callbacks queued, flushed at FLUSH #5); clear force [0x95ef5d–0x95ef6c]. Writes into E notify child X (0x42ca00 finds X's key owner = E) [0x42ca39–0x42ca98].

Other kinds from the same function: 4 → Mover; 3/8/9 → SkeletonInstance; values with 0x1000 also go to component 0x804490 (0x7ffb40) [0x95fef1–0x95ff86].

Flag names [INFERRED, community naming]: 0x100000 TransientAnimation, 0x80000 RuntimeAnimation, 0x2000 PropForceUpdate, 0x1000 StyleAnimation. The loader keeps file flags and adds 0x80000 only when neither 0x80000 nor 0x100000 is set [0x5699c4–0x5699e1]: transient is authored.

Census [LOCAL propflags_all.tsv, 2,297 slice chores]: kind-5 values 9,875 transient, 25,257 persistent; "Runtime: Visible" 2,515 transient, 1,296 persistent (0x5080000). "Active Camera" (965) and "Scene: Location Info" (668) are transient.

## Q2. Removal

controller +0x90 → `0x95f5f0(ctrl)` [EXE]:
1. Erase ctrl from the controller set (+0x24, 0x7dbc90); remove it from the SkeletonInstance (0x68d910), component 0x4eb830 (0x69cd80), Style (0x800ab0).
2. Map +0x38 (persistent): `mixer->vt[11](ctrl)`; when `count(+0x18) + inactive(+0x24) == 0` the node is destroyed; **nothing is written** — the last value stays in R [0x95f785–0x95f8ab].
3. Map +0x44 (transient): the same, but on empty first `PropertySet::RemoveKey(E, key)` 0x42c200, which notifies children (0x42ca00, flags 4) before erasing [0x42c615–0x42c684]; the key resolves X → R (the flushed callback seeing R's value [INFERRED]).
4. Unhooks itself.

**When +0x90 fires** [LOCAL REPORT-api-engine]: natural end — the frame after the end is reached, step 2, after +0x8c and deactivation; Kill — immediately; FadeOut — at completion (or at once for t ≤ 0). `ControllerStop` (0x5fc310) fires only +0x94 (contribution 0, entries kept); end-paused chores never fire +0x90.

Zero contribution while registered: out = base (transient: R's live value copied into E — reverts visually, E key stays; persistent: holds). No other restore/keep flag; no snapshot at animation start.

Agent destruction (0x95f260 → 0x95ebf0) stops/kills its controllers and clears both maps.

## Q3. Direct writes while animated

Lua writes go to R.
- Persistent key: while c ≠ 0 the next step 16 overwrites it (equality guard); while c = 0 it is the base and survives; after removal R keeps the later of the two.
- Transient key: the write lands in R, shadowed by E; X is not notified (X's owner is E) [0x42ca96]; reads return E's value; at c = 0 or after removal R's value shows — a write during the animation becomes the restore value.

## Q4. Contribution and fades

`cv->vt[3]` returns 1.0 when the mixed contribution ≠ 0, else 0.0, for every property type (bool 0x91f1d0; float/int 0x6280d0; String/ScriptEnum 0x920c60; Color/Quaternion 0x91f540; Vector3/Polar/AnimOrChore 0x91f440; Symbol 0x91f2c0; LocationInfo 0x920e20; vtables via RTTI `ComputedValueDerived<T>`). So 0x95ed30 never blends with the base: nonzero contribution writes the mixer's value verbatim. Fades and priorities live inside the mixers only [LOCAL REPORT-mouth-mixing §2].

## Q5. Axel

`env_forestTreehouse_cs_treeHouse_1.chore.json` → `resources[137]` = master cut `(Post Ratings) env_forestTreehouse_cs_treeHouse_1.chore` (flags 0x5000, 17.95 s); embedded `resources[3]` for agent Axel: mFlags 8, priority 100000, agent resource; `KeyframedValue<bool>` "Runtime: Visible", valueFlags **0x05100000** (transient), one sample t = 4.064 → false (held before it). So Axel is hidden for the whole cut, the node lives in map +0x44, and when the cut ends `RemoveKey(E)` → X resolves to R = true (agent init copies "Scene: Start Visibility" = true) → SetVisible(true) at FLUSH #5. **Axel is visible from the frame after the master cut ends.**

Contrast: obj_swordWooden (res 27), obj_redstonePile (res 62) are persistent (0x05080000) and stay true. Other persistent Axel tracks: cs_resourceMontage_7 false; cs_dragonCostume_19 true@6.647/false@6.804; cs_letsRoll_1 true; cs_resourceMontage_1 true.

## Q6. Mover, skeleton and frame timing at a chore's end

**(a) Mover keeps the last transform.** `Mover::AddController` 0x7dad10 hooks 0x7daad0 on ctrl+0x90, which removes the controller's entries from the Mover mixers (+0x70/+0x74/+0x78) and marks dirty, writing no transform [0x7daad0–0x7dab69]. `Mover::UpdateAll` 0x7dba80 is frame step 18 (call 0x656234). With empty mixers `Mover::Update` 0x7daf10 leaves node.local unchanged [LOCAL REPORT-transform-values §4]. **The agent stays where the chore left it**; nothing reverts it to the scene placement.

**(b) Skeleton entries drop at once** (0x68d910 removes the controller from the pose mixer +0x40, root mixer +0x44 and per-bone mixers). The pose is recomputed lazily once per frame (0x6939c0 → 0x692470). `SklNode::Update` 0x68cf70: `T += (v.T − T)·w`, Q = v.Q when w > 0.999999 else nlerp from the current: bones fully covered by the remaining layers switch at once; bones with total w < 1 blend from last frame; w = 0 holds. No fade unless FadeOut or authored curves.

**Frame semantics of a non-end-paused chore** [LOCAL REPORT-api-engine 0x5fdc00]: frame N step 2 crosses the length (SetTime(len), flag 0x8) and steps 15–18 and render evaluate it at t = len (last evaluated frame). Frame N+1 step 2: fire +0x8c (end callbacks, nested resumes), then deactivate and fire +0x90 (all entries leave), then set 0x1000. A chore started from a +0x8c callback registers before the old entries leave: no gap (it evaluates at t = 0 until N+2). The Exchange (DlgManager, step 19) sees 0x1000 in N+1; a chore it plays registers at Play (its Mover blocking applies from N+2, the Mover having run at step 18). If the exe has a gap frame (next chore only in N+2), the agent **stays in place** with the remaining layers' pose: a pose pop, not a position pop. **A position pop is our bug.**

## Implementation checklist (Dart)

1. mcsm_chore emits per (agent, key): the mixed value, `contribution ≠ 0`, and `transient = flags & 0x100000`.
2. A transient layer E per agent, read before R (X → E → R → S → class); Lua writes stay in R.
3. Per-agent nodes keyed by Symbol, split transient/persistent, holding the controllers feeding them; created at Play; keys missing from X skipped; persistent creation copies an inherited value down into R; force on every add.
4. Step 16 per node: base = R with parents; out = contribution ≠ 0 ? mixed : base; write into R or E; skip equal unless forced; notify X only when X resolves to dst.
5. On +0x90 (natural end the frame after the length, Kill, FadeOut completion; not Stop or end-pause): remove entries; drop empty nodes; transient → delete from E and notify with the resolved value; persistent → leave R.
6. Lua writes during an animation land in R, hidden by E until removal.
7. Movers never revert node.local at a chore end.
8. Skeleton: drop ended layers at once; bones under total weight 1 blend from last frame.
9. Step 2 order: +0x8c, then +0x90 removal, then 0x1000; a chore started from an end callback registers before the old entries leave.
10. Tests: Axel hidden during the master cut, visible the frame after; obj_swordWooden stays visible; a Lua write during a transient animation shows after removal; the cs6 → cs5 handoff keeps Jesse's node transform.
