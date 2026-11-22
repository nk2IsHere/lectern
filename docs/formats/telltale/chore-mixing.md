# Chore mixing

This file covers how the exe mixes the values of several chores on one target: priorities, bone groups, additive masks, list order, the per-type mixers, the first pose, the end of a chore and procedural look-ats.
The chore layout is in [chore.md](chore.md); value kinds, keyframed evaluation and the Mover are in [chore-values.md](chore-values.md).

## Priority mixers and bone groups [EXE]

- Contribution and additive curves feed per-agent, per-value priority mixers. [EXE]
- Bone-group masks come from the skeleton's `mResourceGroupMembership`, applied at each nesting level. [EXE]
- Under a non-empty include, non-skeletal values (properties) are dropped unless the pref "Chore Agent Group Filter Includes Nonskeleton" is on or the receiving chore agent has `mFlags & 2`. [EXE]
  S1's `project_general.prop` turns the pref on, so they are kept. [LOCAL project_general.prop]
- A value's mixer (traced for floats at 0x926aa0, inferred for other types): entries under 1e-5 weight are dropped; the rest group by priority, highest first, ties in insertion order (0x6b3680). [EXE 0x926aa0, 0x6b3680] [INF other value types]
- A group is Σ(wᵢ/Σw)·vᵢ at weight W = min(1, max wᵢ) (blendGroup 0x9ecb30); groups are taken highest first until the running maximum weight exceeds 0.99999 (the stop test of 0x9ed610). [EXE 0x9ecb30, 0x9ed610]
- The groups then combine bottom-up (0x9ed2d0): the lowest group is the base and each higher group lerps in by W / maxW; the output weight (coverage) is maxW, so a chore faded to w scales its output, not its groups' relative weights. [EXE 0x9ed2d0]
- Additive entries add aᵢ·wᵢ·remA, where each group scales remA for the groups below it by min(1 − (1 − additiveMixᵢ)·wᵢ); a mixer's out.additiveMix is the product of its groups' masks. [EXE 0x9ed610]
- Groups combine bottom-up: the lowest group is the base, each higher group lerps in by its weight over the largest group weight, and the output weight is that largest weight; the float mixer combines the same way. [EXE 0x9ed2d0, 0x926aa0]

## Several controllers on one property at one priority average

- The value of a property driven by several controllers at one priority is the plain mean of the playing controllers' keys; a stopped controller (`ControllerIsPlaying` false) is left out. [ORACLE ep105 adv_skylandTownDestroyed]
  The scene's lightning idle `fx_lightningStrikeSkylandTownDestroyed_idle` plays four times (WalkAnimator idles, priority 100000 values on the light agents' `Light Intensity`).
- For example `light_lightningAll` reads 1.617 = (2.776 + 2.072 + 0)/3 with three controllers playing and a fourth stopped; counting the stopped one would give 1.399. [ORACLE ep105 adv_skylandTownDestroyed T 10.522]
- The lightning flashes fall at random moments; see [Q-ep105-lightning-idle-phase](../../quirks/Q-ep105-lightning-idle-phase.md).

## The other lightning and light-flicker effects

- S1 has three more lightning or flicker effects, each a chore that keys lights or emitters. [LOCAL]
- Ep104's `fx_lightningFlashWither_idle` (5 s) is the WalkAnimator idle of the particle emitter `fx_lightningFlashWither` (fx_camFlashA, on `group_witherstorm`) in adv_forestChasm, adv_forestCave and adv_sorenCourtyard104Destroyed. [LOCAL]
  It keys `Emitter - Enabled` true from 0.0142 to 0.1475 s, so the emitter flashes once a loop, with a random start and time scale (0.85–1.15) like Ep105's. [ORACLE ep104 adv_sorenCourtyard104Destroyed cs_Enter_3]
  In the chasm's ride shots the flash sits behind the camera.
