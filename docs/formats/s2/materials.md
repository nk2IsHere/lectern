# S2 materials: T3MaterialData

S2 replaces S1's material properties with node-compiled materials: every material carries a `T3MaterialData` whose compiled tables tell the renderer which shader passes exist and where each parameter lives in the constant buffers.
This file covers where the class is stored, its wire layout and our typed mirror of it; how a pass's CRC picks its shader programs, and the parameter buffers the tables fill, are in [shaders](shaders.md).

## Where it is stored [LOCAL material_sweep]

- `T3MaterialData` is always the value of a PropertySet entry whose value type is `T3MaterialData` (typeCrc `e2ba743e952f9338`, versionCrc 0x36c9001f).
- Material props (the `material_*` bases and the per-mesh `*_M.prop` materials, 289 winners, 523 copies) hold one each; meshes hold one per material, inside the property sets the mesh embeds.
- A mesh's material handles name either a material it embeds or a material prop (a character's `<character>_<material>_M.prop`); one mesh can hold both: Ep203's `skM1_nurm_head` and `skM1_petra201_head` embed a glowing skin and name the face's skin prop, which the exe draws (Nurm's face in the MushRoom's `use_petrack_2`, `$MCSM_DATA/evidence/ep203/sbs/nurm_face_exe_main_fix_crop.png`). [LOCAL skM1_nurm_head.d3dmesh] [ORACLE2 ep203 Prison MushRoom]
- Over every copy in every S2 archive: 21,934 files list the class (21,411 meshes, 523 props), and they hold 49,280 instances (48,757 in meshes, 523 in props).
- No other file kind lists the class.

## T3MaterialData [EXE2 0x1402dcd40, 0x1402fe510, 0x14067e160] [LOCAL]

- The class description sits at 0x141107038, built by 0x1402dcd40 with an object size of 0x490 (0x1402dcdbf); its members and operations are registered by 0x1402fe510.
- The members are serialized first, by the default member serializer 0x1401133e0: `Symbol mMaterialName, Symbol mRuntimePropertiesName, Symbol mLegacyRenderTextureProperty, Symbol mLegacyBlendModeRuntimeProperty, DCArray<T3MaterialRuntimeProperty{Symbol mName, Symbol mRuntimeName}> mRuntimeProperties, Flags mFlags, i32 mVersion`.
- Its SerializeAsync operation (0x4a, 0x14067e160) then adds the compiled data: `u32 n; n × {u32 slot; T3MaterialCompiledData}`.
- On write the exe always stores n = 2, slots 0 and 1; on read it puts each slot's data at object offset 0x88 + slot × 0x200, so the object holds two compiled slots.
- Each slot is serialized by 0x14067f1c0, which uses the class's own SerializeAsync if it has one and the default member serializer otherwise.
- The compiled data is not wrapped in a block of its own; its members are blocked as usual.

### T3MaterialCompiledData [EXE2 0x14067f3f0] [LOCAL]

- Its description (0x14113e9a0, object size 0x200) registers no serialize operation, so it is exactly its members (versionCrc 0x74a0e1ce).
- The members, in order: `DCArray<T3MaterialParameter> mParameters, DCArray<T3MaterialTexture> mTextures, DCArray<T3MaterialTransform2D> mTransforms, DCArray<T3MaterialNestedMaterial> mNestedMaterials, DCArray<T3MaterialPreShader> mPreShaders, DCArray<T3MaterialStaticParameter> mStaticParameters, DCArray<T3MaterialTextureParam> mTextureParams, DCArray<T3MaterialPassData> mPasses, BitSetBase<1> mMaterialBlendModes, BitSetBase<1> mMaterialPasses, BitSetBase<2> mMaterialChannels, BitSetBase<2> mShaderInputs, BitSetBase<1> mOptionalPropertyTypes, BinaryBuffer mPreShaderBuffer, Flags mFlags, u32 mParameterBufferScalarSize[0], u32 mParameterBufferScalarSize[1], u32 mPreShaderParameterBufferScalarSize`.
- `T3MaterialParameter` is `Symbol mName; i32 mPropertyType; i32 mValueType; u32 mFlags; i32 mScalarOffset; i32 mPreShaderScalarOffset; i32 mNestedMaterialIndex` (32 bytes).
- `T3MaterialPassData` is `i32 mPassType; i32 mBlendMode; u64 mMaterialCrc`.
- `T3MaterialTexture`, `T3MaterialTransform2D`, `T3MaterialPreShader` and `T3MaterialStaticParameter` follow the season-2 member lists of TelltaleToolKit's version database, and every instance round-trips with them. [SRC TelltaleToolKit versiondb]

