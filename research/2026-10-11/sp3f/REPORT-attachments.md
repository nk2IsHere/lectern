# SP3f research: Jesse's sword and the D1 prop attachments (2026-10-11)

**Question.** In the shipped game, Jesse holds a wooden sword from the first interior shot of the treehouse opening. In our player it never renders, even though the event log says `visible obj_swordWooden true` at t ≈ 0.017. How does the game put the sword in his hand? What does our pipeline lack? And which other D1 agents are missing or unattached?

**Short answer.**
- The sword is an ordinary agent of `adv_forestTreehouse.scene` (`obj_swordWooden`), and its mesh is converted.
- Nothing ever attaches it to Jesse:
  - the game attaches it through `ChoreAgent::Attachment` in the nested hold-sword and swing chores: target `MinecraftGM`, which the remap turns into `Jesse`, on bone `wrist_R`, with an identity offset;
  - the engine writes that as the agent's `Scene: Location Info` property;
  - the agent's LocationInfo handler then re-parents its node under the bone.
- After that, the sword's `absoluteNode` mover (a fixed grip transform) is its local transform under `wrist_R`.
- Our engine parses `Attachment` and discards it, and the binding has no runtime re-parenting. So the sword stays a scene root and the grip transform is applied in world space. That puts it at about (0.03, −0.05, −0.08), roughly 17 m below Jesse's hand. It renders, but no camera ever sees it.
- The 3c report blamed this on M8, "missing chore agents unlogged". That is wrong: `obj_swordWooden` is never a missing agent.

**Tags.** Every claim carries a source tag and a status:
- Source tags: `[LOCAL: …]` (converted data, our code or probe output), `[footage t=…]`, `[exe 0x…]` (GameApp.exe disassembly, from the existing full `.text` listing).
- Status: **P** = PROVEN, **I** = INFERRED.

**Time bases.**
- Chore t is `cs_treeHouse_1`'s time. Runtime t is about chore t plus one frame (3c).
- Footage t = chore t + 258.23 s. This is anchored on the cut to `cam_olivia_OTS`: chore 8.266 s = footage ≈ 266.5 s.

## 1. What the shipped game shows

| Claim | Tag |
|---|---|
| From the first interior shot, Jesse holds a wooden sword in his **right** hand (image left in the OTS shot). He swings it overhead at 266.6 s, then holds it blade-up near the stand. It stays in hand through the choice screen (≥ 279 s). | P [footage t=266.6, 267–279 (1 fps sheet), 268.5] |
| Before 266.5 s the shot is a far exterior (`cam_cutsceneChore`), and Jesse's hand can't be resolved there. | P [footage t=264–266] |
| The player in this footage picks a choice rather than letting the timer run out. After ≈ 279 s the footage leaves D1's default-choice path, so `cs_treeHouse_7`'s sheathing can't be checked against it. | P [footage t=276–279] |

## 2. Where the sword comes from

| Claim | Tag |
|---|---|
| `obj_swordWooden` is a scene agent of `adv_forestTreehouse.scene`. It is not created by Lua, not in another scene, and not a chore-only agent. | P [LOCAL: json/scene/adv_forestTreehouse.scene.json] |
| Its scene props:<br>• parent `obj_swordWooden.prop`;<br>• `Scene: Start Visibility` = false;<br>• `Scene: Location Info` = {agent "", node 0, rot identity, trans (0.1785, 17.5968, −5.7184)}, so it is **unattached in the scene**;<br>• `Render Lighting Groups` {obj_swordWooden.d3dtx → b756933e692222b9}. | P [LOCAL: same] |
| `obj_swordWooden.prop` has parent `useable_renderable.prop` and sets `D3D Mesh` = obj_swordWooden.d3dmesh, Extents (±0.032, ±0.355, −0.358…1.145) and the reticle "sword". It has no attach keys. | P [LOCAL: json/prop/obj_swordWooden.prop.json] |
| Converted:<br>• `meshes/obj_swordWooden.glb` (bounds z −0.358…1.145, so the blade runs along +Z);<br>• fscene **root** node `n:DNHQ6V8000054`, whose child `obj_swordWooden/obj_swordWooden` instances the glb;<br>• manifest `outputs.meshes`. | P [LOCAL: meshes/, scenes/adv_forestTreehouse.fscene, manifest.json] |
| No Lua is involved:<br>• `ForestTreehouse.lua` has no AgentAttach, sword or look-at references;<br>• the opening path's engine-call list has no `AgentAttach`/`AgentCreate`. | P [LOCAL: lua-analysis/ForestTreehouse.disasm.txt; sp3/scenario/opening_path_calls.csv] |

