# Chore (`.chore`)

This file covers the chore class layout, its resource kinds, how the exe instances and times a chore when it plays, and resolved key names.
How values reach agents is in [chore-values.md](chore-values.md); how they mix, the first pose, the end and procedural look-ats are in [chore-mixing.md](chore-mixing.md).

## Classes and layout [LOCAL]

S1 types: Chore 90e0ab0f, ChoreResource 0e62c104, ChoreAgent e7b83a02, Block 869f4069.

```
Chore: String mName[b]; Flags; f32 mLength; i32 mNumResources; i32 mNumAgents; PropertySet mEditorProps[b];
       String mChoreSceneFile[b]; i32 mRenderDelay; LocalizeInfo[b]; DependencyLoader<1>[b]; ToolProps; Map<Symbol,WalkPath>[b];
       tail: mNumResources × ChoreResource; mNumAgents × ChoreAgent
ChoreResource: i32 mVersion(2); Symbol mResName; f32 mResLength; i32 mPriority; Flags; String mResourceGroup[b];
       HandleBase mhObject[b]; Animation mControlAnimation[b]; DCArray<Block{f32 start; f32 end; bool loop; f32 scale}>[b];
       8 × bool (mbNoPose, mbEmbedded, mbEnabled, mbIsAgentResource, 4 view flags); PropertySet mResourceProperties[b];
       Map<String,float>[b]; i32 mAAStatus; tail if embedded: 2 × u64 typeCrc + embedded object (e.g. a whole Chore)
ChoreAgent: String mAgentName[b]; Flags; DCArray<int> mResources[b]; Attachment[b]; ActorAgentBinding[b]{String}; Rule[b]
Animation (control curves): i32 ver(4); Flags; Symbol; f32 length; f32 additiveMask; ToolProps;
       [block] u32 nValues; u32 dataBufSize; u32 nTypes; nTypes × {u64 typeCrc; u16 count; u16 ver};
       values = KeyframedValue<T>{[b]{[b]{Symbol mName; i32 mFlags}}; T min; T max; [b]DCArray<Sample{f32 t; bool interp; i32 tangent; T v}>};
       u32 flags × nValues; u16 marker (present even when nValues == 0); if marker == 0: u64 name × nValues
```

- `ChoreResource.mhObject` type CRCs: Animation `774cfa08ca715d06`, Chore `72b05ee52ab65857`, LanguageRes `3be17704e64cebda`, SoundEventData `809da55341ab9e70`, Procedural_LookAt `bc6b9f28cc33a947`, SoundEventSnapshotData `f9f4a9c47b852d14`.
- S2: `mAAStatus` becomes `AutoActStatus`, and KeyframedValue gains Quaternion, Vector2, ScriptEnum and Handle<SoundData>; the reader is the same otherwise.

## Resource kinds [LOCAL]
- A `<agent> path blocking` agent resource (`mbIsAgentResource`, `mFlags` 0x800) is built at 0x6f5160. [EXE 0x6f5160]
- A `ChoreAgent` names its agent-properties resource after the agent (`ChoreAgent` 0x6f4b60); `Chore` finds a resource by its `mResName` Symbol at 0x6eb8b0. [EXE 0x6f4b60, 0x6eb8b0]
- `Chore::FindAgent` (0x6eb6c0) returns the index of the agent whose name Symbol matches, case-insensitively, or −1. [EXE 0x6eb6c0]

### Animation

- An `.anm` resource plays body, face and additive layers on timed blocks.
  Its control curves are `time`, `contribution` and `additive`.