### Bit sets [EXE2 0x1400aa310, 0x1400aa330] [LOCAL]

- `BitSetBase<N>` is N u32 words: the serializer of `BitSetBase<1>` (0x1400aa310) writes one word, that of `BitSetBase<2>` (0x1400aa330) two.
- As a member it is blocked like any class, so `BitSetBase<1>` takes 8 bytes with its block size.
- The same rule reads `PreloadPackage::ResourceKey.mRenderQualities`, a `BitSetBase<1>`.

### Binary buffers [EXE2 0x140391120] [LOCAL]

- `BinaryBuffer` is `i32 mDataSize` followed by that many raw bytes (serializer 0x140391120).

## What the data holds [LOCAL material_sweep]

- `mVersion` is 2 in all 49,280 instances; `mFlags` is 5 in 47,490, 7 in 1,718 and 1 in 72.
- 49,245 instances carry slots 0 and 1.
- 35 instances carry three slots (0, 1, 2): the copies of `obj_logoMinecraftSM201.d3dmesh` and `obj_logoMinecraftSMJapan201.d3dmesh` in `MC2_pc_French201_compressed`, `MC2_pc_German201_compressed` and `MC2_pc_Japanese201`–`205_compressed`.
  Those copies are an older mesh build (D3DMesh versionCrc 0x9de722c0, against 0x45238eef in the episode archives).
- The exe's object has room for two slots, so whether it can load those copies is open. [INF]
- No instance has nested materials or texture parameters; `T3MaterialNestedMaterial` and `T3MaterialTextureParam` have no member list in the registry and need none.
- Every slot has passes, 98,595 slots in all; the pass types are 0, 1, 2, 3, 5, 6, 7, 8, 9, 10, 11 and 12, with 0, 1 and 12 in every slot.
- In the sampled meshes and props, slot 1's pass list is slot 0's without pass type 3, and both slots have the same parameters and buffer sizes; what selects a slot at run time is open. [INF]
- Pass type 3 is the line G-buffer pass (effect 14, SceneGBufferLines), so slot 1 is the material without NPR lines; the pass types' effects are in [shaders](shaders.md) "How a material picks its programs". [LOCAL]
- The pre-shader buffer is non-empty in 97,953 of the 98,595 slots.

## Pre-shaders [EXE2 0x1407b9240, 0x1409406e0]

Pre-shaders are small CPU programs that turn a material's inputs into parameter-buffer values before the material is drawn.
The port is `packages/mcsm_look/lib/src/render/materials/preshader.dart` (`runPreShaders`).

### When and how they run [EXE2 0x1407b9240, 0x14035ea10]

- A mesh's draw (0x14035ea10) updates each of its material instances (0x420 bytes each) through 0x1407b9240.
- The update runs the pre-shaders only while the instance's dirty bit 0x2000 (at +0x41c) is set; setting an input sets it, and the run clears it and sets 0x4000.
- One run clears a state of 0x404 bytes once: a stack of 64 entries of four floats and a u32 count.
  The state also holds a pointer to the instance's pre-shader input floats (+0x3d8), one per `mPreShaderScalarOffset`.
- Then each `T3MaterialPreShader` runs in order, as `{i32 mValueType, u32 mFlags, i32 mPreShaderOffset, i32 mScalarParameterOffset}` (16 bytes).
- Each program starts at `mPreShaderBuffer` + `mPreShaderOffset`, with its four-float result cleared first.
- The stack and count are not reset between programs, so a program may read what an earlier one left. [INF]
- After each program, when `mScalarParameterOffset` ≥ 0, the result's first n floats are copied to a parameter buffer at that scalar offset.
  - n is 1, 2, 3, 4 and 4 for value types 0–4 (the table 0x1410e6d28 filled by 0x1401cd380).
  - The buffer is parameter buffer 0 (+0x3b8) when flag bit 1 is set, else buffer 1 (+0x3c8).