- Ep106's `env_everywhere_lightningEffect` (2.25 s) is no idle: eight cutscene chores play it as a nested resource (e.g. `parlor_cs_Enter_32`, block 8.469–9.084), keying `Light Intensity` on `light_ENV_lightning_*` and the shared fill, and `FX Color Tint` on the cutscene camera. [LOCAL]
  The parlor light reads 3.8100564 / 4.1457067 and the fill 2.7371898 / 2.7917142 at chore 8.5 / 8.8667. [ORACLE ep106 parlor_cs_Enter_32]
- Ep107's `fx_lightFlickerBuildingChippingExcavated` (2 s) is the WalkAnimator idle of `light_env_chippingBuildingInterior` in adv_badlandsTownExcavated, keying its `Light Intensity`. [ORACLE ep107 adv_badlandsTownExcavated cs_Enter_1]
  `adv_badlandsTownExcavated_vrStationLightsFlicker` is a nested resource of the helmet-struggle blocker (chore timing, no random phase). [LOCAL]
- Ep101–103 and Ep108 have no lightning chores. [LOCAL]
- All random-start idles take their phases from the never-seeded generator 0xda3f94; see [Q-ep105-lightning-idle-phase](../../quirks/Q-ep105-lightning-idle-phase.md) and [Q-ep104-flash-idle-phase](../../quirks/Q-ep104-flash-idle-phase.md). [EXE 0xda3f94]

## Additive masks [EXE 0x9ed610, 0x926dfb]

- An entry masks the additive layers of lower priority groups by `1 + (r.additiveMix · ctrl.additiveMix − 1) · w`, the group minimum scaling what is left below. [EXE 0x926dfb]
  `ctrl.additiveMix` = 1 − the resource's `additive(t)`.
- w is the entry's weight, `mask · ctrl contribution · wParent` (0x9ed610), also for a nested chore's mixer entering the outer one. [EXE 0x9ed610]
  So a nested chore fading out masks the layers below only as far as its resource controller still contributes.
- In Ep102 SorenInterior `cs_potionOfSwiftness_3`, Gabriel's `swingSwordLunge` (resource 12, additive 1 from 0.735, contribution 1 → 0 over 1.419–1.718) lets his head look-at through as it fades: head yaw −69° at 1.583, −87° at 1.633, −105° at 1.683, −117° at 1.733. [ORACLE ep102 cs_potionOfSwiftness_3]
- A mixer's own output carries `out.additiveMix` = the product of its groups' minima, so a mask inside a nested chore reaches the outer mixers too. [EXE]
  `jesse_lookAtsOff.chore` nested in the treehouse blocker idle (−500, the Background slot base) masks the eyes chore's head look-at (−598) and every lower additive on the body groups. [LOCAL D1 data] [FOOTAGE D1 pupils at 26/29/37 s]

## The list order of a mixer [EXE 0x6b3710, 0x6b3680, 0x6b3fbb–0x6b3fdc, 0x6b38e0, 0x6b3950]

- Each mixer keeps an active and an inactive list. [EXE 0x6b3710]
- A new entry goes to the head of the inactive list and marks the mixer dirty (insert 0x6b3680, add 0x6b3fbb–0x6b3fdc). [EXE 0x6b3680, 0x6b3fbb, 0x6b3fdc]
  A controller contribution crossing 1e-5 (0x6b38e0) and an additiveMix crossing 1 (0x6b3950) also mark it dirty. [EXE 0x6b38e0, 0x6b3950]
- The next mix rebuilds (0x6b3710): the active list followed by the inactive one is walked in order. [EXE 0x6b3710]
  A disabled entry, or one whose controller contribution (+0x20) is under 1e-5, goes to the head of the inactive list.
  The rest are sorted in by controller priority, highest first, after those already there with the same priority.