## 3. The attach mechanism (exe), end to end

### 3.1 `ChoreAgent::Attachment` is applied by a controller callback

| Step | Tag |
|---|---|
| `ChoreAgentInst::SetController` (0x7df430) hooks two callbacks on the controller:<br>• 0x7deb10 on the `ctrl+0x94` list (play-state changed: 0x5fd750 sets flag 0x10, then calls the list);<br>• 0x7de9d0 on `+0x90`.<br>A parent chore's `+0x94` list also carries 0x5fe590 for each resource controller, which mirrors the parent's state into the child and fires the child's `+0x94` list. | P [exe 0x7df430..0x7df5c5, 0x5fd750, 0x5fe590] |
| 0x7deb10 does nothing unless the chore agent has `mbDoAttach` (`ChoreAgent+0x50`). | P [exe 0x7debdb] |
| Controller now active (`ctrl+0x2f & 1`):<br>1. Read the agent's `Scene: Location Info` (Symbol 0xdd5888, initialised from "Scene: Location Info" at 0xc042f0) from `agent+0xac`. If there is none, stop.<br>2. If `mAttachTo == "nothing"`, set agent = "" and node = empty, and keep the transform.<br>3. Otherwise: name = `ChoreInst::Resolve(mAttachTo, recurse=1)` (0x7dce00), then a scene-agent lookup (0x4ec9d0).<br>4. **If that isn't found, the value is written back unchanged.**<br>5. If found, mAttachmentAgent = target name and mAttachmentNode = Symbol(`mAttachToNode`).<br>6. If `!mbAttachPreserveWorldPos`, the transform = (`mAttachQuat`, `mAttachPos`) (0x6d8ce0). Otherwise it is the local transform that keeps the world pose.<br>7. Write it back (0x4d6b00). | P [exe 0x7dec8a..0x7df2cd] |
| Controller inactive, with `!mbLeaveAttachedWhenComplete`: LocationInfo agent = "" and node = empty, with transform = the agent's current world transform (0x4ebdf0), then written back. This detaches while keeping the world pose. | P [exe 0x7df2fb..0x7df3ed] |
| ChoreAgent layout in this build:<br>• `+0x50` mbDoAttach;<br>• `+0x54` mAttachTo (String, 0x1c bytes);<br>• `+0x70` mAttachToNode;<br>• `+0x8c` mAttachPos;<br>• `+0x98` mAttachQuat;<br>• `+0xa8` mbAttachPreserveWorldPos;<br>• `+0xa9` mbLeaveAttachedWhenComplete. | P [exe 0x7dedd2..0x7dee58, 0x7df2fb] |
| **When it fires.** A nested agent instance's controller is its resource controller. That becomes active when the root chore is played. So the nested attachments apply when `cs_treeHouse_1` **starts** (t = 0), not when their blocks start. | I [the wiring above; ChorePlay→Play not single-stepped] |

### 3.2 `Scene: Location Info` re-parents the node

| Step | Tag |
|---|---|
| At creation, the agent registers 0x4ebfa0 on its `Scene: Location Info` key. | P [exe 0x4eea64..0x4eeb13] |
| 0x4ebfa0:<br>• new parent = 0x6d8de0: find the agent by name (0x4ec9d0) → its root node `agent+0x50`, or, when mAttachmentNode isn't empty, the skeleton bone node (0x68c380);<br>• if the parent changed, attach (0x6b2aa0) or detach (0x6b1fd0) the node;<br>• then set the node's local transform to `mInitialLocalTransform`. If the parent didn't change, the transform is only rewritten when it differs (> 0.001 per quaternion component, > 1e-6 squared translation). | P [exe 0x4ebfa0..0x4ec1a0, 0x6d8de0] |
| LocationInfo memory layout: String agent `+0x00`, Symbol node `+0x20`, quaternion `+0x28`, translation `+0x38`. | P [exe 0x6d8ce0] |
| Lua `AgentAttach(agent, parent, [bool = true])` (0x77d0f0 → 0x4ed470) reads and writes the same `Scene: Location Info` on `agent+0xac`. So **every** attach (scene, chore, clip key, Lua) funnels into this one property and handler. | P [exe 0x77d0f0, 0x4ed470..0x4ed560] |