- The interpreter 0x1409406e0 takes `(float4* result, state*, const float* time, const u8* code)`.
- `time` points to a copy of the mesh's `Render Material Time` (render object +0x2e0, its handler 0x140361a10), the same value BufferObject's sObjectMaterialTime carries; it is 0 until a chore or script sets the key. [EXE2 0x1403605aa, 0x140361a10, 0x14035ea10]

### The byte code [EXE2 0x1409406e0, 0x1409420c0, 0x140942330, 0x140942460, 0x1409425a0]

- A program is a run of one-byte opcodes, some followed by operand bytes.
  It has no branches.
- 0x01, 0x35 and anything above 0x3b end the program.
  At the end the top entry is popped into the result; an empty stack leaves the result cleared.
- Below, t is the top entry, s the second, u the third and f the fourth.
  "Pops two" writes into s's slot, "three" into u's and "four" into f's.
- Constants are little-endian float32; an input index is one byte into the input floats.
- Entries are copied as bits, so a move keeps any NaN as it is.

| Op | Operands | Effect |
|---|---|---|
| 00 | | nothing |
| 02 / 03 / 04 / 05 | 1–4 floats | push (c, c, c, c) / (c0, c1, 0, 0) / (c0, c1, c2, 0) / (c0, c1, c2, c3) |
| 06 / 07 / 08 / 09 | index i | push (in[i] ×4) / (in[i], in[i+1], 0, 0) / (in[i..i+2], 0) / in[i..i+3] |
| 23 | | push (*time ×4) |
| 0a | | t = −t (sign bit flipped) |
| 0b / 0c | | t = 1 − t / t × 2 |
| 0d | | t = sqrt(\|t\|) |
| 0e | | saturate: v = t ≥ 0 ? t : 0 (NaN gives 0), then 1 if v − 1 ≥ 0 |
| 0f | | t = splat((y × 0.59 + x × 0.3) + z × 0.11) |
| 10 | | t = splat(sqrt(((x·x + y·y) + z·z) + w·w)) |
| 11 / 12 / 13 | | `sinf` / `cosf` / `tanf` per component |
| 24 / 25 / 26 | | `asinf` / `acosf` / `atanf` per component |
| 27 | | \|t\| (sign bit cleared) |
| 28 / 29 | | floor / ceiling via a truncating conversion; NaNs, values outside the int range and integral values (−0 too) are kept |
| 2a | | `modff`'s fraction per component |
| 2b | | t / length: d = ((y·y + x·x) + z·z) + w·w, r = 1 / sqrt(d), each component times r |
| 2c | | 1 / t |
| 2d | | 1 / sqrt(max(t, 1e-6)), where t − 1e-6 ≥ 0 keeps t (NaN gives 1e-6) |
| 1d | 4 selector bytes | rearrange t: per component, 1–4 picks x–w of the old t, 5 is 0, 6 is 1, 0 stops, above 6 keeps |
| 1e / 1f / 20 / 21 | | splat t's x / y / z / w |
| 22 | bytes a, b | (x, y) through in[a..a+3] and in[b..b+1]: ((y·in[a+2] + x·in[a]) + in[b], (y·in[a+3] + x·in[a+1]) + in[b+1], 0, 0) |
| 14 / 15 / 16 / 17 | | pops two: t + s / t − s / t × s / t ÷ s |
| 18 | | pops two: per component, t > 0 ? `powf`(t, s) : 0 (NaN gives 0) |
| 19 | | pops two: splat(((ty·sy + tx·sx) + tz·sz) + tw·sw) |
| 1a | | pops two: (sz·ty − tz·sy, sx·tz − tx·sz, tx·sy − sx·ty, 0) |
| 1c | | pops two: (tx·sx, sx·ty, tz, 0) |
| 2e | | pops two: t − (s × 2) × d, with d = ((tx·sx + ty·sy) + tz·sz) + tw·sw |
| 2f / 30 | | pops two: per component, t − s ≥ 0 ? s : t / t − s ≥ 0 ? t : s (NaN gives t / s) |
| 31 | | pops two: `atan2f`(t, s) per component |
| 32 | | pops two: (sx, tx, 0, 0) |
| 1b | | pops three: (s − t) × u + t per component |
| 33 | | pops three: (ux, sx, tx, 0) |
| 34 | | pops four: (fx, ux, sx, tx) |
| 36 / 37 | | pops four: tx = sx or unordered ? u : f / ? f : u |
| 38 / 39 | | pops four: tx ≥ sx / tx > sx ? f : u (NaN gives u) |
| 3a / 3b | | pops four: sx ≥ tx / sx > tx ? f : u (NaN gives u) |

