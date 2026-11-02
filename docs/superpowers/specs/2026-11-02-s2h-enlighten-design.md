# S2h: Enlighten real-time GI from Minecraft2.exe — design

> Status 2026-11-02: phase 1 (research and design) done on branch `fix-s2h1` (agent s2h1). The S2 roadmap is approved ([decision-s2-roadmap](../../memory/decision-s2-roadmap.md), row S2h, Q1 "reimplement"), so this spec needs no sign-off; it raises no product question (see the end). Format and traced facts: [docs/formats/enlighten.md](../../formats/enlighten.md). Evidence: `data/evidence/s2h1/`. Tools: `research/2026-11-02/s2h1/`.

## What the exe does (summary of phase 1)

Season 2 compiles Geomerics' **Enlighten 3.05** SDK into Minecraft2.exe and ships its precompute output for 30 scenes as `.enl` files: a Telltale wrapper around five Enlighten object kinds.

**The data, per system:**
- RadSystemCore: `GESG` radiosity precomp and `GERD` resampling data.
- InputWorkspace: input points, called "dusters", grouped in clusters.
- ClusterAlbedo material data.
- PrecomputedVisibility (`GEVS`).
- In 20 files, a probe set (`GESH`).

**Every frame the exe does this:**
1. **Gather lights** on the main thread, in the scene render build (0x1401e3280). It keeps only **Moveable lights with `EnvLight - Enlighten Intensity` above 0** and turns each into an SDK light struct. The colour is intensity × Enlighten intensity × colour^2.2.
2. **Visibility:** shadowed lights get a GPU "duster" visibility pass from their shadow maps. Directional visibility uses the precomputed visibility.
3. **Jobs** on the engine's job threads, for every system:
   - *input lighting*: dynamic materials, then DoDirectInputLighting, then the bounce added back;
   - *solve*: SolveIrradianceTask, then the bounce update.
   - Each probe set also gets a SolveEntireProbeSetTask job.
4. **Output:** the solve writes straight into a two-slice RGBA8 **RGBM (×8)** texture: irradiance in one slice, directional irradiance in the other. Meshes sample it as `Sampler_sEnlightenMap` through a per-mesh `sEnlightenUVTransform` (`MeshSceneEnlightenData`: system Symbol, UV transform, ProbeLit flag).

**What the oracle showed:**
- Every system is solved every frame. The bounce converges over about 5 frames after a light changes.
- Light property changes made from Lua show in the next frame.
- adv_beaconTownOutskirts is the roadmap's first Enlighten scene. Its only gathered light there (the heck-mouth flash, radius 3, at y −51.9) reaches no input point, so **all its outputs are zero**, and `RenderEnlighten(false)` changes nothing.
- adv_caveWondersTunnels gathers no light.
- **adv_rivalTown** (Ep201 Act 2) is lit: its Moveable sun feeds Enlighten, the 392×374 system is 86 % lit, and turning Enlighten off darkens the buildings' bounce-lit faces.
- Across the 30 scenes, the lights that feed Enlighten at run time include carried torches, lightning flashes, golem lights and glows, so the GI really is dynamic.

## Goals

1. For every one of the 30 scenes, reproduce the exe's Enlighten outputs from the shipped data and the game's lights, frame by frame:
   - the irradiance and directional RGBM textures;
   - the probe SH.
2. Hand them to the S2 look (S2d) the way the exe's shaders consume them.
3. Fidelity target: the exe's output bytes, given the same inputs. Frames are judged by the D1 standard (registration against oracle frames, plus Enlighten on/off difference images).

Not goals: a precompute (baking new `.enl` data). Without one, geometry edited in a future editor cannot get Enlighten GI; that is a separate project if ever wanted ([goal-editor](../../memory/goal-editor.md)).

## Rulings

### R1. Native Rust, run per frame on CPU worker threads, as the exe does