### 3.3 The mover then places the sword under the bone

| Step | Tag |
|---|---|
| The Mover (0x7daf10) writes the node's **local** transform:<br>• when the node's local differs from what it last wrote, it re-bases its anchor;<br>• the anchor then lerps to the `absoluteNode` mix by weight.<br>Once the sword is under `wrist_R`, its `absoluteNode` is a wrist-local transform. | P [exe 0x7daf10; REPORT-transform-values §4] |
| An attached nested agent's absoluteNode skips the `BlockingValue` wrap. 0x7e06b8 checks the nested agent's `mbDoAttach` and `mAttachTo != "nothing"`. | P check; I full wrap rule |

### 3.4 A second attach path: `KeyframedValue<LocationInfo>` in prop clips

| Claim | Tag |
|---|---|
| `obj_swordWooden_skM1_idle_jesseHoldSword.anm` keys `Scene: Location Info` = {agent "Jesse", node 35f49fbb806ff800 (wrist_R), identity} at 0 s, with flags 0x5480000. The sword plays it in `_1` 12.05–14.72 s (res 24). | P [LOCAL: sp3f-attachments/json/anm] |
| Values flagged 0x400000 have each key's agent-name string resolved up the remap chain (0x569eec → `Resolve(…, 1)`). In the data, all 286 values flagged 0x400000 (across the 309 sword clips and the slice's chores) are `Scene: Location Info`. | P [exe 0x569e80..0x569f1c]; P [LOCAL census] |
| `obj_redstonePile_…oliviaConnectsRedstoneToLamp.anm` uses the same path (Olivia / wrist_R). | P |

## 4. The exact data for the sword in D1

**Agent remaps** (`Chore- Agent Name Remap`, d3f307f7bc0feea8, in `cs_treeHouse_1`)

| Resources | Remap | Tag |
|---|---|---|
| res 50, 51, 52, 59 (idle, swingBig_add, swingFastB, swingFastC_add) | {Jesse → MinecraftGM, obj_swordWooden → obj_swordA_minecraftgm} | P [LOCAL] |
| res 94, 131 (hitArmorStandA) | {Jesse → Jesse, obj_standArmor → obj_standArmor, obj_swordWooden → obj_swordA} | P [LOCAL] |
| res 24 (idle_jesseHoldSword) | none | P [LOCAL] |

**Attachments in D1 (every one with mbDoAttach)**

| Chore (window) | Nested chore and agent | mAttachTo → resolved | Node | Pos / quat | Preserve world | Leave attached | Tag |
|---|---|---|---|---|---|---|---|
| `_1` 2.0–13.97 | idle_mineCraftGMHoldSwordOpen / obj_swordA_minecraftgm | MinecraftGM → Jesse | wrist_R | 0 / identity | false | true | P |
| `_1` 7.93–9.70 | swingSwordBig_add / obj_swordA_minecraftgm | MinecraftGM → Jesse | wrist_R | 0 / identity | false | true | P |
| `_1` 3.26–4.63, 6.71–8.08, 10.97–12.33 | swingSwordFastB / obj_swordA_minecraftgm | MinecraftGM → Jesse | wrist_R | 0 / identity | false | true | P |
| `_1` 5.86–7.23, 9.11–11.10 | swingSwordFastC_add / obj_swordA_minecraftgm | MinecraftGM → Jesse | wrist_R | 0 / identity | false | true | P |
| `_1` 6.71–8.27, 11.03–13.45 | hitArmorStandA / obj_swordA | Jesse → Jesse | wrist_R | 0 / identity | false | true | P |
| `_7` 2.48–19.98, 2.48–17.28 | idle_jesseHoldSwordOpen / obj_swordA_jesse (remap {Jesse→Jesse, obj_swordWooden→obj_swordA_jesse}) | MinecraftGM → **not resolvable** → no change | wrist_R | 0 / identity | false | true | P [LOCAL; exe 0x7dedba] |

