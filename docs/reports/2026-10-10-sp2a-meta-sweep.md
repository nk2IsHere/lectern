# SP2a: MetaStream object reader, S1 sweep (2026-10-10)

`mcsm json s1 --glob '*.<ext>' --check` was run over every winning S1 file of the six narrative classes. Each file must parse block-exact **and** re-serialize byte-for-byte to the original.

| Class | Files | Byte-exact | Failures | Time (12 isolates, AOT) |
|---|---:|---:|---:|---:|
| scene | 200 | 200 | 0 | 1.9 s |
| prop | 6,334 | 6,334 | 0 | 1.0 s |
| chore | 17,839 | 17,838 | 1 | 15.5 s |
| dlog | 121 | 121 | 0 | 1.5 s |
| landb | 847 | 847 | 0 | 1.5 s |
| wbox | 84 | 84 | 0 | 0.9 s |
| **Total** | **25,425** | **25,424** | **1** | |

**The remaining failure:** `env_labMesaUnderground_cs_portalNetwork_16.chore` contains an animation value of unknown type `691c7ae3b992f499` (version `69aba9f4`). Neither the type nor the version is in any reference database. It is outside the treehouse slice; the tolerant pipeline records it and continues.

## Fixed during the sweep

- **Type names:**
  - Two PropertySet value-type spellings outside the S1 descriptor closure: `Set<Color,less<Color>>` and `Map<Symbol,Footsteps2::FootstepBank,less<Symbol>>`. The type-name table now includes every spelling in the source database.
  - `List<Handle<Animation>>`, found by brute force over template spellings; used by the two dev-only chorecorder props.
- **Signaling-NaN floats** (uninitialised `WalkBoxes::Edge.mMaxRadius`) were quieted by the float32 → double conversion. Such floats are now kept as raw bits (`MetaF32Bits`).

## Slice export

`/Volumes/external/mcsm-data/converted/s1/json/` holds 54 MB of typed JSON:
- the treehouse scene: 287 agents, prop keys resolved to names;
- 12 props;
- 108 chores;
- the dialog: 289 nodes (89 exchange, 47 start, 47 script, 38 logic, 27 jump, 13 idle, …);
- the English language DB: 256 lines;
- the walkboxes.