- The exe's solver is CPU code: SSE kernels on its job threads, with denormals flushed.
- The work per frame is large. Rival Town's big system has 10,072 clusters and 146,608 output texels, and the solve is a sparse matrix-vector product over the GESG tables. Every system is solved every frame.
- That is per-frame number crunching outside the Dart heap: **Rust** ([decision-native-rust](../../memory/decision-native-rust.md)).
- Crate and package:
  - The crate is `packages/mcsm_enlighten/native`, built by the package's Dart build hook through `mcsm_cargo`, like the mixer.
  - The Dart side `packages/mcsm_enlighten` holds the API, slice loading and the parity tools.
- Arithmetic:
  - f32, in the exe's operation order where the trace shows it.
  - No FMA contraction; the `libm` crate for any transcendental ([decision-portable-float](../../memory/decision-portable-float.md)).
  - Denormals flushed to zero in software where the kernels need it (FTZ/DAZ is set around the solve, 0x140b17299).
  - **No emulation of approximate SSE instructions** (`rcpps`/`rsqrtps`) or other CPU-specific bit patterns: plain IEEE float maths (division, `sqrt`) is the model (user, 2026-11-02, [feedback-middleware-math](../../memory/feedback-middleware-math.md)).
- `unsafe` only at the FFI edge; the solve allocates nothing per frame. Buffers are sized at system load from the exe's Calc*Size functions.

### R2. Data flow: slice → loader → per-frame solve → look

```
slicer (S2a toolchain)                runtime (player)
  .enl ──► enlighten/<scene>/          mcsm_look (Dart): per frame, gather the scene's
           manifest.json ─────────────►  lights as the exe (R4) ──► FFI: lights, material
           sys<n>.{core,iw,caw,vis}.bin   changes, visibility ──► Rust worker thread(s):
           probe<n>.bin                    input lighting → solve → RGBM into the frame's
  .scene ─► fscene telltale components     texture memory → bounce; probe SH
           (Render Scene Enlighten Data:  ◄── outputs (double-buffered, frame-tagged)
            system Symbol, UV transform,  mcsm_look_scene: upload into a 2-layer RGBA8
            ProbeLit) per mesh agent         texture per system; materials sample it with
                                             the mesh's UV transform; SH to probe-lit meshes
```

- **Loader:**
  - Reads each blob as stored and relocates its block records to offsets, as the exe's fix-ups 0x1401f9740 / 0x1401f9590 / 0x1401f9640 do (16-byte-aligned blocks).
  - Runs the exe's validators: magics, versions, sizes, `GetPrecomputedVisibilityDataSize`.
  - It agrees field for field with `enl_reader.py` on all 30 files.
- **Systems** are matched to meshes by the name Symbol (there are only four, by system index) and to each other by GUID: a solve reads the input lighting of the systems it depends on (0x140b18460/0x140b18560).
- **Threading:**
  - The sim isolate owns light state (chores and Lua change light properties).
  - The look already receives every light every frame for direct lighting.
  - Enlighten takes its inputs from that same per-frame light list on the look side and runs on its own Rust thread pool, with the dependency order input jobs → solve jobs → probe jobs.
  - The frame that renders frame N's lights uses frame N's solve, if the trace in E5 confirms the exe does: its solve writes into texture memory mapped in frame N's update. If the exe turns out to lag a frame, we lag the same way.
- **Texture upload:**
  - Per system, 2 × w × h × 4 bytes per frame. Rival Town has 1.2 MB, the largest file (adv_underneathXaraTown, 408×368) 1.2 MB.
  - It goes through flutter_gpu's texture writes (direct writes exist since mcsm7).

### R3. Slice format: the blobs as shipped plus a typed-JSON mirror of what we decoded

Following [D3 of the SP2 converters](../../memory/decision-sp2-converters.md) (typed-JSON mirror), each scene gets `enlighten/<scene>/`:

- `manifest.json`:
  - `EnlightenData` (signature, name);
  - per system: name Symbol, GUID, output width/height, valid pixels, cluster count, input point count, group count K, the block table (type, magic, version, offset, length) and the file names;
  - per probe set: probe count, box, the block table.