All of these resolve to one state: the sword under Jesse's `wrist_R` with an identity LocationInfo transform. Order doesn't matter, and nothing in D1 detaches it. **P**

**The bone**

| Item | Value | Tag |
|---|---|---|
| `wrist_R` | Symbol 35f49fbb806ff800 = joint 36 of `skM1_jesse.skl` (parent elbow_R e6ce74948c2c505a). Present as a node in `rigs/skM1_jesse.glb`. | P [LOCAL] |

**The grip transform: the sword's local under `wrist_R`, which is its mover**

| Source | Value | Tag |
|---|---|---|
| Blocking tracks (flags 0x10, **priority 100000**, contribution 1) | T(q (0.482476, 0.502152, 0.515146, 0.499685), t (0.025703, −0.046465, 0.078597)), \|t\| = 0.095 m. Keys: `_1` res 26 @6.919; `_6` res 9 @0.675; `_7` res 20 @1.086. The blocker's res 23 has contribution 1 and no keys. | P [LOCAL] |
| The idle and swing sword clips | The same constant grip. The `_add` sword clips are empty. | P [LOCAL] |
| hitArmorStandA/B sword clips | A different, spinning grip (t (0.00264, 0, 0.09187), q (−0.5, 0.5, −0.5, 0.5)). At priority 203/153 they lose to the 100000 blocking track. | P data; I outcome |

**Visibility**

| Chore | Behaviour | Tag |
|---|---|---|
| `_1` res 27 | Visible true @6.387. The before-first-key hold makes it true from frame 0 (0x7d5091). Its `Scene: Location Info` track has 0 keys. | P |
| `_7` res 140 | Visible true @17.281, false @17.990. The Petra clip (res 90, prio 300) adds Visible false from +0.533 s and moves the grip toward (0.2686, −0.0381, 0.0437), i.e. sheathing. | P |

**Numbers (Telltale frame, our runtime's own D1 output)** [LOCAL: probe_sword_world.dart]

| Chore t | Jesse wrist_R (world) | Sword if attached (world) | Angle from the OTS camera axis (attached) | Sword as we place it now (world, Telltale frame) | Its angle from the OTS axis |
|---|---|---|---|---|---|
| 9.0 | (0.575, 16.594, 0.539) | (0.659, 16.577, 0.580) | 20.3° | (0.026, −0.046, 0.079) | 75.6° |
| 10.5 | (−0.095, 17.017, 0.058) | (−0.157, 16.975, 0.116) | 7.2° | same | 75.6° |
| 12.0 | (0.282, 16.730, −0.229) | (0.268, 16.638, −0.211) | 11.6° | same | 75.6° |

For comparison, Jesse's head is 11–15° off the OTS axis.
- So the attached sword falls inside the OTS shot, beside Jesse's head. **P** (by computation)
- Our sword sits about 17 m below the hand, out of view. **P**

## 5. What our pipeline does today

| Finding | Tag |
|---|---|
| `mcsm_chore` parses `ChoreAgent::Attachment` (`model.dart` `Attachment`), and nothing reads it. | P [LOCAL: grep] |
| The runtime drives the sword: mover = grip at weight 1, Visible true from t ≈ 0. | P [LOCAL: probe_sword_state.dart] |
| The fscene node is a **root**. `SceneBinding.apply` writes the mover as the node's local transform, so the sword renders at world ≈ (0.026, −0.046, −0.079) in flutter's mirrored frame, about 17 m from Jesse's hand. | P [LOCAL: fscene roots; scene_binding.dart mover block; probe] |
| There is no runtime re-parenting. Only the scene's static LocationInfo is grafted by the converter (`obj_redstonePile` under Olivia's `wrist_R`, which works in frame_10.50). | P [LOCAL: slice_scene.dart step 3] |
| The converter skips every prop clip on skeleton-less agents ("agent obj_swordWooden has no skeleton"). `Clip.load` needs a glb, and `_gather` only samples clips when `stem != null`. So prop-clip movers, Visible, LocationInfo and Render Axis Scale never reach those agents. | P [LOCAL: slice_walk.dart `bind`; clip.dart; engine.dart] |
| **M8 is mis-attributed.** Non-scene chore agents are dropped silently in the `ChoreInst` constructor (0x7de0fe: skip when no agent, no force argument and `!(mFlags & 4)`). So `rt.states` holds only scene agents (28 in D1), and "no node for agent" never fires (0 in all 9 capture logs). | P [LOCAL; exe 0x7de0fe] |

