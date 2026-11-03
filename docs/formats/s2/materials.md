# S2 materials: T3MaterialData

S2 replaces S1's material properties with node-compiled materials: every material carries a `T3MaterialData` whose compiled tables tell the renderer which shader passes exist and where each parameter lives in the constant buffers.
This file covers where the class is stored, its wire layout and our typed mirror of it; how a pass's CRC picks its shader programs, and the parameter buffers the tables fill, are in [shaders](shaders.md).

## Where it is stored [LOCAL material_sweep]

- `T3MaterialData` is always the value of a PropertySet entry whose value type is `T3MaterialData` (typeCrc `e2ba743e952f9338`, versionCrc 0x36c9001f).
- Material props (the `material_*` bases and the per-mesh `*_M.prop` materials, 289 winners, 523 copies) hold one each; meshes hold one per material, inside the property sets the mesh embeds.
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

## The mirror (`mcsm.material/1`) [LOCAL material_sweep]

- Our converted form is a typed JSON mirror: `{format: "mcsm.material/1", material: <object>}`.
- An object is `{$type, <member>: value, …, $extra?}` with the exe's member names; Symbols are `{$sym, name?}`, handles `{$handle, file?}`, u64 values `{$u64}`, NaN floats `{$f32bits}`, raw bytes (the pre-shader buffer) `{$base64}`, and the compiled slots `$extra.compiled: [{slot, data}]`.
- The code is `packages/telltale/lib/src/assets/material_s2.dart` (`materialToJson`, `materialFromJson`, `encodeMaterial`); the reader is the codec in `packages/telltale/lib/src/meta/codecs_material_s2.dart` (the bit sets: `codecs_assets_s2.dart`).
- All 49,280 instances re-encode byte for byte from their mirror (bytes → mirror → JSON text → mirror → bytes), and all 289 props that carry one round-trip through `mcsm json s2 --check`.
