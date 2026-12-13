# Chore values

This file covers the kinds of value a chore carries, how each kind is routed to an agent, how keyframed values evaluate, and how transform values move agents through the Mover.
The chore layout is in [chore.md](chore.md); how values of one target mix is in [chore-mixing.md](chore-mixing.md).

## Value kinds [EXE 0x7df970]

The top byte of a value's `mFlags` is its kind, and the kind routes the value to an agent (0x7df970).

| Kind | Value | Effect |
|---|---|---|
| 1 / 2 / 6 | `Time` / `contribution` / `additive` | bind the controller only |
| 4 | blocking `absoluteNode`; clip `absoluteNode`; `pathDistanceNode` (`CompressedPathBlockingValue`, the editor's walk paths on `<agent> path blocking` agent resources, `mFlags` 0x800, and on `_Loco` chore resources) | the agent's mover; a path has its own per-name mixer that meets `absoluteNode`'s in the Mover at the chore's priority (a weighted mean) and faces along the path with a 12.5/s turn lag [EXE 0x84f9b0, 0x7da840] |
| 5 | property | an agent property |
| 7 | `absoluteNode` on Animation/Chore control animations (targeted mover) | never added to agents (0x7dfa8d) |
| 8 | `SkeletonPose` (`SkeletonPoseValue`) on blocking agent resources (`mFlags` 0x10, priority 100000, null handle): hand-authored bone poses (chest lids, levers, pistons, tentacles, neck tweaks) | the agent's skeleton pose mixer (0x690db0), at the resource priority × contribution × bone mask |
| 33–43 | audio parameters on LanguageRes/SoundEventData (`pAN`, `pitch`, `Reverb Wet Level`, `LangRes Volume`…) | stay with the resource |

- Value flag 0x1 means disabled (parked, 0x6b3710). [EXE 0x6b3710]
- Resource or chore-agent `mFlags & 1` drops every kind-4 value, the control animation's included, and every value flagged 0x400000 (the clip `Scene: Location Info` keys). [EXE 0x569bcd, 0x7df9b1]
  The test at 0x569bcd is `flags & 0xff000000 == 0x4000000` or `flags >> 22 & 1`; the same test sits at 0x7df9b1.
  The riders' idle clips in Ep104 adv_biomeMontage key an attach to "skM5_horse"/"Horse" on resources with `mFlags` 1, and in the exe the riders stay on their horses and the Location Info callback 0x4ebfa0 never fires for them. [ORACLE ep104 adv_biomeMontage]
- A control animation's own values (meta-op 3 on the control animation) are routed by value kind like a clip's: kind 4 to the Mover, kind 5 to a property; Time, contribution, additive, the kind-7 targeted `absoluteNode` and audio parameters (33 and up) never reach the agent. [EXE 0x6ed706, 0x7df970]
- A walk path reads the agent its `mAgentName` names in the scene: the chore agent's own name, not the remapped one. [EXE 0x84fa02, 0x498990]
- A path blocking resource (`mFlags` 0x800) evaluates its path at its own controller's time; a path on any other resource (a `_Loco` resource) at its parent controller's, the owning chore's. [EXE 0x7e089b, 0x84edd0]
- A `_Loco` resource's path (`CompressedPathBlockingValue`) is keyed in its chore's time, not the resource's: the value reads its parent controller's time. [EXE 0x84edd0]
- A path's focus agent turns the walker toward it, under the key's damping. [EXE 0x84ee80]
- A path's per-name mixer and `absoluteNode`'s meet in the Mover at the chore's priority as a weighted mean, whatever their resource priorities. [EXE 0x7da8a6]

## Property values [EXE 0x95ed30, 0x96026a]

- Kind-5 values are written into the agent's properties as described in [properties](engine-api/properties.md) "Chore-written values": transient values (flag 0x100000) into the transient set E, the others into R.
- Persistent chore values compare against the destination set. [EXE 0x95ed30]
- `0x96026a` is the point in AddAnimation where the Location Info capture into R is written. [EXE 0x96026a]

## Keyframed values
- A `KeyframedValue<T>` curve is evaluated by 0x5bd1c0 and 0x5bd090; an empty float curve evaluates to 0 (0x5bd1d0). [EXE 0x5bd1c0, 0x5bd090, 0x5bd1d0]
- `Quaternion::Slerp` (0x675b10) takes the shortest arc, falls back to lerp when near-parallel, does not renormalise, and extrapolates for t outside [0, 1]. [EXE 0x675b10]

### Key gaps of at most 1e-4 s hold [EXE 0x5bce40, 0x7d4ba8]

- At load every keyed value stores each key's 1/(next.time − time), and stores 0 when the gap is ≤ 1e-4 s (`[0xc4064c]`; 0x5bce40 and its copies for the other value types, e.g. 0x7d4ba8). [EXE 0x5bce40, 0x7d4ba8]
  So a segment that short evaluates its earlier key until the next one starts.
- In Ep104 SorenValley104 `getOnHorse_20`, Petra's turnL45 resource fades 1 → 0 over keys 0.0999 ms apart (2.2708066, 2.2709064), right where her blocking steps on, and frames landing at 2.27081–2.27092 leave her exactly in place. [ORACLE ep104 getOnHorse_20]
  Interpolating that gap instead (0.996) would let her body idle's origin `absoluteNode` pull her 0.43 m for one frame. [LOCAL]

### `KeyframedValue<Transform>` [EXE 0x5bdde0, 0x677420]

- A linear segment (lo linear, hi stepped or linear) lerps translation and slerps rotation (shortest arc, not renormalised). [EXE 0x5bdde0]
- A stepped lo holds.
- Anything else is uniform Catmull-Rom: translation per component by the float rules, rotation by a pyramid of nlerps (0x677420) then renormalised.
- Reflected control points are 2a − b for translation and slerp(b, a, 2) for rotation.

### `KeyframedValue<bool>` [EXE 0x7d5091, 0x7d5013–0x7d502f]

- Before the first key it holds the first key's value (0x7d5091). [EXE 0x7d5091]
- A linear segment (lo mode 2, hi mode 1 or 2) switches at u ≥ 0.5 (0x7d5013..0x7d502f, the constant 0.5f at 0xc2c67c). [EXE 0x7d5013, 0x7d502f, 0xc2c67c]
- S1's treehouse bool segments are all stepped (mode 1). [LOCAL]

### `KeyframedValue<Vector3>`

- A Vector3 interpolates like a float, per component, and mixes like a Color. [EXE]
- Ep106 `obj_paintingRabbit`'s `Render Axis Scale` (env_creepyMansionInterior_branches_working_cs_Enter_10, nested in `use_peephole_8`: stepped to 2 at 1.811, then a knot pair 2 → 1 over 2.679–5.672 s) eases from 1.99 to 1.02 over peephole_8 times 2.75–5.70. [ORACLE ep106 use_peephole_8]
  Each value is the same fraction of the way as the painting's own `absoluteNode` translation, a linear segment at the nested chore's time. [ORACLE ep106 use_peephole_8 painting]
- S1 keys interpolating Vector3s on `Render Axis Scale` (9 Ep106 chores, e.g. Basement `cs_jumpScare_3`, `ui_craftingHighlight_idle`), the UI aspect-ratio `Extents Min`/`Max` and the dialog box buttons' select/deselect value. [LOCAL]

### `KeyframedValue<Handle<PropertySet>>` [EXE 0x8ad840, 0x8ad872]

- It holds its first key before it, at full contribution (0x8ad840). [EXE 0x8ad840]
- An empty track outputs weight 0 (0x8ad872). [EXE 0x8ad872]

### Chore `SkeletonPoseValue` [EXE 0x83c6a0, 0x83c310, 0x7dfffb]

- S1 has 209 of them in 151 chores, none in the treehouse. [LOCAL]
- It is the `.anm` pose class (`ComputeValue` 0x83c6a0). [EXE 0x83c6a0]
- Each listed bone gets an absolute local pose: `localQ = Qs`, `localT = R·(S·Ts)`. [EXE]
  All 337 S1 entries have flag 0x200 (homogeneous). [LOCAL]
- Bones it doesn't list are untouched, and a bone it stops driving holds its last value.
- It is evaluated at the owning chore's time (no `Time` curve). [EXE 0x7dfffb]
- Interpolation is linear (slerp/lerp) only when both samples' tangents are 2; a stepped (1) lo sample holds. [EXE 0x83c310]
  Every other pair is uniform Catmull-Rom with `KeyframedValue<Transform>`'s control points: mode 4 reflects to the other end, mode 3 uses the neighbour, else reflected.
  So a lo-2/hi-1 pair is a spline here, not a slerp.
- The output Q is normalised (identity when |q|² < 1e-20).
- Example: Axel's map-room idle (`adv_templeHubInterior_axelMapRoom.chore`, his `Walk Animation - Idle` from `cs_mapRoom_1` at 41.84 s) has one on its blocking resource (contribution 1 from −1 s). [LOCAL Ep101 slice]
  It bends spine1–4 by −5.7°, −12.8°, −6.7°, −10.9° and the neck by −30° about x (the neck also turns ±20° over the 11 s loop), plus both upper arms, over `skM1_idle_axelHandsOnHips`.
  Axel faces the wall map, so he stands hands on hips leaning back to look up at it and scan it (chest ≈ 45°, head ≈ 67° from vertical).
  It plays whenever that idle shows: before and after `use_axel_1`, whose own 9900 pose covers it meanwhile.
  No other map-room idle has a body pose.
- A bone entry whose bone the skeleton lacks (index −1) is skipped. [EXE 0x83c37c]
- Its vtable is 0xc43e5c. [EXE 0xc43e5c]
- Before the first sample, or with one sample, it is the first; at or after the last, the last (0x83c703–0x83c734); else bisection finds lo (the last sample with time ≤ t) and u = (t − lo.time) · lo.`mRecipTimeToNextSample` (0x83c739–0x83c7b7). [EXE 0x83c703–0x83c734, 0x83c739–0x83c7b7]
- Per bone, by lo's and hi's tangents for that bone: both 2 lerp T and slerp Q (0x675b10); else a lo 1 holds lo; else uniform Catmull-Rom (0x56b470, 0x56b500: T by the cubic 0x56ad80 with u clamped to [0, 1], Q by the 0x677420 nlerp pyramid) with p0 = hi (lo mode 4), sample lo−1 (lo mode 3; lo at the start) or reflect(lo about hi), and p3 = lo (hi mode 4), sample hi+1 (hi mode 3; hi at the end) or reflect(hi about lo), where reflect(a about b) = (slerp(b.q, a.q, 2), b.t + 2(a.t − b.t)) (0x83c931–0x83cbbd). [EXE 0x675b10, 0x56b470, 0x56b500, 0x56ad80, 0x677420, 0x83c931–0x83cbbd]
- A `BoneEntry` whose flags lack 0x200 uses the per-axis `mAnimTranslationScale` instead of the bone-length S and rotation adjust R (0x83cea0 → 0x68c790). [EXE 0x83cea0, 0x68c790]
- A sample is 40 bytes in memory (time +0, recip +4, `DCArray<Transform>` +8, `DCArray<int>` tangents +0x18); `mRecipTimeToNextSample` is 1/(next.time − time) when that is > 1e-4, 0 otherwise, and 1 on the last sample (0x83c280). [EXE 0x83c280] [LOCAL every S1 chore SkeletonPoseValue agrees]
- Bones the agent's skeleton lacks are skipped. [EXE 0x83c37c]

### Additive weights [EXE 0x675830, 0x843050, 0x83c310, 0x9245ca]

- An additive rotation q at weight w becomes slerp(identity, q, w) by the slerp's own formula, as in Minecraft2.exe ([s2/chores](../s2/chores.md) "Additive weights"): 0x675830(out, a, b, t) is `Quaternion::Slerp` 0x675b10's body as a static function, called with a = the identity (0, 0, 0, 1) at 0xd894c4. [EXE 0x675830, 0x675b10, 0xd894c4]
  - dot = a·b; when dot < 0 it negates b and dot.
  - When 1 − dot > 1e-6 (float): θ = acosf(dot), and the shares are sinf((1 − t)θ)/sinf θ and sinf(tθ)/sinf θ.
  - Otherwise the shares are 1 − t and t (a lerp).
  - The result is a·share₀ + b·share₁, not renormalised.
- So a rotation whose float w is exactly 1 keeps its size at weight 1 and goes at weight 0. Axis and angle (acos of w) turn it into the identity at every weight. [EXE 0x675830]
- Callers:
  - the compressed skeleton keys' additive apply (0x843050, from 0x843910 by way of 0x84467d) scales each bone's T by its weight and its rotation by 0x675830 at 0x84315b, with no normalisation first; [EXE 0x843050, 0x84315b, 0x84467d]
  - the keyed values' per-bone apply (0x83c310) normalises q first (below) and calls it at 0x83c46a; [EXE 0x83c310, 0x83c46a]
  - the Transform mixer calls it at 0x9245ca for an additive entry under weight 0.99999. [EXE 0x9245ca]
- At run time it is that formula: of 2,000 calls from the identity stepped at 1/30 s in the treehouse (1,937 from the skeleton keys' apply, 63 from 0x5be1b0), the slerp formula with the lerp gives the exe's result within 4 float ulps every time (1,721 exactly), where axis and angle is off by more than 4 ulps on 1,323, by up to 5.2e-4 rad, all 715 rotations whose float w is 1 among them. [ORACLE ep101 Forest Treehouse, treeHouse_blocker 4–8 s, gdb at 0x675830: `data/evidence/ownerdec/s1slerp`, `research/2026-11-23/s1slerp`]
- In D1's 40 s the two forms differ by more than 1e-6 rad on 1.15M of the port's 2.34M skeleton additive rotations at weight 1 (by up to 0.0012 rad) and on 216k of 404k at other weights; in the frames that moves edges by up to a pixel in close-ups. [LOCAL D1, `data/evidence/ownerdec/sbs`]

### Zero rotations in additive clips [EXE 0x83c310, 0x675830]

- Before its slerp from the identity (0x675830), 0x83c310 makes a rotation with |q|² − 1e-20 < 0 into (0, 0, 0, 1). [EXE 0x83c310, 0x675830]
- `cam_camCutscene_driveSlow_add.anm` (in the Ep101, Ep106 and Ep108 slices; the only S1 prop clip with them) keys `absoluteNode` rotations (0, 0, 0, 0) everywhere but 0, 1.5, 1.533 and 2.4 s. [LOCAL]
- In Ep106 Basement `cs_outroBasement_2` (driveSlow played from 6.385 s, contribution up to 0.6) the exe's cam_cutsceneChore reads (−0.0154, 0.2346, 0.0041, 0.9720) at 7.897 s, a steady shot. [ORACLE ep106 cs_outroBasement_2]
  At 8.013 s it reads (−0.0167, 0.2345, 0.0041, 0.9720), so the zero keys leave the camera's rotation valid. [ORACLE ep106 cs_outroBasement_2 8.013 s]
- A rotation with no vector part scales as the identity too: between a zero key and an identity key the clip's linear slerp (not renormalised) gives (0, 0, 0, w) with 0 < w < 1, which passes the |q|² test, and the exe turns the camera smoothly through those windows (driveSlow's 1.4667–1.5667 s). [ORACLE ep108 cs_collateralPrisoners_7]
  In Ep108 palace `cs_collateralPrisoners_7` driveSlow plays at contribution 1 from 18.71 s, and the windows fall at 20.18–20.21 and 20.25–20.28 s. [LOCAL]

## Movers

### The Mover [EXE 0x7daf10]

- The mixed kind-4 Transform is the agent node's local transform, absolute in its parent's space. [EXE 0x7daf10]
- At weight < 1, a persistent anchor (last frame's result) moves that far toward it each frame.
- The additive part of the mix is then composed onto the anchor and kept there: `anchor ∘ additive`.
- When every weight is 0 the Mover keeps its anchor.
- An additive entry alone still pulls the anchor to the identity: with only the scene's camera idle (`adv_everywhere_camDriftMoCap`, `cam_cutscene_driftMocap_add.anm`, contribution 0.23) left on `cam_cutsceneChore` after `cs_getSword_9` ends, the camera goes from (13.82, 4.70, −76.32) to within 0.1 m of the origin in 27 frames, keeping 0.77 of its distance each frame (10.6416, 3.6164, −58.7689 the first). [ORACLE2 ep201 Rival Town Treasure Room - Sneak, `data/evidence/camidle/exe_tr2`]
  The port does the same to 0.2 m (10.658, 3.623, −58.880 the first), behind the fade's black. [LOCAL ep201 tr2, tr3]
- The Mover blends its anchor toward the absolute mix by its weight with a translation lerp and a shortest-arc rotation slerp, `Quaternion::Slerp` (0x675b10). [EXE 0x675b10]
- Each chore's mover mix enters the +0x70 mixer at that chore's output weight, the largest of its priority groups' weights (0x9ed610), and the groups combine bottom-up by their weight over it (0x9ed2d0). [EXE 0x9ed610, 0x9ed2d0]
  So while two clips of one chore cross-fade at different priorities with neither at weight 1, the rest of the weight goes to the chores below, a WalkAnimator idle's blocking `absoluteNode` among them: Reuben in Ep102's Witherstorm `cs_Enter_1` ([Q-ep102-reuben-idle-mover-pull](../../quirks/Q-ep102-reuben-idle-mover-pull.md)). [ORACLE ep102 Ellie Witherstorm cs_Enter_1]

### Transient movers [EXE 0x7da840, 0x7da99a–0x7da9b4, 0x7daf10, 0x7daad0]

- An `absoluteNode` or `pathDistanceNode` value whose flags have bit 0x100000 (transient, e.g. flags 0x4100100) is routed to the Mover's mixer +0x74, the others to +0x70 (the anchor). [EXE 0x7da840, 0x7da99a–0x7da9b4]
- Each frame the Mover runs these steps (0x7daf10 steps 2–5): [EXE 0x7daf10]
  - step 2 re-bases its anchor on the node when something else moved the node since the Mover last wrote it (a Location Info attach, Lua, a keep-world re-parent);
  - step 3 lerps the +0x70 mix into the anchor and composes its additive part, persisted;
  - step 4 mixes +0x74 on top of the anchor for that frame only (`lerp/slerp(anchor, v, w) ∘ v.additive`);
  - the result is written as the node's local.
- When the chore ends its +0x74 values go (0x7daad0) and the node returns to the anchor. [EXE 0x7daad0]
- Ep101 has 988 transient `absoluteNode` values in 273 chores (netherTrain tile movers, wildernessTile `group_scrollingTiles`, `obj_lookAt*`, Jesse in `use_*` chores, `obj_chairTreehouseB` in `cs_treeHouse_1`). [LOCAL]
  Wilderness `cs_zombieDeathBlow2(_1)` keys `adv_wilderness_meshesF` to y −5 (scene −4) and the foliage to y −1 for its shot only.
- **The transient mix lies over the anchor whatever the priorities** in GameApp.exe; Minecraft2.exe masks it by the persistent entries above it ([s2/chores](../s2/chores.md) "Blocking masks transient movers"). [ORACLE ep106 cs_whitePumpkinRevealed_1]
  A lower-priority transient clip hides a higher-priority persistent one: in `cs_whitePumpkinRevealed_1` the peephole clip at 35 lies over the `turnL180` turn at 45, and Jesse turns 153° in one frame at 6.9079 when the peephole block ends ([Q-ep106-white-pumpkin-turn-snap](../../quirks/Q-ep106-white-pumpkin-turn-snap.md)).
  A walk clip's transient T∘clip hides blocking that comes back before it ends (graveyard `cs_Enter_19`, 4.8587 → 5.21 s; [Q-ep106-graveyard-walk-clip-overlap](../../quirks/Q-ep106-graveyard-walk-clip-overlap.md)).
  When it ends the agent returns to the anchor: clues `use_portrait_1` at 1.655 s ([Q-ep106-portrait1-anchor-jump](../../quirks/Q-ep106-portrait1-anchor-jump.md)), `use_portrait_8` at its end ([Q-ep106-portrait8-anchor-return](../../quirks/Q-ep106-portrait8-anchor-return.md)), branches `cs_branchCDan_1` 18.784–18.982 s.

### A killed chore leaves its non-transient movers where they were

- A killed chore's persistent movers keep the agent at the last mixed placement, and its later keys never apply. [ORACLE ep103 amb_gangSwimsToTrapdoor]
  `env_theEndMansion_escape_amb_theGangSwimsToTheTrapdoor` (ambient dialog `amb_gangSwimsToTrapdoor`) swims Soren to the trapdoor and hides him at 13.38 s.
  The `amb_saveGabetra` outcome chain's `Dialog_StopBackground()` stops that dialog at 10.3 s, which retires its Exchange with Stop + Kill (see [dialog-runtime](dialog-runtime.md)).
  The exe then holds Soren visible at the swim's last point, on his `skM1_idle_soren` standing idle only, standing in mid-water.

### A gap between a blocking resource and a clip shows the chore under it

- When a blocking contribution and a clip leave a gap, nothing of that chore drives the Mover in the gap, and a lower-priority chore's key places the agent. [ORACLE ep105 cs_skyCity_13]
  In Ep105 Skyland Town `cs_skyCity_13`, Lukas's blocking contribution steps to 0 at 5.43733 and back to 1 at 6.44136, and his `skM1_minecraftGM_turnR45` clip contributes over 5.43723–6.43723.
  For 4.1 ms (6.43723–6.44136) the dialog blocker (`bg_skylandTown_skyCity_blocker`, priority −500) puts him at its own key, 56 m away (11.242, 166.721, 206.836).
  A frame drawn at 6.439 shows him there, out of the shot.
- So a frame that lands in such a gap pops the agent in the shipped game too; see [Q-anim-blocking-gap-pops](../../quirks/Q-anim-blocking-gap-pops.md).
- The same data shape is in Skyland Throne Room Night `use_tree_1`: Milo's blocking is off at 17.73769 and his turn clip starts at 17.74371, 6 ms on `adv_skylandThroneRoomNight_miloLingering`. [LOCAL]

### Clip movers and targeted blocking [EXE 0x569bc7–0x569bef, 0x7e07ec, 0x9e5110, 0x9e4e90]

- An animation clip's kind-4 values (`absoluteNode`, e.g. in `*_add.anm`) reach the Mover too, unless the playing resource has `mFlags & 1` (0x569bc7..0x569bef). [EXE 0x569bc7, 0x569bef]
  In S1, 35 mover-clip resources set that bit and about 290 don't. [LOCAL]
- Additive clip movers (value flag 0x10000) compose as above; `skM1_mineCraftGMHoldSwordOpen_swingSwordBig_add` moves Jesse +1.068 along his local Z. [LOCAL]
- Non-additive clip `absoluteNode` values are absolute in the agent's parent space. [EXE]
- **Targeted blocking:** when the playing resource's control animation carries a kind-7 `absoluteNode` T, the clip value is wrapped in a `BlockingValue` (0x7e07ec) and the Mover receives T ∘ clip(t) (0x9e5110). [EXE 0x7e07ec, 0x9e5110]
  Every S1 T is additive-flagged. [LOCAL]
  T is evaluated live at the owning chore's time with weight 1 (no anchor at the block start).
  A nested chore resource's T is composed onto the nested mover mix.
  The editor bakes T from the blocking keys: T ∘ clip(0) equals the blocking key to 0.03 mm. [LOCAL] [FOOTAGE D1]
- **The targeted-blocking gate** [EXE 0x9e4e90]: T applies only if it has keys, isn't disabled (flag 1), and the resource's `Chore Resource- Targeted Blocking Agent Names` track (u64, stepped) is absent or equals the agent's parent symbol.
  The parent symbol is 0 for unparented or identity-ancestor agents (0x9e4e90).
  The identity test reads each ancestor node's live local transform (q exactly (0,0,0,1), |t|² < 1e-8; node+0x1c/+0x2c), not the scene file's.
  Example: templeHubNight's `dummy_shelterAttachments` is at the identity in the scene, its idle chore moves it to (-6, 29, -5), and the cookie and fight chores' names track holds crc64("dummy_shelterAttachments" + "dummy_shelterAttachments") (`cac0c94311fbdbc9`), which only the live test matches. [EXE] [LOCAL]
  For a parent bone the symbol is crc64(bone name + parent agent): Ep102 `env_magnusVillage_cs_netherAxel_1` names `3cd30d731db4d3ed` = crc64("root" + "obj_mineCart") for Axel in his cart, and the bow chores crc64(hand bone + "Jesse"). [LOCAL]
  The CRC has init 0 and no final xor, so it continues from the bone's Symbol when only the Symbol of the bone is known. [LOCAL]
  Ep101 has 7 such keys and Ep102 17. [LOCAL]
- The gate runs when the Mover pulls the BlockingValue, after the frame's property flush has re-parented the node. [INF]
  So a chore that changes the agent's `Scene: Location Info` in the frame a gated clip starts is gated against the new attachment: in netherAxel_1 at 8.479 s the riders leave the carts as their walk clips, gated to no parent, start. [INF]
- A walk path's per-name mixer meets the `absoluteNode` mixer in the Mover at the chore's priority. [EXE 0x7da8a6]
- Targeted blocking wraps `absoluteNode` only, never a `pathDistanceNode` value. [EXE 0x7e07b2]
- The gate agent is FindAgent of the receiving chore agent's own name, not the remapped scene agent; when no agent has that name (e.g. `default`), there is no gate and T applies. [EXE 0x9e4e90]

### T touches only the absolute slot [EXE 0x9e5110, 0x9ed610, 0x9ed86d, 0x9ed8f0, 0x9ed957]

- The mixer entry the BlockingValue fills is 0x4c bytes: absolute q at +0x00, t at +0x10; additive q at +0x20, t at +0x30; absolute weight +0x40, additive weight +0x44, +0x48 = 1. [EXE 0x9e5110]
- The mixer (0x9ed610) zeroes the absolute q/t before the value runs (0x9ed86d), so an entry the clip doesn't fill absolutely is all zeros. [EXE 0x9ed610, 0x9ed86d]
- 0x9e5110 composes T onto the absolute slot only, by the plain Hamilton product, with no normalisation; the additive slot passes through. [EXE 0x9e5110]
- The entry joins the absolute blend only when +0x40 or +0x44 exceeds the epsilon (0x9ed8f0); the additive slot is blended with the resource weight (0x9ed957) either way. [EXE 0x9ed8f0, 0x9ed957]
- So a zero-rotation T is inert on an additive mover: `skM1_mineCraftGMHoldSwordOpen_swingSwordBig_add.chore`'s T (one key, q (0, 0, 0, 0), t (0.7547, 15.9958, 0.1235)) gives the absolute slot q (0, 0, 0, 0), t = T.t on every frame of its 1.77 s, with both weights 0. [ORACLE ep101 cs_treeHouse_1]
  Meanwhile the additive t ramps 0 → 1.067898 along local Z (Jesse's step) and the additive q stays (0, 0, 0, 1), so the zero rotation never reaches the node.
- **The mixer normalises the absolute rotation, and (0, 0, 0, 0) becomes identity.** [ORACLE ep101 cs_treeHouse_1 injected]
  With the composed absolute value of one BlockingValue (weight 1, the only absolute entry of its mixer) overwritten at 0x9e5426, q = (0, 0, 0, 0) gives a mixer output of q = (0, 0, 0, 1) every frame, translation unchanged. [EXE 0x9e5426]
  With q halved to (0, 0.2063, 0, −0.4555) the output is (0, 0.4125, 0, −0.9109), so normalised.
  So a zero rotation that does reach the absolute blend (a zero T over an absolute clip mover with weight > 0) gives the parent's orientation, not a degenerate matrix.
  A T that interpolates from a zero key gives the other key's rotation once normalised.
- **Where zero-rotation T keys sit in the data** [LOCAL Ep101 + Ep102, every zero-rotation T over a non-additive clip]:
  - the last key at the instant the contribution track ends, so the mixer never evaluates them (e.g. `env_forestTile_cs_Enter_1`'s `skM5_reuben_run`, the three `turn90RToRun` T's in Nether Transition);
  - the first key with the next key at the same time (`walkBackwards`, `nohrAxel_1`);
  - the first key 0.29 s before the next (`cs_enterIvor_1/3`, `walk.anm`; the only real interpolation-from-zero spans).
  The additive and nested-chore cases seen (treehouse `swingSwordBig_add`, Town Fair Destroyed `cs_witherSucks_7`'s `skM1_minecraftGM_run_add`) are inert as above.

### Measured mover handovers

- In the exe, mover handovers happen at the chore times the data gives. [ORACLE ep102 cs_getinCart_12]
- Two things make wall time differ from chore time: a `Scene: Location Info` key holds its first value before it, so an attach keyed at 1.303 s (`obj_scaleWitherStorm` onto WitherstormStageA in `cs_saveGabriel_1`) fires when the chore starts; and QuickTimeEvent.lua's `PlayerSucks` (`GetFrameTime() > 0.034`) eases the scene's time scale toward 0.9 on slow frames (see [scenes](engine-api/scenes.md) "Scene time scale"). [LOCAL QuickTimeEvent.lua]
- **Ep102 `env_theNetherTransition_cs_getinCart_12`, `obj_mineCart`:** the turn (resource 43, `obj_mineCart_skM1_jesseSittingInCart_turnCartLeft.anm` under its one-key T) enters at the blocking's contribution step at 5.6122 s, where the node jumps from z −0.66 to 1.504 and the blocking's eased approach is cut off. [ORACLE ep102 cs_getinCart_12]
  Every frame to the handover lies on the T ∘ clip path within 1 cm and 1°, the 9° roll mid-turn included.
  At the blocking's return at 7.3121 s the cart jumps 2.62 m back from T ∘ clip to the blocking key, and the creep and the fast run after 8.1113 s follow the blocking keys.
  Reached by winning the ghast fight: "Ghast Fight w/Axel", right click once (sword), then click every 0.45 s.
- **`obj_mineCart2`** in `getinCart_12` follows its own T ∘ clip turn the same way (a roll and a 0.18 m dip) and jumps back 3.36 m to its blocking key. [ORACLE ep102 cs_getinCart_12 obj_mineCart2]
  In `cs_ghastEscape_Walk` all three carts jump 0.75 m at the chore's start (behind the held cut) and then move along their blockings at 0.426 m/s to the walk's end.
- **Ep101 `env_townFairHall_cs_saveGabriel_1`, WitherstormStageA** (agent node, root-parented), with chore time 0 at the `obj_scaleWitherStorm` attach: it holds t (−0.374, 3.177, −5.042), q (0, 0.0183, 0, 0.9998) until about 2.18 s, moves to (5.581, 3.177, −5.260), and snaps back to (1.604, 3.177, −5.114) about 5.02 s in. [ORACLE ep101 cs_saveGabriel_1]
  This is the data: `skM0_witherstormStageA_moveLeft.anm` (resource 44, priority 2) moves its mover 6 m along +x over 1.9667 s, played over 2.1256–4.8968 s under T = the start pose. [LOCAL]
  The blocking (resource 17, priority 100000) is stepped: contribution 1 until 3.0397 s, 0 until 4.8933 s, then 1 again at its held key (1.604, −5.114).
  From 2.1256 to 3.0397 s the blocking's own linear segment lies on the same line as T ∘ clip (the editor's bake), so the motion shows no seam at 3.04 s; the snap is the blocking's return at 4.8933 s.
  `cam_cutsceneChore` is driven by the chore's own blocking from 0 s (contribution 1, held before its first key), and the chore's "Active Camera" key at 3.1068 s (a String value) holds before it as bool and handle values do. [INF]

### Unwrapped clip movers stay absolute [EXE 0x7e07dc, 0x7e088b, 0x6ed366, 0x569ab0, 0x7e04f6]

- With no T on the resource, the clip's non-additive `absoluteNode` enters the mixer raw (0x7e07dc → 0x7e088b). [EXE 0x7e07dc, 0x7e088b]
- Nothing in the clip makes it relative: the controller's relative bit 0x10000000 comes only from resource `mFlags & 0x20000` (0x6ed366), and meta-op 3 (0x569ab0) forwards kind 4 unchanged. [EXE 0x6ed366, 0x569ab0]
- Under a non-empty group include the value is kept, unmasked (0x7e04f6, pref 0xdd13f8 on). [EXE 0x7e04f6, 0xdd13f8]
- An in-place walk or run cycle (`skM1_minecraftGM_walk.anm`, 0 → (0, 0, 1.31) per 0.8 s) therefore puts the agent at its parent's origin whenever it decides the Mover. [LOCAL]
- Authors key the blocking off only behind a camera cut: in ForestStage `cs_competition_21`, Petra stands at the origin from cut 6.3829 to cut 8.9923, behind that shot's camera. [LOCAL]
- A clip mover gets no BlockingValue unless the resource's info holds a T (+0x14). [EXE 0x7e07d5–0x7e07e6]

## Ep102 Axel-branch cases [LOCAL]

- MagnusCourtyard.lua pauses `env_magnusCourtyard_locateAmulet_1.chore` and sets its time to `1 − |yaw|/180` of its length each frame (yaw from the search camera to Magnus).
- That chore's transient `obj_medallionOrderGlowGreen - Light Intensity` (flags 0x5100000) is 0 up to 1.172 s, 3 at 1.552 s and 5 at 1.639 s (linear), and it overrides the persistent value (about 2.1–2.4 from the earlier glow chores) while the chore lives.
  So aimed more than about 51° away, the gem's diffuse constant is × 0 and it draws black inside the green particle glow.
- Jesse's idle on `cam_amulet`, `adv_magnusCourtyard_locateMagnusWithAmulet.chore` (Walk Animation - Idle), keys 20 transient (flags 0x5100000) `Mesh skM1_jesse_<x> - Visible` false from 1.03 s: head, hair, brows, eyes, eyelids and all 15 mouths (the keys carry only their hashes).
- Mouth.lua turns the speaker's mouth shape into persistent mesh keys, so a chore's transient mesh keys win over the mouth shape while the chore plays.
- `fx_fireBlockFlames25` stands at (−57.5, 17.4, 1.5) on `obj_buildingTopFloatingMagnusCourtyard`; `env_magnusCourtyard_cs_nohrAxel_7` hides the building (transient Runtime: Visible false, 7.317–9.37 s, the high-angle shot between two RenderDelay cuts) but nothing hides the fire, so it floats for that shot.
- `obj_switchRedstoneCannonMagnus_world` is made visible persistently (flags 0x5080000) by `cs_theBattleBegins_1` and `timer_dodgeMagnusFirstAttack_1` at (−36.34, 20, −86.40), the top of Magnus's tower; only `fail_launchTNTAtMagnus_1` hides it, so after `cs_magnusDefeated_1` hides the tower's own lever it stays in the air.
- `env_magnusInterior_cs_magnusDefeated_38` keys Magnus's Game Selectable false at 0.522 s and true at 6.05 s (transient); ReticleSelection.lua only validates a selectable candidate, so a reticle already on Magnus registers at 6.05 s.

## Adding samples

- `KeyframedValue<T>::AddSample` (0x769fb0) inserts the key in time order; tangent 0 becomes 2; equal times keep insertion order (an insertion sort below 33 samples, `std::sort` above). [EXE 0x769fb0]
- `ChoreAddAttachmentKey` finds the control value by name Symbol, of any type (0x568c80), and creates it when missing. [EXE 0x568c80]

## `CompressedPathBlockingValue`

- The chore editor's walk paths are `CompressedPathBlockingValue`s (`pathDistanceNode`, kind 4, flags 0x4080100): a `KeyframedValue<Transform>` path baked at 30 fps that faces the agent along the path, or toward a focus agent, with a damped turn; `ComputeValue` is 0x84f9b0 (vtable 0xc43cbc slot 8). [EXE 0x84f9b0, 0xc43cbc]
- Each `CompressedPathInfoKey` holds a focus agent and bone name, a focus offset in the focus node's frame (0x84f0fd), a tangent mode (0 taken as 2 when the two-key interpolator is built, 0x850258) and `mfDampingFactor` (per second; 12.5 on every S1 key and the default without keys, 0xc42ee4). [EXE 0x84f0fd, 0x850258, 0xc42ee4] [LOCAL 168/168 S1 keys have no focus]
- No path samples: the value writes nothing (0x84f9df); nor does it when the agent has no node (0x84fa0f). [EXE 0x84f9df, 0x84fa0f]
- The value: (Q, T) is the path at t (0x5bdde0); Q' the facing at t from Q's forward (+Z) and the info keys, with their damping D; T += Q'·(conj(Qw)·(Tl − Tw)) for the agent node's local and world transforms (the parent correction 0x84fd77–0x84ff5f keeps only its translation); Q = normalise(slerp(previous, Q', f)) with f = dt·D, clamped to 1 (0x8500eb–0x8501c9), where previous is the Mover's rotation after its last absolute mix (Mover+0x30, 0x8500af) and dt the frame's [0xdd3cec]. [EXE 0x84fd77–0x84ff5f, 0x8500eb–0x8501c9, 0x8500af]
- The facing (0x84f6b0): with no info keys, lookRotation(forward) (not normalised first) at damping 12.5; otherwise the key at or before t (the first before them all, 0x84af80) gives the damping, and the facing is that key's alone before the first key, at or after the last, or when the next key is within 1e-6 s or within 0.001 per component; else the two keys' facings interpolate as a fresh two-sample `KeyframedValue<Quaternion>` (0x84c0d0, samples by 0x850240, evaluated at weight 1 by 0x84b750; never reached by S1 data). [EXE 0x84f6b0, 0x84af80, 0x84c0d0, 0x850240, 0x84b750]
- 0x84b750 has the structure of the `KeyframedValue<Transform>` rotation rules (0x675b10 for linear, 0x677420 with reflected or mode-4/3 ends). [EXE 0x84b750, 0x675b10, 0x677420] [INF the same rules]
- One key's facing (0x84ee80) is toward the focus agent's node, or its bone (0x84ef57, 0x84f1aa), composed with the offset, when it resolves; else along the forward direction, normalised. [EXE 0x84ee80, 0x84ef57, 0x84f1aa]
- lookRotation (0x677d10) faces +Z along a direction: yaw = atan2(x, z), pitch = −asin(y), no roll, as qY(yaw)·qX(pitch) normalised (0x675c90); a direction with |d| outside [0.999999, 1.00000095] leaves the output unwritten. [EXE 0x677d10, 0x675c90]