## 6. Missing and unattached agents in the D1 window

D1 is the blocker plus `cs_treeHouse_1`, `_6`, `_5` and `_7`, nested chores included. Source: `d1_agents.py`.

### 6a. Chore agents that are not scene agents

| Agent | Chores | Mechanism in the shipped game | Visible effect if absent | Our state | Tag |
|---|---|---|---|---|---|
| `MinecraftGM` | `_1` (res 50, 51, 99) | The authoring rig's name, reached through the remap. The top-level agent (mFlags 0) is skipped by 0x7de0fe. | none | skipped (correct) | P |
| `obj_swordA_minecraftgm` | `_1` (res 50, 51, 100) | The authoring prop's name. It reaches `obj_swordWooden` through the remap. | none | skipped (correct) | P |
| `obj_swordA` | `_1` (92, 93, 104), `_6` (40, 41), `_7` (92, 93) | The hitArmorStand prop agent. It has no agent in the treehouse scene, so it is skipped. The real sword gets hitArmorStandA through res 94/131 in `_1`. | none | skipped (correct) | P |
| `ui_overlay` | `_1` res 130 | An agent of `ui_overlay.scene` (UI set). Res 130 (`ui_overlay_fadeIn.chore`) is disabled. | none | skipped | P [LOCAL: ui_overlay.scene.json] |
| `obj_lookAtJesse`, `obj_lookAtJesseEyes`, `obj_lookAtOlivia`, `obj_lookAtOliviaEyes`, `obj_lookAtReuben` | blocker, `_1`, `_5`, `_6`, `_7` | **Created at runtime.**<br>1. `character.prop` sets `Eye Look-At Properties` = lookAt.prop. The callback 0x6df620 is registered on that key (0x6dfeeb).<br>2. With `Project Generates Procedural Look At Targets` = true (project_auto_acting.prop), it calls Lua `GenerateLookAtTargets` (ProceduralLookAt.lua).<br>3. That calls `AgentCreate("obj_lookAt"..name, lookAt.prop, pos (0, 1.5, 1.5) from module_walk_animator.prop's Eye Look-At Position)`, then `AgentAttach(target, agent, false)` and `SceneCaptureAgentInfo`.<br>4. Then `obj_lookAt<name>Eyes` (lookAtEyes.prop) is attached to that target.<br>Chore blocking tracks move them parent-locally. | head and eye aim only (no mesh) | skipped, so no look-at | P [exe 0x6df620..0x6df8a7, pref 0xc04dc0, key 0xc046f0; LOCAL Lua bytecode, props]; first-fire time I |

### 6b. Scene agents that are present but unattached, or whose prop clips are dropped

| Agent | Problem | Mechanism needed | Effect | Tag |
|---|---|---|---|---|
| **`obj_swordWooden`** | Never attached; 7 prop clips not converted. | §3 attach, grip from blocking, Visible from the hold, hidden in `_7` at 17.81/17.99. | **the sword is missing in every shot** | P |
| `obj_standArmor` | 3 prop clips not converted: hitArmorStandA/B (wobble about local Z, up to ≈ 10°, at t ≈ 0.57–1.0) and reubenMovesArmorStand. They are non-additive actor-frame movers (t (0, 0, 1.543)). | Targeted blocking (`BlockingValue`), untraced. The 100000 blocking dominates otherwise. | possibly the wobble when hit | P data; I effect |
| `obj_redstonePile` | Attached correctly by the scene. Its `_7` clip (LocationInfo, animated grip, Render Axis Scale 0.5) is not converted. | Skeleton-less clips; the 100000 blocking (`_7` @1.067, @8.902) dominates. | small | P; I |
| `obj_circuitRedstone` | Its `_7` clip (Visible false → true @3.03, mover (0, 0.972, 1.0)) is not converted. | Skeleton-less clips, plus bool mixing against `_7`'s Visible false @9.077 (priority 100000). | to check | P; I |
| pumpkin, trapdoor, chairB, lamp | none: scene attachments are grafted, so movers are parent-local. | — | — | P |

## 7. Changes needed to match the exe

### Converter