- So within a priority the order is when each entry became active, and the resources a chore adds at once (its Play, in resource order) start in reverse resource order.
- Additive layers of one priority compose in that order (acc = acc · a, 0x9ed610). [EXE 0x9ed610]
- In Ep105 `env_newWorld_cs_freeFalling_8`, Isa's `headGesture_lookRight_add` (resource 31, contribution 0.3 from the start) composes before her two `lookUpNoEyes_add` (28, 30), and at 12.5 s, after 30 went inactive and came back at 12.09 s, still before it. [ORACLE ep105 cs_freeFalling_8]
  Composing in resource order instead puts her head 3.4° off at 2.267 s.
- In S1 about a quarter of the chore agents with two or more pose resources have an equal-priority additive pair that this order affects (ep101 1,175 of 4,347, ep105 1,575 of 5,653); only pairs on the same bones change the pose. [LOCAL]

## The skeleton pose mixer, per bone [EXE 0x9e72c0]

`AnimationMixer<SkeletonPose>::ComputeValue` (0x9e72c0) follows the same rules per bone. [EXE 0x9e72c0]

- An entry whose first priority is below `mixer+0x34` (the lowest priority of any additive-flagged value or controller with additiveMix < 1, rebuild 0x6b3710) skips straight to the plain loop (0x9e76fd → 0x9e8651), where additive parts are never composed. [EXE 0x9e76fd, 0x9e8651]
- In the additive loop, a value adds to the group's mask only when it is additive-flagged (value byte +0x12 bit 0; a nested mixer has it when any of its entries does) or its controller's additiveMix (+0x4c) is not 1 (0x9e7c89–0x9e7ca2). [EXE 0x9e7c89, 0x9e7ca2]
  The mask is `1 + (r.additiveMix[bone] · ctrl.additiveMix − 1) · w[bone]` (0x9e7da6–0x9e7dcc), min'd within the group (0x9e7f15). [EXE 0x9e7da6, 0x9e7dcc, 0x9e7f15]
- **w[bone] is the bone mask · contribution on every bone, not only the bones the clip animates.** [EXE 0x9e7da6, 0x9ed610]
  In Ep105 `use_reggie_5` a face-only style idle keying `additive` = 1 (`skM1_idle_reggieSurpriseA`) hides the guards idle's `handToChinThinking_add` on Reggie's arm too, and his hand rises to his chin only when that idle is killed. [ORACLE ep105 use_reggie_5]
- **The same holds for a nested chore resource whose `additive` curve is above 0:** its mixer entry masks the lower groups' additive layers on every bone its group mask reaches, not only on the bones the nested chore's own values touch.
  In Ep107 BadlandsTownConstruct `env_badlandsTownConstruct_struggle_yankHeartSecondTime_3`, resource 37 nests `jesse_eyes_lookAtsOff.chore` (a face clip only, `additive` 1, contribution 1 from 1.583 s); with it playing, killing `jesse_eyes_default` (−548, the head and eye look-ats) changes no bone of Jesse (head, `heel_L`, `wrist_R` equal to 1e-6 at 2.408 s), and his heel moves smoothly through 2.2–2.55 s. [ORACLE ep107 struggle_yankHeartSecondTime_3]
  Masking only the face bones would let the head look-at's whole-body `skM1_jesse_lookAtRightToLeft_add_noMask` axis clip reach his legs, with a target almost straight above his head swinging the yaw 50–100° a frame. [LOCAL]
- On a priority change the remaining-additive buffer is multiplied by the last group's mask, then rated full / partial / zero (0x9e7881–0x9e7919). [EXE 0x9e7881, 0x9e7919]
  A full group ends the walk only when the remaining additive is zero (0x9e7961–0x9e7988). [EXE 0x9e7961, 0x9e7988]
- A non-additive value at additiveMix 1 never touches the mask, whatever its weight. [EXE]
  A full-body absolute pose at a higher priority (a dialog chore at 9900, a style idle at −600) does not hide a lower chore's additive layers; only an `additive` curve (or a nested mixer carrying one) does.