- Every step is one SSE single-precision instruction, in the order written above, with no fused multiply-add.
- The order of each sum and product is the exe's, and so is which operand is the destination.
  That decides which NaN comes out when both operands are NaN, since SSE returns the destination's.
  - 14 and 16 take t as destination for x and s for y, z and w.
  - 2b takes r as destination for x and z, and the component for y and w.
- 0e, 2d, 2f, 30 and 18 compare with `comiss`, where unordered fails ≥ and >.
  36 and 37 use `ucomiss` and `jne`/`je`, so unordered counts as equal.
- In the treasure room's 39 programs the time opcode 0x23 appears 11 times. [LOCAL]

### Checked [LOCAL preshader_emu]

- `research/2026-11-03/s2r/preshader_emu.py` runs the exe's interpreter in unicorn and writes cases for `packages/mcsm_look/test/s2/preshader_test.dart`.
- The cases cover all 39 programs of `adv_orderHallTreasureRoom201`'s materials, each with 6 input sets, which use 27 opcodes.
  They also cover 2,000 random materials that use every opcode.
- The meshes' glTF extras carry the pre-shader buffers by size only; their 13 program shapes are all among the materials'.
- The UCRT calls are answered by the harness and replayed in the test, so the check covers the interpreter's own steps and argument order.
- Every result matches bit for bit, except NaN against NaN.
  Unicorn's softfloat returns the NaN with the larger significand (then the positive one) where two meet, while SSE hardware returns the destination's (Intel SDM vol. 1, 4.8.3.5).
  The port follows the hardware.

## Parameter values [EXE2 0x1407b7dc0, 0x1407bb7b0, 0x1407b9240]

How each parameter of a compiled slot gets its value; the port is `packages/mcsm_look/lib/src/render/materials/t3_material.dart` (`materialBuffers`).

### Where the values come from [EXE2 0x1407b7dc0, 0x14067e480, 0x1401449c0]

- When a material instance is set up (0x1407b7dc0), every parameter with a name whose `mScalarOffset` or `mPreShaderScalarOffset` is ≥ 0 gets a property callback (vtable 0x140d27b20) holding its index.
- The key is the parameter's `mName`; when the material's `mRuntimeProperties` has an entry for that name (0x14067e480), the callback watches the entry's `mRuntimeName` on the mesh agent's properties instead.
- Otherwise it watches `mName` on the material's own property set: the set the mesh embeds for the material, then its parents (the `material_*.prop` chain).
- The same pattern serves the instance's own keys: `Material - Blend Mode`, `Material - Double Sided`, `Material - Light Rim Enable`, `Material - Shadow Cast Enable`, `Material - Shadow Receive Enable`, `Material - Visible`, `Material - Light Group Key`, the Enlighten albedo, emissive and transparency keys, the line keys, and `Material - Outline Color` when the slot has an outline parameter.
- Textures get a callback per `T3MaterialTexture` (vtable 0x140d27ba0) the same way; a texture binds as `sMaterialInput<mTextureIndex>`.

### Empty texture inputs [EXE2 0x1407b9240, 0x1407b9cb0, 0x1408ebf30, 0x1408ec3f0, 0x1408ec2b0, 0x140198750] [ORACLE2 tables dump]