- **Mirrored** resources have `mFlags & 0x10000`. [LOCAL]
  S1 has 1,835 of them in 1,155 chores (104 in Ep101's 73), and every one is an `.anm`. [LOCAL]
  AddResources sets the resource controller's bit 0x8000000 for them (0x6ed34e), and `mFlags & 0x20000` sets 0x10000000 beside it. [EXE 0x6ed34e]
  The clip's skeletal values play mirrored; see [animation](visual/animation.md) "Animation → bone transforms". [EXE]
  The control animation's own values (`absoluteNode` included), the clip's movers and its properties play as authored. [EXE]

### Nested and embedded chores

- A Chore resource nests a chore (blinks, mood transitions, idles), sometimes embedded.
- The resource's `mResourceProperties` key `d3f307f7bc0feea8` (`Map<String,String>`) renames parent agents to the nested chore's agents, e.g. `{"Jesse":"MinecraftGM"}`. [LOCAL]
- **Embedded chores** (`mbEmbedded`) have a name CRC but no file. [LOCAL]
  In the treehouse, 40 of 58 are held by no `ChoreAgent`. [LOCAL]
  For example, `cs_punchIt_2`'s 122 agents have empty `mResources`, and all of its content sits in 3 embedded chores. [LOCAL]
- A resource no agent lists is never instantiated when its chore plays. [EXE]
  Embedded chores load inline and are registered under their `mResName` when resource `mFlags & 0x1000` (all 40 treehouse ones are), so they are reached only by name, e.g. through `Chore Scrubber - Chore` or `Struggle - Scrubbable Chore` handles. [EXE]
- A nested instance's remap maps nested names to the parent level's names, one level only (0x6ee1b6). [EXE 0x6ee1b6]

### Master cuts [EXE 0x6eda60, 0x6ec000, 0x6ede50]

- A resource with `mFlags & 0x4000` is a master cut; 0x5000 is cut plus master.
- `Chore::Play` (0x6eda60) plays the embedded chore returned by `Chore::GetMasterCut` (0x6ec000) instead of the file's top level.
  GetMasterCut returns the first resource with 0x4000, else the chore itself.
  A cut chore (`mFlags & 0x40`) redirects to its owner.
- Every engine and Lua play path passes 0 for the bypass argument.
- `Chore::Play` is thiscall: ecx is the Chore, whose `mName` is the MSVC string at +0 (as `DlgExchangeGetChore` reads it), and the stack holds the out ChoreInst, the priority, the remap and the controller, then more. [EXE 0x6eda8f, 0x710f3f]
- The master cut usually nests the original as a 0x2000 resource with a `Time` remap, e.g. `(Post Ratings) env_forestTreehouse_cs_treeHouse_1.chore` (17.95 s, the original at 4.5–17.95). [LOCAL]
- Nested instancing (0x6ede50) does not substitute master cuts.
- 428 of S1's chores have a master cut. [LOCAL]
- Master cuts that name a sibling cut by CRC resolve to that sibling. [LOCAL]
- The exe registers named embedded chores in the object cache by `mResName` at load. [EXE 0x854f57–0x854fea]

### Animations owned by props

- A character prop's `AnimOrChore` keys name its walk (`5204a0ae17d2876d` = `Walk Animation - Forward`), face default (`066fa99e785587be` = `Walk Animation - Idle Face`) and idle (`1a23907d9f49150b` = `Walk Animation - Idle`). [LOCAL]
- **The WalkAnimator's remap** [EXE 0x6dcde0, 0x7dd6ac, 0x826e05, 0x619aee]: the WalkAnimator plays its chores (`Walk Animation - Idle`, `- Idle Face`, `- Eyes`, `- Forward`, `Talking`) with one remap.
  The remap is the agent's `Idle Agent Remap` (`Map<String,String>`, default empty) and then `default` → the agent, written last so it wins (0x6dcde0).
  Chore agent names match it case-sensitively (0x7dd6ac).
  A hit names the mapped agent; a miss keeps the chore agent's own name, which must then be a live scene agent.
  The whole map also reaches the chore instance, so a look-at's `Target Agent` resolves through it (0x826e05).
  Style idles use a separate `{default, Default, DEFAULT}` → agent map (0x619aee).
  801 of 878 Ep101 prop chore slots name their agent by something other than `default`. [LOCAL]
- **Bulk idles** [LOCAL ChoreUtilities.lua, SkylandTownDestroyed.lua, env_skylandTownDestroyed.dlog]: `AgentSetBulkIdles(agents, base)` sets each listed agent's runtime `Walk Animation - Idle` to `<base>_<Skeleton Face>.chore` and `Idle Force Start` to −1.
  Ep105's scene-local copy `SkylandTownDestroyed_SetBulkIdles`, called from dialog script nodes, does the same.
  The base gets `<scene>_` in front unless it starts with `adv_`; a base ending in `.chore` is used as is.
  `Skeleton Face` is a character prop string (`jesse`, `ivor`, `petra`: the face rig the generic shares).
  The `<base>_<face>.chore` files have one agent, `default`, so they play through the WalkAnimator's remap on each agent.
  The dialog names them only from exchanges under a `Skeleton Face` conditional chain (cases Jesse, Petra, Ivor) that no script or node jump names, which keeps them in the build. [INF]
- **An animation in place of a chore** [EXE 0x61f790, 0x95fae0, 0x6dd4ea, 0x6dd969, 0x6de2b3–0x6de2c7, 0x6dd5e6–0x6dd6a3, 0x6dd9fa–0x6ddabd, 0x6de3aa–0x6de46e]: an `AnimOrChore` key whose animation handle (`mhAnim`, tried first) resolves plays that animation instead of a chore, on the owner itself.
  It gets a fresh controller, looping (flags 0x40), with the clip's length and the same random draws as the chore path.
  It is added to the owner's AnimationManager (0x61f790 → 0x95fae0) with flags −1, so its movers reach the Mover; the forward clip's −3 does not.
  There is no remap.
  Its priority is the controller's before the branch, which `Chore::Play` would otherwise overwrite: Idle −1000 (0x6dd4ea), Idle Face −1001 whatever the mode (0x6dd969; its chore is −1000 before Ver2), Eyes −1000, or −548 after Ver2 (0x6de2b3–0x6de2c7).
- Ep101 has 83 animation idles and 86 animation faces (pigs, chickens, chicks, sheep, squids, zombies, zombie pigmen, creepers, endermen, the Skeleton, the iron golem, the ghast, the Wither Storm), no animation eyes, and no key holding both. [LOCAL]
- `Talking` and `Talking Idle` (0x6dcf90, priority 10000 at 0x6dd068) have the same shape, animation first with flags −1 (0x6dd1b8–0x6dd1cc). [EXE 0x6dcf90, 0x6dd068, 0x6dd1b8–0x6dd1cc]
  The rest of that branch is not traced. [INF]
- **The random draws before the branch** [EXE 0x640aa0, 0xda3f94, 0x6dd991–0x6dd9f5, 0x6de341–0x6de3a5]: they use 0x640aa0 on the engine generator 0xda3f94.
  The Idle's draws (a scale in `Idle Scale Range`, a random start) happen when `Idle Force Start` < 0.
  The Idle Face's and the Eyes' draws are unconditional: time scale 0.85 + 0.3·u ([0xc4ce4c], [0xc4ce50]) and a start at u·length.
- Every WalkAnimator chore plays with the WalkAnimator's remap: Idle at 0x6dd737, Idle Face at 0x6ddb70, Eyes at 0x6de507. [EXE 0x6dd737, 0x6ddb70, 0x6de507]
- The animation-valued base layers' priorities are read from constants: Idle −1000 at [0xc2d424], Idle Face −1001 at [0xc2d428]; Eyes is −1000 unless bit 1 of [0xdd5a84] is set (by `WalkAnimatorUsePrioritiesVer2`). [EXE 0xc2d424, 0xc2d428, 0xdd5a84]
- An animation-valued base layer's clip loops on the owner by its own controller, which AddAnimation binds to the owner's scene. [EXE 0x95fb2b]

### Voice lines and sound events

- **LanguageRes** is a voice line; its name is crc64("<landbId>.lang") and its block gives the start time. [LOCAL]
- **SoundEventData** is an FMOD one-shot; its name is crc64("{event-guid}") (see [audio](audio.md)), and its blocks give trigger times. [LOCAL]

### Agent property tracks

- Agent property tracks have `mbIsAgentResource` set and mResName = crc64(agent). [LOCAL]
- Flags 0x8 mark keyframed property keys. [LOCAL]
  Seen: `Runtime: Visible`, `Active Camera`, `Lens - Current Lens`, `Lens - Focal Length`, `Mesh <stem> - Visible`, `Style Idle`/`Style Guide`, `Sound Event Emitter - *`, `Sound Ambience - *`, `Sound Reverb - Snapshot`, `Scene: Location Info`.
- Flags 0x10 mark procedural transform tracks. [LOCAL]
- **Lens keys** [LOCAL CameraLens.lua]: activating a camera or its lens (`InitFocalLength`, main/17) sets the focal length to the lens's `Lens Definition - Default Focal Length` clamped to its `Zoom Range`.
  A later change of `Lens - Focal Length` on the current camera (`OnFocalLengthChange`, main/24/2) is a zoom fraction, clamped to [0, 1], and to 0 on a fixed lens (min == max).
  `SetFocalLength` (main/16) sets `Field of View` = fToFov(min + (max − min)·fraction), with fToFov(f) = 2·deg(atan(43.2666 / 2f)).
  17 treehouse chores key it on the zoom lenses `lens_35mm_120mm` and `lens_70mm_120mm`.
- **`Mesh <stem> - Visible`** keys show and hide one of the agent's meshes; a chore may carry them only as hashes (`83d03a32621f7b82` = `Mesh obj_lampRedstoneForestTreehouse_default - Visible`). [LOCAL]
  Clips name the meshes as the animator's rig did, so some names match no mesh the agent has. [LOCAL]
  Examples: the skeleton bow clips `obj_bowA_Skeleton_skM1_skeleton*` (toHoldBow, HoldBow_toStandA, HoldBow_shootArrow) key `Mesh obj_bowA_Skeleton_default/halfPulled/pulled - Visible`, and the Ep105 ram clip keys `Mesh obj_bowA_skeleton01_* - Visible`, while the bow's meshes are `obj_bowA_default/halfPulled/pulled` (obj_bowA.prop). [LOCAL]
  Such a key changes nothing and is not even created on the agent: with the nested toHoldBow playing since chore 2.71, `AgentGetProperty("obj_bowA_skeleton01", "Mesh obj_bowA_Skeleton_pulled - Visible")` is nil. [ORACLE ep105 amb_killSkeletonPetra_1]
  The bow keeps its default mesh until the nested `skM1_action_petraSwingsPickAxeHitsSkeletonTowardsJesse` (chore 10.81, real names) switches it to pulled, between master times 10.524 and 10.569. [ORACLE ep105 amb_killSkeletonPetra_1]

## Runtime basics [EXE]

- **Blocks** are editor metadata; resource time comes from each resource's `Time` curve. [EXE]
- **Instancing per agent:** `ChorePlay` creates one agent instance per `ChoreAgent` whose (remapped) name is a scene agent. [EXE]
  Each agent instance lists its resources by index, and each (agent, enabled resource) pair gets its own manual controller under the chore's.
  Remap maps are case-sensitive; agent lookup is case-insensitive.
- **Agents no scene has** [EXE 0x7dd560, 0x7dd876, 0x7dd88c–0x7de0df, 0x7de0fe, 0x4949e0, 0x4995a0, 0xe0ed60]: when the (remapped) name finds no agent (`FindAgent` 0x7dd876), `CreateAgents` (0x7dd560) falls back to the bottom scene (`SceneGetBottomScene` 0x4949e0; fallback 0x7dd88c–0x7de0df).
  A name ending in `.scene` (case-sensitive) becomes that scene's own agent (0x4995a0).
  A name starting with `audio_` and then one of `audio_ambience_interface_`, `audio_listener_interface_`, `audio_music_interface_`, `audio_reverb_interface_`, `audio_sfx_interface_` (a static table at 0xe0ed60) becomes that prefix plus the bottom scene's name with its extension cut at the last `.`.
  Minecraft2.exe tries each prefix's camel-case form after it: `_interface` replaced by `Interface` (`audio_sfxInterface_`), and a name starting with it becomes that form plus the bottom scene's name, its extension cut, with `Interface_adv_` replaced by `Interface_` (`audio_sfxInterface_terminalMontage` in the Control Center → `audio_sfxInterface_terminalControlCenter`). [EXE2 0x140439866–0x140439bc8, 0x140100370]
  Only then is an agent still missing skipped (skip test 0x7de0fe), unless `mFlags & 4`.
  So chores shared between scenes sound and switch cameras in whichever scene plays them. [LOCAL]
  Ep205's `cs_notFair_1`, played in the Control Center, keeps its gauntlet, teleport and admin sounds on the montage's `audio_sfxInterface_terminalMontage`; Minecraft2.exe plays all ten there. [ORACLE2 ep205 Control Center, cs_notFair_1]
  Examples: `skM1_craftingCreateItem*` use `adv_wildernessMine.scene` and `audio_sfx_interface_adv_wildernessMine`, the sword-swing and zombie-hit chores `audio_sfx_interface_adv_wilderness`, and `env_theNetherTrainTile_combat_swingAtFireballs_1` its own scene's; the town fair, templeHubNight and townFairHall play them (17 such plays in an Ep101 playthrough). [LOCAL]
- **Enabled rules** [EXE 0x6ed1a0, 0x6ed262, 0x853bb0, 0x854b60, 0x8459b0, 0x845c40, 0x6ed7bf, 0x7dd560, 0x7dd646–0x7dd665]: a resource's `Chore Resource- Enabled Rule` property (Symbol `eb5c378a30aab3cc`, a `Rule`) and a `ChoreAgent`'s `mAgentEnabledRule` gate instancing when the chore plays.
  AddResources (0x6ed1a0) tests the resource rule at 0x6ed262 through 0x853bb0/0x854b60 → 0x8459b0 → `Rule::TestConditions` (0x845c40), and skips at 0x6ed7bf; CreateAgents tests the agent rule at 0x7dd646–0x7dd665.
  A rule whose conditions and actions are both deep-empty (0x8459b0) is never tested.
  Otherwise a false `TestConditions` (the dialog rules' test, see [dialog-runtime](dialog-runtime.md) "Rules") skips the resource or the agent: no binding, no values, no sound event.
  Nested chores test their resources the same way.
  Ep101 has 40 gated resources in 19 chores and 14 agent rules. [LOCAL]
  Examples: Reuben's `petraArrives_1` and `failSpiderStruggle_1` property resources on `"1 - Told Reuben to Run" == false`; the NV_Reuben `SoundEventData` on `audio_sfx_interface_adv_wildernessMine` in the mine chores on `Reuben."Runtime: Visible" == true`; townFair `ivorIntro_1` and `shadyDeal_*`. [LOCAL]
  Agent rule examples: `ui_health_parent` in `ui_notification_*` on `ui_health.scene` visible; townFairHallBackstage `peek_golem_1`; wildernessTile `successFireWall_1`'s friends on `group_freerunJesseRig`'s obstacle chore. [LOCAL]
- **Nested chores:** a nested chore gets one new instance per (agent, resource), running on the resource controller (length `mResLength`, priority `mPriority`, never end-paused or looped). [EXE]
  It instantiates exactly one nested agent: the parent chore agent's name through `Chore- Agent Name Remap`, else the nested `default` agent.
  That agent drives the parent's scene agent, and its mixers enter the parent's at the resource priority.
- **Time:** `Time(t) × length` goes through `SetTime`. [EXE]
  `SetTime` clamps above the length (unless looping), fmod-wraps below 0, adopts the time as the length when the length is 0, and gives 0 for a negative length (the −100000 sentinel).
  A resource without a `Time` curve is time-synced: it takes the chore's time with no clamp.
- **Empty curves:** a `KeyframedValue<float>` with no samples evaluates to 0 and is still bound by name, so an empty `Time` holds at 0 and an empty `contribution` mutes the resource. [EXE]
- `ChoreAgentInst::Update` (0x7de590) sets every resource controller from its `Time`, `contribution` and `additive` curves at the chore's eval time, then the nested chores. [EXE 0x7de590]
- A resource without a `Time` curve is time-synced (0x5fc4a0): its time is the chore's eval time with no clamp or wrap of its own (0x5fc440). [EXE 0x5fc4a0, 0x5fc440]
- `CreateAgentInst` (0x7dd140) applies the remap {chore agent: outer name} case-sensitively, after {agent: scene agent}. [EXE 0x7dd140]
- The bottom-scene fallback tests a `.scene` suffix case-sensitively (0x4341c0) and the audio-interface prefixes with a starts-with test (0x4340e0); the scene name's extension is cut at its last `.` (0x50c8c0, 0x434850). [EXE 0x4341c0, 0x4340e0, 0x50c8c0, 0x434850]
- The five audio-interface prefix strings of the table at 0xe0ed60 are built once, at 0x7ddb8f–0x7ddf44. [EXE 0x7ddb8f–0x7ddf44]
- A `ChoreAgent::Attachment` whose target has no scene agent writes the `Scene: Location Info` value back unchanged (0x7dedba). [EXE 0x7dedba]
- A `ChoreAgent`'s `mFlags` 2 exempts its non-skeletal values from resource-group includes. [EXE 0x7e04fe]
- Each resource's controller takes its time, contribution and additive weight from the resource's `Time`, `contribution` and `additive` curves every update. [EXE 0x7de590]
- A resource without a `Time` curve is time-synced to the chore, with no clamp. [EXE 0x5fc440]
- An empty `KeyframedValue<float>` evaluates to 0 with contribution 0. [EXE 0x5bd1d0]
- A `ChoreAgent::Attachment` whose target resolves to no scene agent writes nothing. [EXE 0x7dedba]

## More resolved key names [LOCAL]

| Hash | Name |
|---|---|
| a0cdef2c… | `Chore Resource- Targeted Blocking Agent Names` |
| ed39f3e4… | `Chore Resource Property- Clip Resource Filter` |
| 7ed5ab1e… | `Struggle - Scrubbable Chore` |
| 72502b1e… | `Chore Scrubber - Chore` |
| 6e40013e… | `Sound3d: Draw Min/Max Spheres` |

## Chore length

- `Chore::GetComputedLength` (0x6eba10) is the latest of every enabled resource's last block end (`mBlocks` +0x94, only the last block) and its control values' `GetMaxTime`, starting from 0. [EXE 0x6eba10]
- `GetMaxTime` (vtable slot 3) of a keyframed value is its last sample time, 0 without samples (0x5bcf30, 0x5bee80; a CompressedPathBlockingValue's base samples too); a SkeletonPoseValue answers 0 (0xa05cd0). [EXE 0x5bcf30, 0x5bee80, 0xa05cd0]
- `Chore::SetLength` (0x6ebb00, Lua `ChoreSetLength`): a length > 0 is taken as is; −2 gives the computed length; any other value (≤ 0, NaN) gives the larger of the old and the computed length. [EXE 0x6ebb00]
- A dialog Exchange's generated chore is a `Chore` built by its ctor (0x6ecb10), then `SetLength(100)` and `SetLength(-1)` (the computed length, 0 with no resources). [EXE 0x96ddc0, 0x6ecb10]

## Lua-side chore edits

- `Chore::GetComputedLength` takes the latest end over the enabled resources: the last block's end and the latest key time of their values. [EXE 0x6eba10]
- `Chore::SetLength` with a length above 0 sets it, −2 sets the computed length, and anything else keeps the larger of the old and the computed length. [EXE 0x6ebb00]
- `Chore::FindAgent` finds a chore agent by the Symbol of its name, so case-insensitively; −1 when there is none. [EXE 0x6eb6c0]
- A chore's agent-named resource is the resource whose name is the agent's, matched by Symbol. [EXE 0x6eb8b0]
- `KeyframedValue::AddSample` creates the value when the resource lacks it (its flags are set only then), inserts the sample in time order, and turns tangent mode 0 into 2. [EXE 0x769fb0]
- `ChoreSetLength(chore, len)` calls `Chore::SetLength` and returns true when the chore loaded. [EXE 0x76c9f0]
- `ChoreRemoveAgent(chore, name)` removes the agent found by name Symbol (its resources stay) and returns true when it removed one. [EXE 0x76db90, 0x6ec300]
- `ChoreAddAttachmentKey(chore, agent, time, attachTo, node [, tangent [, transient [, pos, quat]]])` adds a "Scene: Location Info" key to the agent-named resource (none: nothing), creating the value as a property (kind 5, 0x500000; transient 0x100000 or persistent 0x80000); the transform is pos/quat when given, else the live agent's world transform, relative to the attachment agent when there is one (identity when it isn't found), with the root node without one. [EXE 0x76f230]
- `LuaToTangentMode` maps 0..3 to 1..4 and anything else to 0. [EXE 0x515310]

## Controllers

- A fade whose start equals its target completes at once. [EXE 0x5fcfe0]
- `FadeIn` restarts the weight at 0 and fades it to 1. [EXE 0x5fd0b0]
- A paused or manual-time controller does not fade: the pause and manual tests come before the fade step. [EXE 0x5fd7aa, 0x5fd878]
- An end-paused controller fires its end callbacks on the update after it reaches the end, and keeps playing. [EXE 0x5fdc74]
- A controller's scene time scale comes from its root's bound scene (+0x7c), so a nested chore's resource controllers freeze with their chore. [EXE 0x5fcf30]