- The per-bone result `out+0x10` (additiveMix) starts at 1 (0x98d590 / 0x98d5d0) and is written only at the end of the additive loop (0x9e79bb–0x9e7a44: the product of the two buffers). [EXE 0x98d590, 0x98d5d0, 0x9e79bb, 0x9e7a44]
  SPV and CSPK outputs (0x83c310, 0x843050) never write it. [EXE 0x83c310, 0x843050]

## Base-layer additives under dialogs [EXE] [LOCAL Ep101 slice]

- Base-layer additives under dialogs are masked by content, not by the mixer.
- 198 of 261 S1 body style idle chores (`skM*_idle_*`) key `additive` = 1 and hide the walk idle's additive layers while they play. [LOCAL]
  63 key 0 and don't, among them PETRA-BODY StandA (`skM1_idle_petra.chore`; her LeftHandHip and HandsOnHips idles key 1) and REUBEN-BODY StandA.
- Example: in the townFair backstage, Petra's `Walk Animation - Idle` (`adv_townFairHallBackstage_petraInvestigateidle.chore`, −1000) keys two `skM1_minecraftGM_lookDown_add` layers at constant contributions 0.667 and 1.0. [LOCAL]
  In `use_petra_3` her body is the dialog's `skM1_petraStandA_toLeftHandHip` (9900, contribution 1 before its first key) over the StandA style idle, so her head stays ≈ 52° down until the style idle turns to Hips at 6.19 s.

## Strings, bools and handles [EXE 0x92c5d0, 0x9253d0, 0x8f0cb0–0x90ca51]

- Strings and bools don't blend (0x92c5d0 / 0x9253d0). [EXE 0x92c5d0, 0x9253d0]
  In each priority group the last live entry wins, at the group's largest weight.
  The result is the highest group whose weight is at least half the largest.
  Additive (value flag 0x10000) strings never show.
- **Handles** (`Handle<T>` values, e.g. a camera's "Lens - Current Lens") don't blend either, but their mixer (`AnimationMixer<Handle<T>>::ComputeValue`, the template family at 0x8f0cb0–0x90ca51, e.g. 0x8f16b0) has no half-weight test. [EXE 0x8f0cb0, 0x90ca51, 0x8f16b0]
  Per priority group it takes the last live entry (weight > 1e-5) at the group's largest weight, and a group above 0.99999 ends the walk.
  The result is the highest group's value (0x8f1c43–0x8f1d05 overwrites from the lowest group up), and the output weight is the largest group weight. [EXE 0x8f1c43, 0x8f1d05]
  So a higher-priority handle wins at any weight.
- In Ep106's clues `(dirTrim) cs_outroInvestigation_1` master, the nested `cs_portraits_1_toEMBED` (priority 1000, contribution ramp 6.90124 → 6.90154) brings lens_100mm over the outer chore's lens_70mm (priority 10, weight 1) at master 6.90127, weight 0.1. [ORACLE ep106 cs_outroInvestigation_1]
  CameraLens.lua's lens callback then holds that frame with `RenderDelay(1)`.
- The same holds between two root chores: two plays of Ep102's `env_sorenCourtyard_timer_hopAcrossColumns_3`, 9900 at contribution 0.067 (lens_42mm) over 9899 at 1 (lens_35mm), give lens_42mm, FOV 54.504; at contribution 0 they give lens_35mm, 63.440 (the QTE timer's crossfade). [ORACLE ep102 timer_hopAcrossColumns_3]

## Location Info [EXE 0x92d470, 0xc60e84, 0x931fb0, 0x92dec0–0x92e136]

- `AnimationMixer<LocationInfo>::ComputeValue` (0x92d470, vtable 0xc60e84 slot 0x931fb0) walks the priority groups from the lowest up like the handle mixer, but the additive masks end the walk. [EXE 0x92d470, 0xc60e84, 0x931fb0]
  Per group the value is its last live entry, the weight the group's largest, and the group's mask the minimum of 1 − (1 − additiveMix)·weight over its entries.
  The remaining additive is multiplied by each group's mask, and once a full group (weight > 0.99999) has left less than 1e-5 the walk stops at that group.
  The result is the last full group walked (the last group walked when none is full), so a higher chore fading in takes the attachment only at full weight.
  The groups walked after it only blend their world placement into it (0x92dec0–0x92e136). [EXE 0x92dec0, 0x92e136]