- `sys<n>.core.bin`, `sys<n>.iw.bin`, `sys<n>.caw.bin`, `sys<n>.vis.bin`, `probe<n>.bin`: the blobs' bytes unchanged. They are Enlighten's own layout, which the solver reads in place; re-encoding them would only add a step to get wrong.
- The meshes' `Render Scene Enlighten Data` goes into the `.fscene`'s `telltale.*` component of each mesh agent (S2a's scene conversion), not into the manifest. Which mesh UV set Enlighten uses (`Render Lightmap UV Generation`, `mLightmapTexCoordVersion`) is settled in E1.
- The four previouslyOn copies are byte copies of their scene's file. The slicer writes them once per episode slice and points to them, as for other shared files.

Size: 244 MB for all 30 scenes. Ep201's debug menu reaches ten of them, three of which are previouslyOn copies; together they are 81 MB:
- Outskirts;
- caveWonders and caveWondersTunnels;
- seaTempleInterior and seaTempleInteriorCenter;
- rivalTown and rivalTownTreasureRoom;
- the three copies.

### R4. Fidelity of the inputs comes from tracing the exe's own gather, not from guessing Enlighten's API

The SDK's public manuals describe its concepts. The exact Telltale side has to come from the exe:
- which lights, with what colour, falloff table and radius;
- the material defaults and the dynamic-material updates (`Material - Enlighten Albedo/Emissive/Transparency`);
- the 0.9 bounce constant;
- the duster visibility.

Each stage is checked against oracle dumps before the next is built (R6). Public Enlighten material stays reference only ([decision-prior-art-as-reference](../../memory/decision-prior-art-as-reference.md)).

### R5. Visibility for shadowed lights is a GPU pass in the port too

- The exe shadow-tests the input points against each shadowed light's shadow map on the GPU: `CS_EnlightenMakeDusters_*` with `sBufferDusterData` → `sBufferDusterVisibility`, then reads the result back.
- flutter_gpu has no compute shaders. The port draws the input points as a point list into a visibility target, with a fragment program sampling our shadow map, and reads it back.
- The readback latency follows the exe's, traced in E2.
- Bit-exactness here depends on S2d's shadow maps matching the exe's. Until they do, this stage is checked with the exe's visibility bits fed in (R6 T2).

### R6. Acceptance against the oracle

Ground truth comes from the S2 Wine oracle through gdb on the main thread only. Worker-thread breakpoints break gdb's step-over through winedbg: `research/2026-11-02/s2h1/oracle/gdb/irr2.gdb`, `seq.gdb`, `lights.gdb`.

At the start of frame N+1's Enlighten update it dumps, per system:
- frame N's output texture memory;
- the input lighting buffer;
- the bounce buffer;
- the light structs handed to each input job.

Phases E2–E4 extend the dumps:
- the whole bounce and persistent buffers;
- the material buffers;
- the visibility bits;
- the probe SH.

| Test | What | Pass |
|---|---|---|
| T1 load | Rust loader on all 30 `.enl` | every field equals `enl_reader.py`; the exe's validators pass |
| T2 stages | each stage fed the exe's inputs of the same frame: lights + visibility → input lighting (incl. bounce from frame N−1); input lighting of the system and its dependencies → output RGBM; output → bounce | **within tolerance** of the exe's dumps (plain float maths; RGBM outputs within a few 8-bit levels, no structural differences), in `adv_rivalTown` (lit), `adv_beaconTownOutskirts` (zero; and the 10-frame convergence after `light_ENV_D_Key`'s Enlighten Intensity is set to 1, `data/evidence/s2h1/oracle/gdb6`) and one probe-set scene (adv_caveWonders) |
| T3 chain | the whole per-frame chain from scene load with our own gather and visibility | outputs within the same tolerance over a dumped sequence (≥ 30 frames) in the T2 scenes and one moving-light scene (a carried torch or adv_underneathTower's lightning) |
| T4 frames | the S2 look with Enlighten (needs S2d) | D1-standard registration against oracle frames, and our Enlighten on/off difference image against the exe's (`RenderEnlighten(false)`, e.g. `s2/frames/s6/sbs_rivaltown_on_off_diff.png`), in Rival Town and adv_caveWonders; Outskirts' frames equal with Enlighten on and off, as in the exe |
| T5 cost | the largest scenes' solve on the M2 Pro | fits the 60 fps target ([goal-60fps](../../memory/goal-60fps.md)) off the UI thread: under 4 ms of worker time per frame |

The roadmap's acceptance row named beaconTownOutskirts "lit as the oracle, including lights changing in play". Its runtime output is zero, so it passes trivially. The real checks move to Rival Town (same episode) and to the scenes with moving lights; Outskirts keeps its sun experiment (T2) as the convergence test.

## Phases

| Phase | Work | Size |
|---|---|---|
| **E1 slice + loader** | slicer writes `enlighten/<scene>/` (R3) and the meshes' `Render Scene Enlighten Data` (S2 PropertySet type `DCArray<MeshSceneEnlightenData>`), Enlighten UV set per mesh; `mcsm_enlighten` package + Rust crate skeleton, loader, validators, T1 | M |
| **E2 input lighting** | trace and port the gather (0x1401e3280's filter, 0x1401eeff0 light conversion with the falloff table, all SDK light types the 30 scenes use: point, spot, directional), DoDirectInputLighting (0x1401e5d20), directional visibility from `GEVS` (0x140b160b0), the duster GPU pass (R5), dynamic materials and their props, the bounce add (0x1401ef900); dump extensions; T2 input stage | L |
| **E3 solver** | SolveIrradianceTask (0x140b17230 and its four kernels, `GESG` tables, persistent data, FTZ), directional output, RGBM encode, the bounce update (0x140b15970, `GERD`), cross-system dependencies; T2 solve/bounce stages, T3 | XL |
| **E4 probes** | SolveEntireProbeSetTask (0x140b16ee0, `GESH`, L1/L2 choice), the RenderEnlightenProbeSet consumer and how probe-lit meshes and characters use it (`CinRig - Enlighten Intensity/Saturation`); T2 probe stage | L |
| **E5 runtime** | per-frame scheduling on Rust threads, frame alignment with the exe (light toggled at frame k → first capture showing it), `RenderEnlighten` binding, texture upload, T5 | M |
| **E6 look + sweep** | with S2d: shader sampling (`Sampler_sEnlightenMap`, `sEnlightenUVTransform`, `sLightEnvEnlightenIntensity`), T4 in Ep201, then T2/T3 over all 30 scenes as their episodes are sliced | M |

Order: E1 → E2 → E3 → E4. E5 can start after E3's first output within tolerance, and E6 waits for S2d's material shaders. Total XL, as in the roadmap.

## Risks and open questions (technical, for the phases)

1. **Approximate SSE instructions** in the kernels: settled by the user (2026-11-02) — not emulated; plain float maths, matched within tolerance ([feedback-middleware-math](../../memory/feedback-middleware-math.md)).
2. **Frame alignment:** whether a frame renders its own solve. The update maps the texture for the same frame's jobs, but the render thread's wait on the jobs is not traced (E5).
3. **Duster visibility exactness** depends on shadow maps matching the exe's (S2d). Until then T3 uses fed-in visibility for shadowed lights.
4. **The four system name Symbols** are not resolved to strings. They need not be: meshes carry the same Symbols.
5. **Probe consumer:** who reads the probe SH, at which order, and how characters (Jesse has Enlighten data with ProbeLit) are lit by it (E4).
6. **Scene scan:** `scene_lights.py` matches lights to agents by the nearest preceding name, so its counts are approximate. E2 reads the real per-agent property sets.

**Product questions:** none. Fidelity, scope (all 30 scenes, reimplemented) and the offline scope were settled by the roadmap decision. The only change is the acceptance scene, which is technical.
