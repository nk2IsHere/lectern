# S2 data files and class versions

This file covers S2's dialog system settings (`.dss`), language lookup map (`.llm`) and preload packages, and the S2 class versions the generated registry gets wrong or lacks.
The shared serialization rules and the version-CRC rule are in [archives](../telltale/archives.md); the dialog classes in [dlg](../telltale/dlg.md).

## Class versions [LOCAL]

- With the fixes below, every S2 chore, scene, dlog, landb, wbox, imap, skl, sprite, estore, epage, amap, tmap, bgm, overlay, soundeventbankmap, `.dss`, `.llm` and preload package round-trips byte for byte. [LOCAL mcsm json s2 --check]
- `KeyframedValue<SoundEventName<2>>::Sample` is 0x32f33b4c in both files that hold it (`env_prisonMaze_cs_Enter_1`, `env_prisonMaze_cs_welcomeToPrison_1`); TelltaleToolKit lists the same four members (mTime, mbInterpolateToNextKey, mTangentMode, mValue) under 0x8065bd53, and the MSV6 rule over them gives 0x32f33b4c. [LOCAL]
- `adv_prisonMaze.scene` alone holds older layouts of the light-baking classes, beside the 64 other scenes' current ones: [LOCAL]
  - `T3LightSceneInternalData` 0xbebf07b5 and `T3LightEnvInternalData` 0x576a0041 have four `mEntryForQuality` entries instead of three; the MSV6 rule reproduces both CRCs;
  - `T3LightSceneInternalData::LightmapPage` 0x98ae366a is `{Handle<T3Texture> mhTextureAtlas; Flags mFlags}` (the rule reproduces the CRC; TelltaleToolKit lists it empty);
  - `MeshSceneLightmapData::Entry` 0x20cc7f9f is `{Symbol mMeshName; u32; i32 mLightQuality; Vector2 mTextureScale; Vector2 mTextureOffset; u32 mTexturePage}`, 36 bytes, read from the bytes alone: the extra word is 0 in every entry, no member name found reproduces the CRC, and the reader calls it `mUnknown`.
- The reader keeps such layouts by version CRC and picks the one the file's class table names; a value read with an older layout writes back with it.
- `ParticleInverseKinematics` (one embedded chore resource, `env_underneathXaraTown_return_amb_runAway_1`) stores no bytes: its base `InverseKinematicsBase` has no members and no version (0xffffffff), and reading it as zero bytes makes the file round-trip. [LOCAL]
- `TRange<unsignedint>` is stored inline (8 bytes, not blocked): the MSV6 rule gives `LanguageLookupMap::DlgIDSet`'s 0xb7c552f2 only with the range unblocked. [LOCAL]
- `BitSetBase<N>` (preload resource keys, material requirements) is N u32 words; see [materials](materials.md).

## `.dss` (`DlgSystemSettings`) [LOCAL]

- One file per season, `dialog_system_settings.dss`, with two `DlgObjectPropsMap`s: `mPropsMapUser` (30 groups) and `mPropsMapProduction` (5).
- A `DlgObjectPropsMap` has no members of its own: u32 n, then n × `GroupDefinition{UID::Owner (blocked i32); i32 mGroupCat; i32 mVer; Handle<PropertySet> mhProps}`.
  The same layout reads S1's file. [LOCAL]
- `mGroupCat` names a dialog class and `mhProps` the property-schema prop its objects carry (`module_dlgProps_<class>.prop`), all at `mVer` 2.
- The user groups: 1 Choices, 2 Conditional, 3 Chore, 4 Exchange, 5 Exit, 6 Idle, 7 Jump, 8 Logic, 9 Script, 10 Sequence, 11 Start, 12 Text, 13 Wait, 14 Notes, 15 CancelChoices, 16 Parallel, 17 Marker, 18 StoryBoard, 19 stats; 100 Choice, 101 PreChoice, 102 PostChoice, 103 Element, 104 Case, 106 PElement; 1000 Folder and all, 1001 all nodes, 1002 all children and the choice presentation.
- The production groups: 4 exchange nodes, 11 OutputIndex, 1000 (an unnamed prop), 1001 all nodes, 1003 ScriptOutput.
- `module_dlgProps_production_exchangeNodes.prop` holds the tool flags "Chore Out Of Date" and "Recently Updated" (bool) and one value of a type no source names (CRC64 0xcebce1154ecbacf0, 4 zero bytes): no registry type, exe string or container of either hashes to it. [LOCAL]
  The value is the set's last, so the reader keeps its bytes verbatim (see [scene](../telltale/scene.md) "PropertySet").
- What the exe does with the file is not traced; the groups match the object-property schemas the dialog tool attaches per node class. [INF]

## `.llm` (`LanguageLookupMap`) [LOCAL]