- So a nested chore resource whose `additive` curve is 1 (additive mix 0, so mask 0) at full weight holds the attach against every higher-priority Location Info key. [ORACLE ep108 adv_snowyVillage use_Slab]
  Ep108 adv_snowyVillage's `use_Slab` blocker plays `skM1_idle_gladiatorHoldsLukasJournal`, whose clip attaches `obj_bookOpenable` to "GladiatorMaleA" (no such agent: the handler 0x4ebfa0 would detach it to the origin), over the free walk's nested book idle that attaches it to Slab. [EXE 0x4ebfa0]
  The callback sees only Slab values; the idle at −999, −500 or 0 over the free walk, the free walk at contribution 0.3, or a live GladiatorMaleA agent all leave the book on Slab.
  The idle at −1000, or alone, detaches it; over a top-level book idle without an additive curve the higher chore wins at 0.
- The weight test: the Slab book idle at priority 0 under the gladiator idle at 5 keeps the book on Slab at the gladiator's contributions 0.1, 0.3, 0.49, 0.51 and 0.9 (its world placement moving by under 6 cm) and detaches it at 1. [ORACLE ep108 adv_snowyVillage book weights]
- A dialog's crossfade into a clone of its chore therefore keeps the old instance's attachments until the clone is full. [EXE]
  Ep106 swamp `amb_skeletonArrowDodge_1` (the clone at priority 9900 fading in over the old instance at 9899) leaves `obj_arrowHero01` in the scene, and Ep105 jungle `amb_stopClosingDoors_1` leaves the diamond sword on Jesse.
- Per entry the value is read through 0x402770; each entry's mask 1 − (1 − additiveMix)·weight is computed at 0x92db24; closing a group multiplies the remaining additive by its mask (0x92d5d8); the walk's end test is at 0x92d894; the chosen group is copied whole, attachment included, at 0x92de1e–0x92de4e. [EXE 0x402770, 0x92db24, 0x92d5d8, 0x92d894, 0x92de1e–0x92de4e]
- That the walk goes from the lowest priority up, ties in insertion order, is inferred from the oracle's results; the code reading of the list order is open. [INF]

## Voice lines [EXE 0x626edf]

- A LanguageRes resource's controller runs at priority 10000 (0x626edf), whatever its `mPriority`. [EXE 0x626edf]
- Its lip-sync clip's values (`Speaker - Mouth Shape`) enter the speaker's mixers there, so lip sync beats mood mouths (95/98) for the whole line.
- A voice resource with `mFlags` & 0x2 or 0x400 plays no lip-sync clip. [EXE 0x627054]

## A chore adds no pose before its first resource update

- A chore played after the frame's chore update has its resources' curves on their controllers only from its first `ChoreAgentInst::Update`, the next frame; until then it puts nothing in the pose mixers. [ORACLE ep107 BadlandsTownExcavatedDawn]
  An example is a WalkAnimator idle that a cutscene's `Walk Animation - Idle` key starts at the property flush.
- In Ep107 BadlandsTownExcavatedDawn each `cs_Enter_*` keys the townspeople's idle to `adv_badlandsTownExcavatedDawn_idle_townpeople_01.chore`. [LOCAL]
  Its `petra_headGesture_rollEyes.anm` (contribution 0 until 5.18 s) is the only clip keying the eye-socket joints (`5da17e06…`, `65286fe1…`), at Petra's proportions: (0.1346, 0.2369, 0.2048) against the generic rest (0.1225, 0.2474, 0.1998).
  Along the natural path through the exchange the exe never moves Townsperson02's sockets (|Δz| ≤ 1.5e-6), although `PlayAnimation` of that clip alone moves them.
  Bones keep their transform when no value drives them (see [animation](visual/animation.md)), so a play-frame mix at the controllers' default contribution 1 would leave the roll value in place; see [KD-ep107-townsperson-eye-roll](../../known-differences/KD-ep107-townsperson-eye-roll.md).
