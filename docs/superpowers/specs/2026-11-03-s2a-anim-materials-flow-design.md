# S2a (second half): CSPK2, T3MaterialData, the new dialog nodes and S2's data files

Status: approved roadmap row S2a ([roadmap](2026-11-02-s2-roadmap-proposal.md)); this half runs beside the T3Texture v9 / D3DMesh v45 half.
No product question is open: every ruling below follows the fidelity rule and the existing file kinds.

## Scope

1. `CompressedSkeletonPoseKeys2` (CSPK2), S2's compressed skeletal codec: read, decode, convert.
2. `T3MaterialData`, S2's node-compiled material, in props and meshes: read and carry, not render.
3. The dialog nodes S1 lacks, `DlgNodeCancelChoices` and `DlgNodeStoryBoard`, in the flow format.
4. The last `mcsm json s2 --check` failures in the narrative classes, and S2's `.dss`, `.llm` and preload packages.

Out of scope: rendering materials (S2d), playing the new nodes (S2c), `.enl`, `.probe` and `.bgh` (S2h, S2d and S2c own them).

## Rulings

### R1. CSPK2 converts to S1's clip kind

- The output is the same `.glb` clip plus sidecar JSON that `convertAnimationS1` writes, so the chore engine's clip loader takes S2 clips unchanged.
- The decoder lives beside S1's (`packages/telltale/lib/src/assets/cspk_s2.dart`) and gives per-bone, per-channel key lists, because CSPK2 keys translation and rotation of each bone at their own times.
- Each channel becomes its own glTF sampler with its own time accessor; the clip loader already reads samplers per channel.
- Values decode in float32 in the exe's operation order (ranges pre-scaled once, `raw · scaledRange + min`, the Hamilton product in its order), so the converted keys are the exe's keys bit for bit; S1's decoder keeps its double maths and its output.
- The exe holds a channel's first key before its time, which glTF's clamping does; past a channel's last key the exe extrapolates (it never clamps the fraction), and the format doc records how often that can show.
- The translation scaling and mirroring rules of S1 apply unchanged ([animation](../../formats/telltale/visual/animation.md)).

### R2. T3MaterialData is carried as a typed mirror

- The reader is the one T3MaterialData codec, in `packages/telltale/lib/src/meta/codecs_material_s2.dart` (the bit sets are `codecs_assets_s2.dart`'s), so props and meshes that embed it read through the normal MetaStream path.
- Its converted form is a typed JSON mirror (`$type`, members, the compiled data's parameter, texture, transform, pre-shader and pass tables, and raw buffers kept byte for byte), with a decoder back to bytes; the proof is bytes → JSON → bytes equal for every instance in every S2 archive.
- The mirror keeps every field, named where the exe names it, because S2d re-traces the SM5 shaders from these tables (parameter offsets into the constant buffers, texture slots, pass CRCs that select shaders).
- The slicer carries the mirror next to the prop or mesh it came from; nothing renders it yet.

### R3. Two new flow node kinds

- `cancelChoices` carries `cancelGroup` (the int `mCancelGroup`); `storyBoard` carries `storyBoardImage` (a Symbol).
- Both keep the common node fields; `flowToDlogMirror` rebuilds their mirror classes, so the flow stays lossless for S2 as for S1.
- S1 flows don't change: S1 has neither class.
- What S2c must do with them is traced into [docs/formats/s2/dialog.md](../../formats/s2/dialog.md).

### R4. S2's data files are MetaStream classes like the rest

- `.dss` (`DlgSystemSettings`), `.llm` (`LanguageLookupMap`) and the preload packages (`PreloadPackage::RuntimeDataScene` / `RuntimeDataDialog`) get codecs or registry picks in `codecs_s2_data.dart` and `tool/s2_picks.txt`, until `mcsm json s2 --check` round-trips them.
- The chore and scene failures (`KeyframedValue<SoundEventName<2>>::Sample`, `ParticleInverseKinematics`, a `T3LightSceneInternalData` version) are fixed in the same type layer.
- Facts go in `docs/formats/s2/` with tags.

### R5. What turned up while implementing

- The treasure room uses Jesse's three `.bgh` blend graphs, so their tail (a bool and a `KeyframedValue<int>`) is read here too.
- One dialog-tool prop holds a value whose type no source names; as the set's last value its bytes are kept verbatim rather than guessed.
- CancelChoices refuses to run in the runtime until S2c ports its message; StoryBoard runs as Marker, as the exe's update is the same code.

## Checks

- `mcsm json s2 --check`: 0 failures over chore, scene, dlog, landb, prop, dss, llm, preload packages and every class the treasure room uses; every CSPK2 value of every `.anm` decodes.
- `dlogToFlow` and `validateFlow` over all 77 S2 dlogs; S1's 121 flows byte-identical before and after.
- CSPK2 against the exe: posed bones of one body and one face clip from the S2 oracle, or the codec's own invariants with the reason stated; a side-by-side PNG in `data/evidence/s2a2/`.
- T3MaterialData: every instance re-encodes byte-exact through its mirror.
- S1 unchanged: tests, a treehouse and ep101 reslice equal to live, and the corpus gate if the game's packages change.