- One file per season, `LanguageLookup.llm`: a `DCArray<DlgIDSet>`, each `{TRange<unsignedint> mIDRange; Set<unsigned int> mAdditionalIDs; Handle<Dlg> mhDlg}`.
- S2's holds 29 sets, each a block of language-resource ids owned by one dlog (the first: 0x1705d001–0x1705dfff, `boot.dlog`); `mAdditionalIDs` is empty in every set.
- The exe has the classes (`LanguageLookupMap`, `DlgIDSet` RTTI); that it maps a line id to the dlog that owns it is inferred from the data. [INF]

## Preload packages (`.preloadpackagerts`, `.preloadpackagertd`) [LOCAL]

- Each scene has `<scene>.scene.preloadpackagerts` and `<scene>.scene_lowend.preloadpackagerts` (331 in all); each dlog `<dlog>.dlog.preloadpackagertd` and its `_lowend` copy (165).
  The treasure room's scene pair is byte-identical; its dlog pair differs.
- `.preloadpackagerts` is `PreloadPackage::RuntimeDataScene{DCArray<ResourceKey> mResources}`; `ResourceKey{Symbol mResourceName; u64 mMetaClassDescriptionCrc; BitSetBase<1> mRenderQualities}`.
- The 331 scene packages list 158,189 keys (at most 3,707): by class D3DMesh 63,889, T3Texture 34,449, PropertySet 33,581, Chore 9,380, Animation 9,028, Skeleton 1,933, ParticleProperties 1,540, ParticleSprite 1,472.
- `mRenderQualities` is 0xffffffff (every quality) on 145,549 keys; the rest name single qualities or pairs (0, 1, 2, 12, 16).
- `.preloadpackagertd` is `RuntimeDataDialog{DCArray<DlgObjIdAndResourceVector> mDialogResourceVectors; DCArray<DlgObjIdAndStartNodeOffset> mStartNodeOffsets}`.
  - A resource vector is a node id with `DialogResourceInfo{ResourceKey; ResourceSeenTimes{f32 mfEarliest; f32 mfLatest; Set<Symbol> mAdditionalScenes}}`: when in the node's run each resource is first and last needed, in seconds.
  - A start-node offset is `{DlgObjID mID; StartNodeOffset{DlgObjID mStartNodeChain; f32 fStartTimeSeconds; f32 mfMinDurationToPreload}}`.
  - The 165 dialog packages hold 7,382 vectors and 23,458 start-node offsets; no resource lists additional scenes.
  - The packages of the game folder's `s2` overlay without the `_lowend` copies list 404,315 resources: clips 124,553, chores 109,301, meshes 63,764, property sets 36,691, textures 20,340 and sounds 12,707.
    A mesh's or texture's earliest time is 3–4 s into its node at the median and 88–92 s at p90. A start-node offset's `mfMinDurationToPreload` is 0 at the median, 13.2 s at p90 and at most 240 s. [LOCAL game folder s2/json/preloadpackagertd]
- The exe's strings and RTTI tie them to scene and dialog preloading (`PreloadSceneAsQueuedAction`, `PreloadDialogAsQueuedAction`, "%s Low End Preload Packs", "%s Preloading Scene %s with %s"), and S2's Lua calls `ScenePreload`, `DlgPreload`, `PreloadAsync` and `ResourceEnableLowQualityPreload`; how the runtime schedules from them is not traced. [INF]

## `.bgh` (`BlendGraph`) [LOCAL]

- S2 ships three, Jesse's free-walk start, loop and stop graphs (`skM1_jesse_freewalk_{start,loop,stop}_1d.bgh`), all `mVersion` 6, one dimension and one geometry dimension; the treasure room's closure lists them.
- After the members comes a bool and, when it is true, a `KeyframedValue<int>`; the class table lists `KeyframedValue<int>`, its interfaces and its sample class for it, and all three files round-trip byte for byte read that way.
- In all three the keys run over the graph's parameter (−π to π for the start graph, step mode 1) and their values are entry indices, so they map a parameter value to the entry it selects. [INF]
- The loop graph's `mMinVal` and `mMaxVal` hold uninitialised bytes (UTF-16 "raft"), kept as they are.

## `.bgm` (`BlendGraphManager`) [LOCAL]

- S2 ships one, `skM1_jesse_walk.bgm` (`mVersion` 34), which Player.prop names as "Locomotion Blend Graph Manager": mfTransitionTime 0.1, the idle `skM1_loco_jesseWalkStandA.anm`, the three free-walk graphs above, no algorithmic head turn, manual steering 100–700°/s, lean 50–100 %/s, walk and run speed scales 1.333 and 1.8.
- It round-trips byte for byte; how the exe plays it is in [walk-animator](walk-animator.md).

## Not read yet [LOCAL]

- `.probe` (`LightProbeData`, 18 files): `mTetrahedralMeshData` is not read; S1's 73 probes also leave trailing bytes for the meta reader, which is why S1 probes go through their own reader (`LightProbeData`).