- Not exe-checked: the props this would move for a frame at chore starts (Ep106 swamp `obj_swordDiamondJesse` at `freerun_tilingStageTwo`, Ep102 SorenCourtyard gravel at `cs_walkwayEntrance_5`). [INF]

## End [EXE]

- A chore releases its pose unless end-pause is set.

## Procedural_LookAt [EXE] [LOCAL] [FOOTAGE D1]

The resource type CRC is `bc6b9f28cc33a947` = CRC64("Procedural_LookAt").
- A look-at's value is a SkeletonPose value: only its axis chores' joints reach the agent, as additive entries at the resource's priority and bone mask. [EXE 0x8247d0]
- A Procedural_LookAt's X and Y axis chores are instanced at 0x825a33 → 0x8247d0, each as a nested instance on its own manual controller under the resource's, with its `default` agent the owner. [EXE 0x825a33, 0x8247d0]

### Settings [EXE 0x826e4c, 0x4949e0, 0x499cf0]

- The embedded object is empty; the settings are the resource's mResourceProperties over `module_procedual_look_at.prop`. [LOCAL]
- Host Agent Node (default `head`).
- Target Agent: exactly `cam` means the bottom scene's camera; 0x826e4c compares the whole string with "cam" after the remap, then 0x4949e0 SceneGetBottom → 0x499cf0 its camera. [EXE 0x826e4c, 0x4949e0, 0x499cf0]
- Target Agent Node (default `LookHere`; ignored for a skeleton-less target), Target Agent Node Offset.
- Constraints: Max/Min LeftRight, Max/Min Up, LR/UD fixed offsets; the type's field names spell "Offsset".
- X/Y Axis Chore (AnimOrChore), Rotate Host Node (default true), Maximum Per Second Angle Increment (default 300), Compute Stage (0 Idle, 1 Dialog Chore, 2 Final; default 1).
- The `cam` target reads the bottom scene's camera at the solve. [EXE 0x826e7d–0x826ec8]

### The eyes chore [EXE 0x6de4ec]

- A character's `Walk Animation - Eyes` chore (`<name>_eyes_default.chore`) is played by the WalkAnimator at priority −598 (0x6de4ec). [EXE 0x6de4ec]
- It holds two look-ats: the head (target `obj_lookAt<Name>`, stage 0, ±170/±80, full-body additive axis chores) and the eyes (`obj_lookAt<Name>Eyes`, stage 2, ±45/±20, Olivia ±25, pupil-slide clips). [LOCAL]
- Reuben's uses the module defaults (stage 1, 300°/s). [LOCAL]
- Ep101's `jesse_eyes_lookRightLeft_add.anm` is a 2-sample CSPK (lerp): x = −1 slides the pupil 0.0319; Ep105 and later re-exported it as a 61-sample eased SPV (0.045). [LOCAL]

### Solve [EXE 0x826c50]

- Look-at stage 1 (0x825ed0) is not traced. [INF]
- Solve (0x826c50) runs once per frame when the agent's pose is first needed, after the frame's Movers (see [frame](engine-api/frame.md) "The frame"). [EXE 0x826c50]
- The target and the camera are where this frame's Movers put them; the host's skeleton is last frame's (the stage-0 absolute pose, the stage-2 final pose).
- P = the target node's world · offset; d = host node⁻¹ · P, with the host's world from the absolute pose (no additive layers) at stage 0 and the final pose at stage 2.
- yaw = sign(dx)·acos(dz/|dxz|), pitch = asin(dy/|d|), with sign(0) = 0 and 1e-20 guards.
- Per axis the constraint whose range is nearest wins, its fixed offset added; with none, 0 within ±90.
- The rate limit clamps to last ± max/s·dt when max/s ≠ 0.
- x = yawC/MaxLR (or (yawC − MinLR)/(−MinLR) − 1 below 0), likewise y, clamped to [−1, 1].
- Each axis chore (on a manual controller) is set to (x + 1)/2 of its length, and an animation axis to that fraction.
- The axis chores' additive clip values enter the agent's mix as additive entries at the resource's priority and group mask.
- A missing target keeps the last times.
- When the solver has no input (no target position), the look-at keeps its last axis times. [EXE 0x8299b0]