- The instance update (0x1407b9240) puts each of its 16 texture inputs into the instance's parameter set only when the input resolves to a texture (0x1407b9cb0: a shader override first, then the handle the material's key holds). An empty handle (`{"$handle": "0000000000000000"}`) resolves to none and leaves `sMaterialInput<n>` out.
- At the draw, 0x1408ebf30 binds the draw's parameter groups (0x1408ec3f0, which skips a texture parameter with no texture) and then gives every parameter the program reads and still lacks its default (0x1408ec2b0).
- A texture parameter's default is a kind in its record (`+0x20` of the 0x28-byte records at 0x14111aa20): 1 the static white texture, 2 the static black texture, 3 the default lightmap, 4 the default bone matrices, 5 the static black 3D texture, 6 the static black cube map, 0 none.
- `Sampler_sMaterialInput0` to `15` (ids 89–104) all have kind 2, as do `Sampler_sDiffuseMap`, `Sampler_sAlphaMeshLinearDepth`, the post inputs and the particle maps; `Sampler_sEnvironmentMap` has 6, `Sampler_sLightMap0` 3, `Sampler_sBoneMatrices` 4, `Sampler_sStaticShadowVolume` 5 and `Sampler_sEnvLightShadowMap` 1.
- The static black texture is `ttcache:static_black_texture.d3dtx`, made at start-up (0x140198750) with the colour (0, 0, 0, 0); the white one has (1, 1, 1, 1).
- An empty material input therefore samples (0, 0, 0, 0), whatever the input's texture types. An input that the program reads but the material does not list samples the same. Ep203's MushRoom free build shows it: the blocks Build.lua makes draw `obj_blockDirtA`, whose material leaves inputs 0, 1 and 4 empty. Their Mesh program `6d31eeed94d31b31` reads input 4. The scene's own blocks draw `obj_blockDirtA201`, whose material sets those inputs to `color_000.d3dtx`. [LOCAL ep203 obj_blockDirtA.d3dmesh]
- The port binds one transparent black texel, wrapped, for such an input (`materialInputDefault` in `packages/mcsm_look/lib/src/render/builder/mesh_resources.dart`).
- The trace and the decoded parameter records are in `$MCSM_DATA/evidence/mat-default-texture/`.

### Runtime properties [EXE2 0x140363ea0, 0x14067e680, 0x14067e480, 0x140140cf0, 0x1401411b0] [ORACLE2 ep201 Treasure Room Intro]

