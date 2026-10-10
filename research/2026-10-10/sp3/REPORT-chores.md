# How Telltale chores play at runtime, and what the treehouse chores use

S1 `GameApp.exe`, `adv_forestTreehouse`. Research subagent report, saved by the executor (subagents can't write report files). Game-derived outputs (disassembly excerpts, census) are off-repo in `/Volumes/external/mcsm-data/research/2026-10-10/sp3/chores/`.

## Summary

The core of chore playback is traced in `GameApp.exe`. It is simpler than the file format suggests, and our runtime can copy it directly.

**How a chore plays:**
- **Start:** `ChorePlay` creates a `ChoreInst` on a new PlaybackController, with default priority 100 and no looping.
- **Resources:** each enabled resource gets a child PlaybackController with length `mResLength` and priority `mPriority`. These child controllers never advance on their own.
- **Per frame:** after all controllers advance, `ChoreInst::UpdateAll` evaluates three curves from each resource's `mControlAnimation` at the chore time (in seconds):
  - resource time = `Time(t) × mResLength` (the curve is a 0..1 fraction);
  - contribution = `contribution(t)`, multiplied down through the parent chore controller;
  - controller additive-mix = `1 − additive(t)`.
- **Blocks are editor metadata.** The engine never reads `mBlocks` at runtime. Loops are baked into the `Time` curve as a sawtooth: 1,473 resources do this, and 0 of the 9,430 blocks are marked looping or scaled.

**How layers mix:**
- **Per agent:** resources of one agent that produce the same value name are mixed in a per-agent mixer for that chore. That mixer is entered on the agent under the chore's controller.
- **Nested chores** get their own `ChoreInst` on the resource's controller.
- **Order:** mixers sort by priority, highest first. Equal priorities blend with weights normalised by contribution. A higher group replaces lower ones in proportion to its weight. Additive layers add on top of the result, reduced by the additive masks of higher layers.
- **Bone groups:** `mResourceGroupInclude` gives a per-bone weight, Σ include × membership, clamped to [0, 1]. Negative values carve bones out. A value that ends up with weight 0 on every bone is not added at all.

**Endings and joint 0:**
- **Chore end:** the chore releases its pose. Its contribution drops to 0 and lower layers show through. The exception is "end pause" (Chore `mFlags & 8`, or `ControllerSetEndPause`), which holds the last frame.
- **Joint 0:** a full skeleton update runs only the pose mixer. The `#root` (kind 9) values feed only a root-only update path, and they duplicate the pose's root bone. **So joint 0 comes from the pose layer.** This answers the open question in `visual.md` and shows that binding `#root` to the root joint, as in 2f, is wrong.

## Census (treehouse slice: 294 chore files + 40 embedded chores)

From `census.py` over `slices/adv_forestTreehouse/json/chore`.

**Chore `mFlags`:**

| Value | Count | Meaning (community names) |
|---|---|---|
| 4 | 293 | eBackgroundLoop |
| 12 | 1 (`skM1_jesse_moveBackSwordOpen.chore`, a combat prop chore) | 4 + eEndPause |
| 100 (0x64) | 40, all embedded | eChoreCut \| eEmbedded \| eBackgroundLoop |

`mWalkPaths` is empty everywhere.

**Resources:** 6,935 in total, embedded chores included.

| Kind | Count | Notes |
|---|---|---|
| Animation | 3,709 | |
| Agent property track (`mbIsAgentResource`) | 1,410 | 779 property (flags 0x8), 631 "blocking" (flags 0x10) |
| Chore | 1,349 | 40 embedded |
| LanguageRes | 232 | |
| SoundEventData | 214 | |
| Procedural_LookAt | 18 | all embedded objects; earlier docs mention only embedded chores |
| SoundEventSnapshotData | 3 | |

- **Disabled** (`mbEnabled = false`, skipped by the engine): 123 Animation, 27 Chore, 27 LanguageRes, 24 SoundEventData.
- `mbNoPose` is never true.
- ChoreAgent `mFlags` is always 0 and `mAgentEnabledRule` is always empty.

**Blocks:** 9,430 in total, 0 looping, 0 with `mScale ≠ 1`.
- **Per resource:**
  - Animation: 225 have none (and an empty `Time` curve), 2,336 have one, the maximum is 26.
  - Chore: the 40 embedded ones have none; the maximum is 200 (blink chores inside long idles).
- **Past the chore's `mLength`:** 1,462 blocks (≥ 2 s over: 1,035; maximum 31.9 s). The engine truncates them, because chore time is clamped to the length.
- **Starting before 0:** 105 Animation, 197 Chore (mood transitions from −0.5 s), 3 SoundEventData, 3 LanguageRes.
- **Block length vs `mResLength`** (non-looping blocks):

  | Kind | Longer | Equal | Shorter |
  |---|---|---|---|
  | Animation | 2,976 | 978 | 1,854 |
  | Chore | 1,273 | 1,073 | 742 |
  | LanguageRes | 0 | 221 | 12 |

  So stretching and holding happen through the `Time` curve, not through blocks.

**Control curves:**
- **`Time`:** every Animation, Chore, SoundEventData and LanguageRes resource has one.
  - 1,799 Animation resources have a plain 0→1 ramp, and 1,726 of those match the block exactly.
  - It is non-trivial on 1,685 Animation and 989 Chore resources; 1,473 of those are sawtooth loops.
  - On 73 Animation resources the ramp ends before the block does, so the last frame holds.
- **`contribution`:** non-constant on 3,516 of 3,709 Animation and 1,180 of 1,349 Chore resources (fade envelopes of 0.1–0.25 s), and on all audio resources.
- **`additive`:** present on every Animation and on 97 Chore resources. It is non-zero on only 55 Animation resources:
  - face moods (`*_face_mood*A`);
  - blinks;
  - `*_add` gestures;
  - `skM1_idle_minecraftGM.anm`;
  - `skm1_minecraftGM_additiveBlocker_add.anm`.
- **`absoluteNode`** (kind 7, TargetedMover): in 163 Animation and 51 Chore control animations.
- **Tangent modes:** `Time` uses mode 2 (linear) on 12,756 keys; `contribution` uses mode 4 (flat) on 19,842 keys.

**Priorities:**

| Kind | Values (count) |
|---|---|
| Animation | 25 (885), 85 (492), 1 (444), 70 (416), 50 (391), 2 (235), 90 (226), 100 (151), 300 (57), 450 (55), 320 (42), 200 (32), … |
| Chore | 95 (686), 98 (357), 1 (208), 10 (18), 500 (9), 100 (9), 300 (7), … |
| Agent tracks | 100000, all of them |
| LanguageRes, SoundEventData | 1 |
| LookAt | 1 or 2 |

**Resource `mFlags`:** the bit names follow TelltaleDevTool's list. Bits marked "EXE" are confirmed in the executable.

| Kind | Flags (count) |
|---|---|
| Animation | 0x1 eFilterMoverAnimation (2,598, EXE); 0x10000 mirror (3, EXE) |
| Chore | 0x1 (1,046); 0x1000 cut (31); 0x5000 cut + master cut (9); 0x2000 clip (7) |
| LanguageRes | 0x100 first subtitled (49); 0x200 last subtitled (50); 0x300 (11) |

**`mResourceGroupInclude`:**
- Most common sets:

  | Kind | Set | Count |
  |---|---|---|
  | Chore | {Brows 0.5, Neck 1} | 677 |
  | Animation | {Brows 1} | 414 |
  | Animation | {EyeLids 1, Eyes 1} | 394 |
  | Chore | {Brows 1, EyeLids 1, Eyes −10} | 292 |
  | Animation | {BodyLower 1, BodyUpper 1, Face −10, Root 1} | 243 |

- Values seen: −100, −10, −5, −1, 0.4, 0.5, 1, 2, and a few other fractions.

**Agent property-track keys:**

| Key | Tracks | Notes |
|---|---|---|
| Style Guide / Style Idle / Style Guide2 / Style Idle2 | 220 each | |
| Runtime: Visible | 166 | |
| Lens – Current Lens / Focal Length / Focus Distance / Auto Focus Enabled | 107 each | hashes resolved: 432a016a…, 47be5033…, afecc6c5…, 576db801… |
| Active Camera | 81 | 198 keys, all `"<this chore's name>:<camera agent>"`; 36 differ from the scene agent's name only in letter case |
| four unnamed bools (07c2a8e2…, 00b0bc3a…, f76568ea…, 728028b1…) | 44 each | |
| Scene: Location Info | 37 | |
| Footsteps2 – Volume | 20 | |
| Emitter – Enabled | 12 | |
| Walk Animation – Idle | 10 | |
| Sound Snapshot / Sound Event Emitter / Sound Music / Sound Ambience keys | — | |
| QTE/Struggle, Light, Fog, FX keys | — | |

**Blocking tracks:** flags 0x10, made of `contribution` + `absoluteNode` as a kind-4 mover KV<Transform>. 193 are on characters, 115 on cameras, 98 on meshes, and 215 on agents that aren't in the scene (mostly `obj_lookAt*` targets).

**Nesting, remaps and odd agents:**
- **Nesting depth through files:** 180 chores have none, 55 depth 1, 56 depth 2, 3 depth 3.
- **Remaps:** 47 chore resources carry `Chore- Agent Name Remap` as `{parentAgent: nestedAgent}`, e.g. Sheep05 → Sheep01.
- **44 agent names in chores aren't scene agents:**
  - `obj_lookAt*`, about 320 references, probably created at runtime by the `GenerateLookAtTargets` hook;
  - `default`, 20 references;
  - also MinecraftGM, swords, `ui_*`, `logic_script`, and audio interfaces.
- **Attachments:** 12 ChoreAgent attachments (swords to `wrist_R`), all with `mbLeaveAttachedWhenComplete`.

**Roles** (`census2.py`):

| Role | Chores | Notes |
|---|---|---|
| DlgNodeExchange performance chores | 89 | median 9 s, maximum 60 s |
| DlgNodeIdle background chores (`bg_*_blocker`) | 6 | 1–70 s, slot 1 |
| Prop AnimOrChore / Handle<Chore> | 25 | `Walk Animation - Idle`/`Idle Face`/`Forward`/`Eyes`, look-at axis chores, combat. The idle, walk, face and eyes defaults loop. |
| Scene (fx) | 6 | |
| Logic (struggle/scrubber) | 5 | |
| Nested only | 153 | |
| Unreferenced | 10 | e.g. `adv_forestTreehouse_reubenInTreehouseIdle`, probably used from Lua |

**Style system:** `Style Idles On` is false (`module_style.prop`), and nothing in the scene, chores, dialog or any S1 Lua sets it.

## Semantics

Addresses are in `GameApp.exe`. PROVEN means read from code and/or checked on data; INFERRED means not traced.

**1. Starting a chore (PROVEN).**
- `ChorePlay(chore, [priority], [fromAgent, toAgent]…)` is at 0x76bd30. It:
  - defaults the priority to 100 (0x76bde5);
  - puts the argument pairs into the `ChoreInst` remap map;
  - creates a 0xa8-byte PlaybackController;
  - calls `Chore::Play` (0x6eda60), then `Play()`;
  - clears looping (0x76c18c).
- `Chore::Play` sets the priority, sets length = `mLength`, and turns Chore `mFlags & 8` into controller end-pause (0x20000).
- The controller isn't advanced on the frame Play is requested (flag 0x4 is cleared first, at 0x5fdc61), so the first frame shows t = 0.

**2. Per-resource controllers (PROVEN, 0x6ed1a0).**
- Each enabled resource whose optional `Chore Resource- Enabled Rule` passes gets a child controller:
  - flag 0x2: it never advances on its own (0x5fd7aa);
  - its parent is the chore controller (0x5fdfb0);
  - length = `mResLength`, priority = `mPriority`.
- **Resource `mFlags`:** 0x10000 → mirrored; 0x20000 → `absoluteNode` is renamed to `relativeNode` (0x7e08ea); 0x4 → controller 0x10000.
- **Curves:** the `time`, `contribution` and `additive` values are looked up by name in `mControlAnimation` and bound to the controller.
  - A resource with no `time` curve is time-synced to its parent, i.e. it plays in chore seconds (0x5fc4a0). Agent tracks work this way.
- **Adding to the chore:** the resource object's meta-operation 3 ("AddToChoreInst") runs next: Animation 0x8457a0 → 0x569ab0; Chore 0x6ede50; LanguageRes 0x7afa60.
  - It also runs on the control animation itself. That's how agent property and blocking tracks reach their agents.

**3. Time mapping (PROVEN, `ChoreAgentInst::Update` 0x7de590).**
- It's called by 0x7de6c0 with the chore controller's time, at +0x18.
- Resource time = `SetTimePercent(Time(choreTime))` = Time × `mResLength`, clamped to [0, length] (0x5fca50 → 0x5fc7b0).
- So holds, stretches, reverse playback, loops and pre-roll are all expressed by the curve. Blocks are never read.

**4. Contribution (PROVEN).**
- The resource controller's contribution = `contribution(choreTime)` (0x5fce10).
- A child's effective contribution = its own × its parent's (propagated at 0x5fdb4e). So chore-level fades (`ControllerFadeIn/Out/To`, 0x5fd110) scale every resource.

**5. Additive mask.**
- PROVEN: controller field +0x4c = 1 − `additive(t)` (0x5fc500).
- PROVEN for the float mixer (0x926aa0):
  - each entry contributes a factor of 1 − a·c;
  - the minimum over a priority group multiplies a "remaining" term that applies to lower groups;
  - additive components accumulate across all groups, scaled by that remaining term;
  - so an entry with mask 1 at contribution c suppresses lower-priority additive layers by (1 − c).
- The names fit: `additiveBlocker_add`, blinks and moods carry mask 1.
- INFERRED: the skeleton mixer does the same per bone. It uses +0x4c in the same way, at 0x9e7515.

**6. Mixer.**
- **Ordering (PROVEN):**
  - entries sort by controller priority, highest first; ties keep insertion order (0x6b3680);
  - entries with effective contribution < 1e-5, or value flag 0x1 (disabled), are parked as inactive (0x6b3710).
- **Composition (PROVEN for float, 0x926aa0 / 0x9270dd):**
  - each equal-priority group gives Σ(wᵢ/Σw)·vᵢ, with group weight = max wᵢ;
  - groups combine from lowest to highest: `r = lerp(r, gᵢ, wᵢ/maxW)`;
  - processing stops early once a group's weight is ≥ 0.99999 and nothing additive is pending;
  - so full-weight higher priorities replace lower ones, and lower layers show only through fades and masks.

  This agrees with Telltale-Editor's reimplementation (community). INFERRED: per-bone skeleton mixing follows the same algorithm.
- **Two levels:**
  - PROVEN: per `ChoreAgentInst`, one mixer per value name/type/kind gathers that agent's resources, each with its resource controller (0x7df970 → map at +0x60).
  - PROVEN at the call site: those mixers are added to the agent's skeleton and property set under the chore's controller (0x7de43c → 0x95fae0). The internals of 0x95fae0 were only partly read.
  - PROVEN: a nested chore's `ChoreInst` lives on its resource controller (0x6ede50 → 0x7dd010).
  - INFERRED consequence: at agent level the nested chore competes with priority = its resource's `mPriority` (95/98 for moods and blinks), scaled by the parent chore's contribution.

**7. Resource groups (PROVEN, 0x7df970).**
- If `mResourceGroupInclude` isn't empty, each bone gets w_b = clamp(Σ_g include_g × membership_b,g, 0, 1). Membership comes from the skeleton's `mResourceGroupMembership`, or its group → bone table.
- Then:
  - every bone has w = 0 → the value is dropped;
  - some bone is below 1 → a mask is attached;
  - every bone is 1 → no mask.
- Kind 3/9 values use their single bone's weight.
- **Under a non-empty include, these are dropped:** non-skeletal values, and values on agents without a skeleton. The exceptions are a global flag (0xdd13f8; INFERRED to be "Chore Agent Group Filter Includes Nonskeleton", default false) and ChoreAgent `mFlags & 2`.
- **Never added to agents:** values named time/contribution/additive, and kind-7 values.
- With `eFilterMoverAnimation`, kind-4 mover values are skipped (0x569bcd).

**8. End of a chore (PROVEN, 0x5fd790, 0x5fdc00).**
- When time passes the length:
  - looping wraps with fmod;
  - end-pause clamps to the length and pauses (flags |= 0x28), so the chore keeps contributing and holds its last frame;
  - otherwise time clamps and the chore is marked "ended".
- On the next update:
  - end callbacks fire (ChorePlayAndWait / ControllerWait);
  - the controller stops: it's deactivated, its contribution is zeroed and mixers are notified;
  - child resource controllers are stopped through callbacks 0x5fd2d0 and 0x5fe590;
  - the pose is released to the lower layers.

**9. Curve evaluation (PROVEN, `KeyframedValue<float>` 0x5bd1c0, 0x5bd090).**
- Before the first key, the first value holds; after the last key, the last value holds.
- **Tangent modes:** 1 stepped, 2 linear, 3 smooth (Catmull-Rom from the neighbouring keys), 4 flat (zero tangent).
- Mixed segments use Catmull-Rom; a linear side's control point is 2v₀ − v₁.
- `mbInterpolateToNextKey` isn't consulted.
- So contribution fades (mode 4) are eased, not linear.

**10. Joint 0 and `#root`.**
- PROVEN: the full update of `SkeletonInstance` (0x692470) calls only the pose mixer (0x68e030). The root mixer (0x693a10) runs only on the root-only path, which 0x6939c0 chooses when +0x54 is 0.
- **Data check:** across 223 character clips (Jesse, Axel, Olivia, Reuben), the `#root` and pose root channels are identical at their keys. The median translation difference is 0, and rotation differences come only from different key timing.
- **Recommendation:** drive joint 0 from the pose layer, and drop `#root` from full evaluation.

**11. Agent remap and "default".**
- PROVEN: a `ChoreInst` resolves agent names through its own map, then up the parent chain (0x7dce00).
- Remap maps are stored as `{parent: nested}` (data). INFERRED: the runtime inverts them.
- INFERRED: `default` agents (20, in prop and look-at axis chores) get the owning agent passed as the pair ("default", owner). A TWD mod calls `ChorePlay(c, p, "default", agent)`.
- INFERRED: agent lookup is case-insensitive, from Symbol hashing and the camera names that differ only in case.

**12. Property tracks.**
- PROVEN: they go through the same value path, into per-name mixers of their type. Strings and bools step (tangent mode 1).
- INFERRED:
  - string/bool mixing: the top priority wins, with TE's ≥ 0.5 rule for additive values;
  - `Active Camera` values are `"<chore>:<camera>"`: the camera is the part after the colon, and the chore prefix is used for camera layers (the "Legacy Chore Camera Layers" pref);
  - blocking tracks drive the agent's mover, which places and orients characters, cameras and look-at targets. The reference frame is untraced.

**13. Idle and style.**
- PROVEN (Lua): `Project.lua` sets the background idle slot base priority to −500, idle slots 1–10 to "immediate" transitions, and `Style Idle Transition Time` to 0.2, and it calls `StyleIdleUsePersistentBehavior()`.
- PROVEN (data): DlgNodeIdle has an `mhIdle` chore (or null), `mIdleSlot` 1, and override options = use defaults.
- INFERRED: style idles are off in the treehouse, because `Style Idles On` is false. Characters idle on the slot idle chores (`bg_*_blocker`) and on the prop `Walk Animation - Idle`/`Idle Face`/`Eyes` chores under the exchange chores.

**Side findings:**
- `Project.lua` sets `module_camera` `Clip Plane - Far` = 600 and `Clip Plane - Near` = 0.25. This confirms what the unnamed camera floats in narrative.md are.
- **Resolved key names** (should go into `docs/formats/narrative.md`):

  | Hash | Name |
  |---|---|
  | 5204a0ae… | `Walk Animation - Forward` |
  | 066fa99e… | `Walk Animation - Idle Face` |
  | 1a23907d… | `Walk Animation - Idle` |
  | a0cdef2c… | `Chore Resource- Targeted Blocking Agent Names` |
  | ed39f3e4… | `Chore Resource Property- Clip Resource Filter` |
  | 7ed5ab1e… | `Struggle - Scrubbable Chore` |
  | 72502b1e… | `Chore Scrubber - Chore` |
  | 6e40013e… | `Sound3d: Draw Min/Max Spheres` |

## Start API

**Lua C functions** (S1 registration addresses are in `lua_registrations.tsv`):
- **Used in the treehouse closure:** ChorePlay, ChorePlayAndWait, ChoreGetLength, ControllerKill, ControllerSetLooping, ControllerGetLength, ControllerGetTime, ControllerSetTime, ControllerSetTimePercent, ControllerIsPlaying, ControllerSetEndPause, ControllerGetChore, ControllerIsPaused, ControllerPause, ControllerPlay, ControllerSetTimeScale, ControllerWait.
- **Also worth supporting:** ControllerFadeIn/Out/To, ControllerSetContribution/Priority/Stop, IdleSetSlotDefaults*, StyleIdleUsePersistentBehavior.
- S1 has no `ChoreStop`: use ControllerKill or ControllerStop.

**Engine-side starts:**
- DlgNodeExchange `mhChore`: 89 chores, with voice lines as LanguageRes resources;
- DlgNodeIdle into idle slots: 6 chores;
- Logic nodes setting `Handle<Chore>` properties that Lua systems consume (Struggle, ChoreScrubber);
- the prop WalkAnimator and idle keys;
- Procedural_LookAt axis chores, scrubbed by angle;
- scene fx chores.

The dialog's exchange-chore priority is unknown.

## Recommended runtime model

**Data:**
- **`Controller`:**
  - time, length, timeScale, priority;
  - ownContribution, and effective = own × parent;
  - additiveMix;
  - flags: playing, paused, looping, endPause, manualTime, timeSynced, mirrored, active;
  - parent and children;
  - fade state;
  - ended and stopped callbacks.
- **`ChoreInst`:** chore, controller, remap, parent `ChoreInst`, agent instances.
- **`ChoreAgentInst`:** the agent, and its bindings (resource controller plus time/contribution/additive curves). It also keeps a map from value key → `Mixer`, where each mixer entry is (value, resource controller, per-bone mask).
- **`Mixer<T>`:** one per agent value. Above them sits a top-level agent mixer, whose entries are the per-chore mixers under their chore or nested-resource controller.

**Per frame:**
1. Advance all root controllers by dt × timeScale. Handle loop, end-pause and end; fire callbacks; stop and release.
2. Run Lua and the dialog.
3. For each active `ChoreInst` and each of its `ChoreAgentInst`s, evaluate the curves at chore time. Set each resource controller's time, contribution and additive mix.
4. Evaluate agents:
   - skeleton: pose mixer → per-bone blend (`lerp`/`nlerp` by weight) → the bone rule R·S·T;
   - properties: Visible, Active Camera, Lens, Location Info;
   - mover/blocking: the agent's transform.

**Rule status:**
- Implement as PROVEN: sections 2–4 and 6–10.
- Treat as INFERRED: section 5's skeleton additive mask, sections 11–13, and the blocking reference frame.

## Open questions, ranked by visible impact

1. **What sits under exchange chores, and at which priority:** the dialog's exchange-chore priority, the IdleManager slot priorities, and the WalkAnimator idle chores. Without this, characters pop or T-pose between lines.
2. **The blocking/mover frame:** is the kind-4 `absoluteNode` in world space, scene space, or relative to the agent's start or attachment? And how do the 631 blocking tracks (characters, cameras) combine with the scene transform?
3. **Camera selection:** how `Active Camera` resolves (the `"<chore>:<cam>"` form), how layering works when several chores set it, and which nav camera applies when none is active.
4. **Partial total weight:** `SklNode::Update` blends against its stored "current" transform. Is that the rest pose each frame, or last frame's result? This matters for fades with nothing underneath.
5. **The Procedural_LookAt runtime** (18 resources) and the generated `obj_lookAt*` targets.
6. **The skeleton mixer's additive mask and per-bone early-out** (55 resources: moods, blinks).
7. **Mixing of String/bool/Handle properties** (Visible, Lens): the highest priority wins, or the ≥ 0.5 rule.
8. **`Style Idles On` = false:** does the engine honour it for the 220×4 style tracks?
9. **ChoreAgent attachments at runtime** (12, swords).
10. **Smaller items:** Chore flag 4 (background loop), "Chore Crossfade", and the default of the global group-filter flag.

## Files saved

- **Repo** (scripts only, no game data), in `research/2026-10-10/sp3/chores/`: `census.py`, `census2.py`, `lua_reg.py`, `global_syms.py`, `root_vs_pose.py`.
- **Off-repo,** in `/Volumes/external/mcsm-data/research/2026-10-10/sp3/chores/`:
  - `census.json`, `census.txt`, `census2.json`;
  - `lua_registrations.tsv`, `global_symbols.tsv`, `vtables.txt`;
  - `exe_address_map.txt`;
  - about 25 disassembly excerpts (`*.asm`);
  - `root_vs_pose_*.txt`.
- Community reference repos were cloned by a helper agent into the session scratchpad, under `scratchpad/repos/`.