### Rotate Host Node [EXE 0x825a94–0x825b4c, 0x829650, 0x829410, 0x8287fa–0x828b96, 0x825450]

- AddToChoreInst (0x825a94..0x825b4c) makes a second value, Procedural_LookAt_Value (ctor 0x822fc0, vtable 0xc4355c, ComputeValue 0x829650), beside the animated one when axis chores are set. [EXE 0x825a94, 0x825b4c, 0x822fc0, 0xc4355c, 0x829650]
- With Use Private Node (+0x70, default true; every S1 look-at that rotates its host), 0x825450 makes the skeleton node `<host>:procedural look` (a fresh SklNode: identity, zero translation), attaches it to the host's parent and the host to it, and the value is a Transform value (type 3) named after that node. [EXE 0x825450]
- ComputeValue (0x829410) runs Solve and, when it succeeds, outputs `Quaternion::SetEuler(X = −pitchC·π/180, Y = yawC·π/180, Z = 0)` (0x675c90) = qY(yawC)·qX(−pitchC) with the node's current translation (zero), at the resource's contribution. [EXE 0x829410, 0x675c90]
- A failed Solve (no target, a target-less module-default look-at) outputs identity (0x82959f). [EXE 0x82959f]
- Without a private node it writes the host joint of the SkeletonPose (0x98d4d0) at the joint's contribution (flag 0x200). [EXE 0x98d4d0]
- Solve's Rotate Host branch (0x8287fa..0x828b96) ignores the Compute Stage: it sets the host node's local rotation to +0x80 (identity, 0x825618), rebuilds its world from the parent's (final pose), takes d = conj(worldQ)·(P − worldT), and restores the rotation. [EXE 0x8287fa, 0x828b96, 0x825618]
  So with the private node d is P in the host's parent frame.
- The private node's value blends from its rest (identity) by the look-ats' contributions, and is at rest when no look-at drives it, so a look-at fading out turns the host back. [ORACLE2 ep204 Previously On, `env_prisonCellXara_cs_tunnelTalk2_9` in `env_previouslyOn_cs_protectOrBetray_1`: `$MCSM_DATA/evidence/anim5/oracle/poM`]
  Lluna's look-at at Radar (the module defaults: host `head`, Rotate Host Node, Use Private Node) turns her Head 34° under Neck2 at contribution 1 and back to 0° over the contribution's 1 → 0 key (1.65–1.9 s); her Head stays at 0–1.6° under Neck2 for the rest of the recap (`oracle/poJ`, `poL`).
- Users in the data: Ep101 `jesse_lookAt` (head, spine0/2/3) and the zombies' and endermen's `*_lookAt_combat` (spine0); Ep102 Calvin and IntellectualMaleB in EllieCourtyard (head, ±30/−20..35, 300°/s), and Magnus at the temple. [LOCAL]
- Inside Solve's Rotate Host branch, the host node's measuring frame (its world from the final pose with the local rotation set to identity) is built at 0x82881f–0x828b3e. [EXE 0x82881f–0x828b3e]
- A private look-at node sits between the host joint and its parent with a zero translation, so the host's local becomes (P·Q, P·T); the absolute pose, stage 0's source, reads bones only and does not see the private node. [EXE 0x824e00]
- Rotate Host Node without Use Private Node writes the host joint's own value. [EXE 0x829775]