- A material instance's names follow its mesh and material: `mMaterialName` is `material_<mesh>_<material>` (its embedded prop is that name with `.prop`), `mRuntimePropertiesName` is `material_<mesh>_<material>_runtime.prop`, and each `T3MaterialRuntimeProperty` maps a parameter's `mName` (`Material - Diffuse Texture`) to the `mRuntimeName` `material_<mesh>_<material> - Diffuse Texture`. [LOCAL: the CRC-64 symbols of skM1_jesse201_body's material]
- `mRuntimeProperties` is kept sorted by `mName`; the lookup is a binary search. [EXE2 0x14067e480]
- When a mesh render object sets up its materials (0x140363ea0, from 0x1403646e0), it collects a handle to each instance's `mRuntimePropertiesName` set (the symbol at T3MaterialData +8), and those of its nested materials, recursively (0x14067e680).
  - Sets it held before but no longer wants are removed from the agent's properties (0x1401411b0).
  - Each new one is added to the agent's properties as a parent (0x140140cf0, which refuses a parent that would make a loop).
  - The current ones are kept on the render object (+0x210), so a change of meshes adds and drops only the difference.
- The agent therefore inherits every runtime key of its meshes' materials: `AgentHasProperty` finds them, and `AgentSetProperty` writes an override on the agent, which the instance's watch of `mRuntimeName` on the agent's properties sees (above). PlayerChoice_SetAllTextures sets the skin, hair and clothes `Diffuse Texture` keys this way; the exe's Jesse has the pauldron keys, set to his clothes texture with choice 7. [ORACLE2 ep201 Treasure Room Intro]
- A material instance also takes its base materials' runtime names: the disclaimer card's `ui_fill` instance lists only its textures, and its `Material - Diffuse Color` (white in `material_ui_base.prop`) draws from the agent's `9d4f05873645f17a` (black), the name `material_ui_base`'s own `mRuntimeProperties` gives it. [ORACLE2 ep201 new game, the disclaimer card: eid 4426's BufferMaterialBase] [INF how the exe joins them]
  A material a mesh names by its prop takes them the same way: Ep204's recap whitens the Admin's change of rig (`AdminTransition`, whose meshes name `material_fx_adminTransitionSkin.prop` and its hair, clothes and eyes siblings, with no runtime names of their own) through `material_fx_adminTransition.prop`'s runtime name `1b07e61e8a1be71c` for its brightness (`2a2544fc43ef4221`), which `fx_adminTransition.chore` keys on the agent; the exe's BufferMaterialMain holds 0.9344 there at cs_notAsTheySeem_1 2.783 s, the prop's own value 0. [ORACLE2 ep204 Previously On, cs_notAsTheySeem_1 2.783 s: eid 2980] [LOCAL material_fx_adminTransition*.prop, fx_adminTransition.chore]
- What fills the `_runtime.prop` set is not traced: no such file ships [LOCAL catalog]. The port puts each runtime key at the parameter's value in the material's chain [INF]: without a value the key would be missing and the draw would lose the material's own value.
- The port: `mcsm_game`'s `MaterialRuntimeProps`, at agent setup in S2 sessions, from the manifest's mesh list, or for an agent made at run time (AgentCreate, which has none) from its properties' `D3D Mesh` and `D3D Mesh List`; a later mesh change is not followed yet.
- An agent made at run time has the keys too: the menus' legend button (`ui_legendButton.prop`, Menu_Add) has `material_ui_base - Move Mesh`, which LegendButton.lua's Resize sets to minus half the button's width so the frame mesh centres on its icon and label, as the exe draws it. [ORACLE2 ep201 BeaconTown free walk, the pause menu's Settings] [LOCAL LegendButton.lua]

### Legacy blend modes [ORACLE2 ep201 recap, cs_Enter_16 16.03 s] [LOCAL obj_skydomeStars]

- A legacy material (its prop's parent `module_legacy_material.prop`) names a key in `mLegacyBlendModeRuntimeProperty`, and the mesh agent's value of that key is its blend mode: the sky's `obj_skydomeStars` sets it (`2806db239fa7a80b`, a `BlendMode`) to 5 in every scene that has it, and the exe draws the stars One + One over the dome and leaves them out of the G-buffer pass, though their material compiled only blend mode 0 programs. Without it the stars draw opaque and black over the sky. [INF the fallback to `Material - Blend Mode` when the agent has no value]
- A slice's material record carries the key as `legacyBlend`.

### Blend classes [EXE2 0x1403689e0, 0x1401cd8d0, 0x14012fb10, 0x1407b9368, 0x1403621f0, 0x140362250] [LOCAL every Ep201 material]

- A material instance takes its passes from one blend class: per mesh batch (default and shadow) and pass type up to 10, the pass of the material's compiled data whose `mBlendMode` is the class of the instance's blend mode, and none when that class has no pass of the type (no fallback to another class); a type-5 pass also needs the instance's `Material - Shadow Cast Enable`. The render object's pass bits are the union over its meshes' batches.
- The class of blend mode m: 0 for −1, 0 and 5–7 (default, normal, add, multiply, inverse multiply), 1 for 3, 4 and 11–14 (the alpha-tested modes), 2 for 1, 8 and 9 (the alpha blends), 3 for 2 and 10 (the alpha blends with an alpha test). So the stars' and the Soluna's legacy key of 5 takes class 0.
- The instance's blend mode is its own (the legacy key's value on the agent), else the material's `Material - Blend Mode`; while the render object is forced to alpha its alpha form takes over when the material compiled that form's class: −1 and 0 to 1, 3 to 2, 4 to 10, 5 to 8, others unchanged.
- Forced to alpha: `Render Constant Alpha` set (≥ 0) and its product with a second factor (1 by default) in [0, 1). [INF the second factor's key]
- `mMaterialBlendModes` (the compiled classes) equals the union of the passes' classes in all 28,014 compiled slots of Ep201's meshes and props.
- Ep201's alpha-blended legacy and UI materials compile all four classes, and classes 2 and 3 have no type-5 (shadow) pass: BeaconTown's cracking block (`fx_blockBreak`, mode 1) and the clay struggle's in-world prompts (`ui_quicktimeEvent_struggleMashProgressFill`, `…Pointer`) cast no shadow ([lighting](lighting.md) "The key light's cascades").

### Legacy textures [ORACLE2 ep201 new game, the recap's town fair at night] [LOCAL obj_skydomeSoluna]

- A legacy material's `mLegacyRenderTextureProperty` is the symbol of its texture's stem: `obj_skydomeSoluna`'s is `obj_skydomeSunA` (`fc86dbd2bcd049cc`).
- Its `Material - Diffuse Texture` has the runtime name `<that stem> - Texture` (`obj_skydomeSunA - Texture`, `95a7775b9168855f`), S1's texture key, so the mesh agent's value of that key is the texture it draws, read per agent like any runtime key.
- Scenes set it on their own agents: the recap's `obj_skydomeSoluna` to `obj_skydomeSunA.d3dtx`, the treasure room's and BeaconTown alley's to `obj_skydomeMoonA.d3dtx`.
- Chores key it too: `env_orderHallTreasureRoom_intro_cs_Enter_16`, which the recap plays, keys the recap's Soluna to the sun at 22.25 s and to the moon at 24.24 s, and the exe draws the moon over the town fair at night from then on.
  In the exe the recap's agent answers `AgentGetProperty(…, "obj_skydomeSunA - Texture")` with the sun until that key and with the moon after it, while the hidden treasure room's agent keeps its own value; setting the treasure room's agent to the sun leaves the recap's moon. [ORACLE2 ep201 new game: `research/2026-11-09/soluna/soluna-probe.txt`]
- `PropertyGetKeyPropertySet` on either agent's properties answers the shared `material_obj_skydomeSoluna_obj_skydomeSunA_runtime.prop`, which holds the sun, whatever value the agent reads. [ORACLE2 same run]
- A chore's handle reaches the agent as the file name alone, a Lua write as a handle with its file; the renderer takes either.

### The conversion [EXE2 0x1407bb7b0, 0x1401cd380, 0x1401738a0]

- The callback hands the property's floats to 0x1407bb7b0, which takes n of them: 1, 2, 3, 4 and 4 for value types 0–4.
- Each is multiplied by 1, or by log2 10 (3.321928, 0x40549a78) when `mPropertyType` is 2 (`Material - Specular Power`: the shader raises 2 to it).
- With flag bit 0 the first min(n, 3) results are raised to 2.2 (`powf`, 0x400ccccd); the gate 0x1401738a0 is always true at the shipped render level.
- The results go to parameter buffer 0 (Base) when flag bit 1 is set, else buffer 1 (Main), at `mScalarOffset`, and to the pre-shader inputs at `mPreShaderScalarOffset`; a changed input sets dirty bit 0x2000.
- Buffer ids 27 and 28 (BufferMaterialBase, BufferMaterialMain) are uploaded with `mParameterBufferScalarSize[0]` and `[1]` scalars. [EXE2 0x1407b9240]

### Renderer-filled parameters [EXE2 0x1407b7dc0, 0x1407b9240, 0x14035ea10]

- At load the instance keeps, per property type 0–29, the index of the slot's parameter of that type (slot offset 0x1fc + 4 × type) and a bit set of the types present (+0x64).
- Type 1 is `Material - Glow Intensity`, 2 `Material - Specular Power`, 7–21 and 24–29 the line keys (`Material - Crease Angle`, `Material - Minimum Line Width`, `Material - Generate Smooth`, `Material - Horizon Fade`, …); these read their keys like any parameter.
- Type 3 (unnamed in the data) is the outline colour: at each draw it takes the mesh's `Toon Outline Color` when its `Override Toon Outline Color` is set, else the material's `Material - Outline Color`.
- Types 22 and 23 take two and three floats from the mesh's line fields at each draw, and type 6 a texture's float at +0x1ac; no treasure-room material has them, and their sources are not traced.

### UV transforms [EXE2 0x1407b7dc0, 0x1401cd880, 0x1401cdd70, 0x14052d8e0]

- A `T3MaterialTransform2D` reads thirteen keys named `<mParameterPrefix> <part>`: the symbol is the prefix's CRC-64 carried on over a space and the part (0x1401cd880), for the parts Move U, Move V, Scale U, Scale V, Scale Origin U, Scale Origin V, Shear U, Shear V, Shear Origin U, Shear Origin V, Rotate Origin U, Rotate Origin V, Rotate (the table 0x1410e8588, filled by 0x1401cd0a0). [LOCAL: the keys of the treasure room's props match]
- The parts start at zero; once a key has a value the update (0x1407b9240, dirty bit 0x10000; the transform's own step 0x1407bb400) rebuilds the transform; until then the slot keeps what it held.
- 0x14052d8e0 composes, as row-vector float32 4×4 products in this order: translate(−scale origin) · scale(U, V, 1) · translate(scale origin) · shear (row 1 col 0 = Shear U, row 0 col 1 = Shear V, translation −(Shear U · Shear Origin V), −(Shear V · Shear Origin U)) · translate(−rotate origin) · rotation about z (a quaternion from `sinf`/`cosf` of Rotate × π/180 × 0.5, normalised by 0x1400408d0 in float32 with a 1e-20 floor, its matrix by 0x14032a650) · translate(rotate origin); the move is added to the translation row, then an identity product.
- The six results (m00, m01, m10, m11, m30, m31) go to `mScalarOffset0` (four) and `mScalarOffset1` (two) of the transform's buffer (flag bit 1 as for parameters), and to its pre-shader offsets when ≥ 0.

### Checked [LOCAL draw_check] [ORACLE2 ep201 Treasure Room Intro]

- `packages/mcsm_game/tool/draw_check.dart` rebuilds both buffers for every mesh draw of the oracle's frame dump that binds them (56 BufferMaterialBase, 44 BufferMaterialMain) from a headless session at the dump's chore time.
- Every Main buffer matches bit for bit, pre-shader results included; Base matches except scalar 3 of the banners whose material inherits `material_environment_foliage.prop`: the exe holds 0 where the prop's Vector2 key 633554e9ee5fc2bf gives (1, 1) to the vec2 at Base[2–3]. Why is open.

## The mirror (`mcsm.material/1`) [LOCAL material_sweep]

- Our converted form is a typed JSON mirror: `{format: "mcsm.material/1", material: <object>}`.
- An object is `{$type, <member>: value, …, $extra?}` with the exe's member names; Symbols are `{$sym, name?}`, handles `{$handle, file?}`, u64 values `{$u64}`, NaN floats `{$f32bits}`, raw bytes (the pre-shader buffer) `{$base64}`, and the compiled slots `$extra.compiled: [{slot, data}]`.
- The code is `packages/telltale/lib/src/assets/t3_material_data.dart` (`materialToJson`, `materialFromJson`, `encodeMaterial`); the reader is the codec in `packages/telltale/lib/src/meta/codecs_t3_material.dart` (the bit sets: `codecs_t3_assets.dart`).
- All 49,280 instances re-encode byte for byte from their mirror (bytes → mirror → JSON text → mirror → bytes), and all 289 props that carry one round-trip through `mcsm json s2 --check`.

## In a slice [LOCAL material_record.dart]

- A slice stores each material as a record of named values (`materialRecord`), under the `MCSM_telltale_material` extension of the glTF material whose T3MeshMaterial handle matches it, in the mesh's `.glb`; a material prop, or a mesh with no `.glb`, gets a materials-only `materials/<file>.gltf`.
- A record: `name`, `runtime` (parameter key → the agent key that overrides it), `flags`, and per compiled slot `parameters` (`key`, `property`, `value` type, `flags`, `row`, pre-shader `input`), `textures` (`key`, `file`, `input` index, `property`, `types`), `transforms` (`prefix`, `flags`, `rows`, `inputs`), `preShaders` (`value`, `flags`, `at`, `row`) with `preShaderCode` (the byte code, base64), `passes` (`pass`, `blend`, `crc`), `channels`, `shaderInputs`, `flags`, `rows` (Base and Main sizes) and `inputs`.
- Keys and CRCs are 16 hex digits.
- Generated shaders compute what pre-shaders write; the byte code stays for the rows a define reads directly and for translated programs.