1. **Sidecar-only clips for skeleton-less agents.** Use the existing `{source, length, values}` format, written to e.g. `animations/_props/<anm>.json`, keyed by clip rather than skeleton because remaps reuse clips across agents. Keep the empty `_add` clips. D1 needs 12: 7 sword, 3 stand, 1 pile, 1 circuit.
2. **Unresolved reasons in the manifest:**
   - `MinecraftGM` and `obj_swordA*` are authoring names skipped by 0x7de0fe;
   - `obj_lookAt*` are runtime look-at targets;
   - `ui_overlay` is a `ui_overlay.scene` agent.
3. **Look-at inputs:** keep the look-at inputs in the slice, and add `project_auto_acting.prop`'s `Project Generates Procedural Look At Targets` pref.

### Chore engine (`packages/mcsm_chore`)

4. **Apply `ChoreAgent::Attachment` (0x7deb10).**
   - Trigger: on controller activation. For nested instances, that is when the root chore plays.
   - Build a LocationInfo:
     - "nothing" detaches with the transform kept;
     - otherwise `resolveAgent(mAttachTo, recurse: true)`, then a case-insensitive scene lookup. **If it's not found, change nothing**;
     - the transform is (mAttachQuat, mAttachPos), or the world-preserving local when that flag is set.
   - Write it as the agent's `Scene: Location Info` property.
   - On stop, when `!leaveAttached`, detach and keep the world pose.
5. **Sample skeleton-less clips** in `_gather`:
   - kind-5 values (Visible, LocationInfo, Render Axis Scale) become properties;
   - kind-4 `absoluteNode` on attached nested agents becomes a plain non-additive mover (the 0x7e06b8 exemption), not today's "non-additive clip mover" skip.
6. **Resolve agent names in LocationInfo values flagged 0x400000** through `resolveAgent(…, recurse: true)` per key (0x569eec), and step-mix them (I).
7. **M8:** log each skipped top-level agent once, with the 0x7de0fe reason.

### Runtime and player

8. **Re-parent on `Scene: Location Info` changes (0x4ebfa0).**
   - Resolve the target agent's root node, or the bone node named by the 16-hex Symbol (`35f49fbb806ff800`).
   - If the parent changed, `oldParent.remove(node)` then `newParent.add(node)` (flutter_scene 0.24.3 remounts).
   - Set the local transform to the mirrored LocationInfo transform, and reset the mover anchor.
   - Check that the look and shadow caster boxes follow the new world transform.
9. **Look-at targets:** create `obj_lookAt<name>` at local (0, 1.5, 1.5) under the agent, and `obj_lookAt<name>Eyes` at the origin under it, at scene open for agents that have `Eye Look-At Properties`. Register them so `ChoreInst` instances them.
10. **Acceptance:**
    - the sword is within 0.1 m of `wrist_R` from t = 0 through `_7` until hidden;
    - the `_7` MinecraftGM attach is a no-op;
    - capture frames at 9, 10.5 and 12 s show the sword in Jesse's right hand, 7–20° off the OTS axis.

### Docs

Add to `docs/formats/narrative.md`:
- the Attachment runtime semantics and offsets;
- `Scene: Location Info` as the single attach channel;
- 0x400000 name resolution;
- the look-at target generator.

## 8. Open items

- **I: when the attachments fire.** At root play rather than at the block start (ChorePlay→Play not stepped). It doesn't matter for D1.
- **I: the first trigger of 0x6df620** is not known.
- **BlockingValue targeted blocking** (stand wobble) is untraced, and the wobble wasn't checked against footage.
- **Bool mixing** between prop clips and chore Visible tracks (circuit, Petra sheath) needs evaluating once item 5 lands.

## Files

- **Scripts** (`research/2026-10-11/sp3f/`, no game data):
  - `chore_agents.py`;
  - `d1_agents.py`;
  - `anm_values.py`;
  - `probe_sword_state.dart`;
  - `probe_sword_world.dart`.
- **Off-repo exports** (derived from game data), in `/Volumes/external/mcsm-data/research/2026-10-11/sp3f-attachments/json/`:
  - `anm/` (309 `obj_sword*` clips plus the stand, pile and circuit clips);
  - `prop/` (`project*.prop`);
  - `scene/ui_overlay.scene.json`.
- **Footage frames** were extracted to the session scratchpad only.