### Targets [EXE 0x6df620–0x6df8a7, 0x6dfca0, 0x6dfeeb, 0x42c6a0, 0x402620, 0x512500, 0x512b40]

- The WalkAnimator's `SetAgent` (0x6dfca0) registers 0x6df620 on `Eye Look-At Properties` (at 0x6dfeeb, before `Idle Agent Remap`) and fires it with the current value (0x42c6a0), and again on a change. [EXE 0x6dfca0, 0x6df620, 0x6dfeeb, 0x42c6a0]
- With a handle that names a loading props, the pref `Project Generates Procedural Look At Targets` true (0x402620 on [0xdd5de8]; project_auto_acting.prop) and a global function `GenerateLookAtTargets` (0x512500), it calls that function on a new main-state thread resumed at once (0x512b40) with the agent and the props handle. [EXE 0x6df620–0x6df8a7, 0x402620, 0xdd5de8, 0x512500, 0x512b40]
  An empty handle is skipped: the sheep, lights and torches inherit module_walk_animator's.
- ProceduralLookAt.lua's GenerateLookAtTargets attaches `obj_lookAt<Name>` to the agent's root at `Eye Look-At Position` (0, 1.5, 1.5), and with `Eye Look-At Child Properties` attaches `obj_lookAt<Name>Eyes` to it at the origin. [LOCAL ProceduralLookAt.lua]
  Chores key them with blocking tracks.
- `*_lookAtsOff.chore` masks the layers with additive = 1 entries; Jesse's head is masked for most of D1, and his eyes are live. [LOCAL D1 data]
- **A target that doesn't exist when its chore plays stays missing.** [ORACLE ep107 BadlandsTownExcavatedDawn]
  The look-at aims only if its `Target Agent`, through the chore's remap, names an agent when the chore is instanced; otherwise it never solves for as long as its controller lives (no effect, the axis chores add nothing), even once the target exists.
  In Ep107 BadlandsTownExcavatedDawn the townspeople's Idle Agent Remaps are shuffled in the shipped scene (`Townsperson03` maps `GenericMaleBadlands` → `Townsperson02`, `04` → `03`, `02` → `04`), so `Townsperson03`'s eyes chore, played at its setup, drives `Townsperson02` and aims at `obj_lookAtTownsperson02`, which only `Townsperson02`'s later setup (file order) makes.
  Moving `obj_lookAtTownsperson02` then leaves `Townsperson02`'s head still, until `Townsperson03` plays its eyes chore again.
  The camera (`cam`) and an empty target are not names.
- The `Eye Look-At Properties` callback skips an empty handle and a handle whose props don't load. [EXE 0x6df659–0x6df688]

## Open

- How the chore mixer's group-weight step (0x9ecb30) behaves with several groups below full weight. [INF]
- In Ep102 `cs_magnusDefeated_26` (chore time 21.41–21.42 s) the exe shows no tractor beam over Magnus. [ORACLE ep102 magnusInterior cs_magnusDefeated_26]
  The beam is `obj_coneWitherstormA` (`obj_coneWitherstormA.d3dmesh`: a 154.6-long cone, apex at the origin, radius 2.95 at the base; Alpha Mode 5, Render Constant Alpha 0.4, diffuse (0.33, 0.33, 1)), attached to `skM0_witherstormStageB`'s middle head bone (`ec83c5a57c53be75`, joint 11) 15.2 behind it and turned −93° about x, so it points out of the mouth. [LOCAL]
  At that time the head is driven by `skM0_idle_witherstormStageBDestroying.chore` nested in `_26` (priority 1, over the same idle at −1000) between its blocks 3 and 4 (20.604–22.553 s), where its Time curve runs from 0.7324 back to 0 while its contribution fades 1 → 0 (20.351–22.553 s). [LOCAL]
  Whether the exe gates a nested resource to its blocks there is not traced; blocks are otherwise editor metadata. [INF]
