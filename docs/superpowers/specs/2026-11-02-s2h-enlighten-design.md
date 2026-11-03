# S2h: Enlighten real-time GI from Minecraft2.exe

Status: phase 1 (research and design) done 2026-11-02; E1 to E5 done, the duster pass ported and checked against the oracle's dispatches; what the GPU side needs is the renderer's contract (docs/formats/s2/enlighten.md "The renderer's contract"), which E6 builds with S2d (docs/areas/s2.md).
The approved [S2 roadmap](2026-11-02-s2-roadmap-proposal.md) decided to reimplement the solver (row S2h, Q1), so this spec raises no product question (see the end).
Format and traced facts: [docs/formats/s2/enlighten.md](../../formats/s2/enlighten.md).
Tools: [`research/2026-11-02/s2h1/`](../../../research/2026-11-02/s2h1/).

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

Not goals: a precompute (baking new `.enl` data). Without one, geometry edited in a future editor cannot get Enlighten GI; that is a separate project if ever wanted (the editor goal, docs/memory/goals.md).

## Rulings

### R1. Native Rust, run per frame on CPU worker threads, as the exe does

- The exe's solver is CPU code: SSE kernels on its job threads, with denormals flushed.
- The work per frame is large. Rival Town's big system has 10,072 clusters and 146,608 output texels, and the solve is a sparse matrix-vector product over the GESG tables. Every system is solved every frame.
- That is per-frame number crunching outside the Dart heap: **Rust** (docs/memory/decisions.md: native code in Rust).
- Crate and package:
  - The crate is `packages/mcsm_enlighten/native`, built by the package's Dart build hook through `mcsm_cargo`, like the mixer.
  - The Dart side `packages/mcsm_enlighten` holds the API, slice loading and the parity tools.
- Arithmetic:
  - f32, in the exe's operation order where the trace shows it.
  - No FMA contraction; the `libm` crate for any transcendental (docs/memory/decisions.md: portable float).
  - Denormals flushed to zero in software where the kernels need it (FTZ/DAZ is set around the solve, 0x140b17299).
  - **No emulation of approximate SSE instructions** (`rcpps`/`rsqrtps`) or other CPU-specific bit patterns: plain IEEE float maths (division, `sqrt`) is the model (decided 2026-11-02; docs/memory/rules.md, middleware maths).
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

Following D3 of the [SP2 converters](2026-10-10-slice-converters-design.md) (typed-JSON mirror), each scene gets `enlighten/<scene>/`:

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

Each stage is checked against oracle dumps before the next is built (R6). Public Enlighten material stays reference only (docs/memory/decisions.md: prior art as reference).

### R5. Visibility for shadowed lights is a GPU pass in the port too

- The exe shadow-tests the input points against each shadowed light's shadow map on the GPU: `CS_EnlightenMakeDusters_*` with `sBufferDusterData` → `sBufferDusterVisibility`, then reads the result back.
- With the mcsm9 engine's compute, the port runs the exe's program translated (`packages/mcsm_enlighten/shaders/`), on the renderer's own moment shadow maps; the session decides when a light's pass is due and hands each result to the solver three updates after its dispatch, the latency the oracle showed (E2-d below).
- Bit-exactness depends on S2d's shadow maps matching the exe's; on the exe's own maps the translated program flips under 0.3 % of the points (E2-d).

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
| T2 stages | each stage fed the exe's inputs of the same frame: lights + visibility → input lighting (incl. bounce from frame N−1); input lighting of the system and its dependencies → output RGBM; output → bounce | **within tolerance** of the exe's dumps (plain float maths; RGBM outputs within a few 8-bit levels, no structural differences), in `adv_rivalTown` (lit), `adv_beaconTownOutskirts` (zero; and the 10-frame convergence after `light_ENV_D_Key`'s Enlighten Intensity is set to 1) and one probe-set scene (adv_caveWonders) |
| T3 chain | the whole per-frame chain from scene load with our own gather and visibility | outputs within the same tolerance over a dumped sequence (≥ 30 frames) in the T2 scenes and one moving-light scene (a carried torch or adv_underneathTower's lightning) |
| T4 frames | the S2 look with Enlighten (needs S2d) | D1-standard registration against oracle frames, and our Enlighten on/off difference image against the exe's (`RenderEnlighten(false)`), in Rival Town and adv_caveWonders; Outskirts' frames equal with Enlighten on and off, as in the exe |
| T5 cost | the largest scenes' solve on the reference Mac (M2 Pro) | fits the 60 fps target (docs/memory/goals.md) off the UI thread: under 4 ms of worker time per frame |

The roadmap's acceptance row named beaconTownOutskirts "lit as the oracle, including lights changing in play". Its runtime output is zero, so it passes trivially. The real checks move to Rival Town (same episode) and to the scenes with moving lights; Outskirts keeps its sun experiment (T2) as the convergence test.

## Phases

| Phase | Work | Size |
|---|---|---|
| **E1 slice + loader** | slicer writes `enlighten/<scene>/` (R3) and the meshes' `Render Scene Enlighten Data` (one `MeshSceneEnlightenData` per mesh agent), Enlighten UV set per mesh; `mcsm_enlighten` package + Rust crate skeleton, loader, validators, T1 | M |
| **E2 input lighting** | trace and port the gather (0x1401e3280's filter, 0x1401eeff0 light conversion with the falloff table, all SDK light types the 30 scenes use: point, spot, directional), DoDirectInputLighting (0x1401e5d20), directional visibility from `GEVS` (0x140b160b0), the duster GPU pass (R5), dynamic materials and their props, the bounce add (0x1401ef900); dump extensions; T2 input stage | L |
| **E3 solver** | SolveIrradianceTask (0x140b17230 and its four kernels, `GESG` tables, persistent data, FTZ), directional output, RGBM encode, the bounce update (0x140b15970, `GERD`), cross-system dependencies; T2 solve/bounce stages, T3 | XL |
| **E4 probes** | SolveEntireProbeSetTask (0x140b16ee0, `GESH`, L1/L2 choice), the RenderEnlightenProbeSet consumer and how probe-lit meshes and characters use it (`CinRig - Enlighten Intensity/Saturation`); T2 probe stage | L |
| **E5 runtime** | per-frame scheduling on Rust threads, frame alignment with the exe (light toggled at frame k → first capture showing it), `RenderEnlighten` binding, texture upload, T5 | M |
| **E6 look + sweep** | with S2d: shader sampling (`Sampler_sEnlightenMap`, `sEnlightenUVTransform`, `sLightEnvEnlightenIntensity`), T4 in Ep201, then T2/T3 over all 30 scenes as their episodes are sliced | M |

### E1 and E5 as planned and built (2026-11-03)

- **E1-a, the scenes:** the slicer takes every 3D scene of the slice (the main scene, or the episode's scenes) whose boot holds `<scene stem>.enl`, the name the exe builds from the scene handle; the walk never sees `.enl` files, so S1 slices are unchanged.
- **E1-b, the files:** the blobs as shipped plus a manifest of their headers (R3); a blob equal to one already written points to it, which shares the recap copies' visibility blobs (their other blobs differ in stale pointers, so they stay as shipped).
- **E1-c, the bases:** the direction bases of the solve and the probe solve are part of the slice (`enlighten/basis_*.bin`), found in the exe by their shape (four identical copies of each), so neither the runtime nor its tests read the exe and no code names their addresses.
- **E1-d, the meshes:** `Render Scene Enlighten Data` is one value per mesh agent and already travels in the `.fscene`'s `telltale.keys`; the UV set is 4, from the ENL_TEXTURE vertex shaders and checked in the data (`tool/uv_check.dart`).
- **E1-e, loading:** Rust reads the scene's manifest and blobs (serde_json); a slice-loaded scene must solve byte for byte as its `.enl` (`tests/slice_same.rs`).
- **E5-a, scheduling:** the session's render step, after the world is final, runs the update for every drawn scene with Enlighten data; the jobs run on a driver thread with the scene's workers (two by default) while the session goes on, and the next update or a reader waits for them; outputs are double-buffered.
- **E5-b, frame alignment (risk 2):** traced with the oracle: frame k + 1 draws the light change made between k and k + 1 with its own solve, so the look uploads each frame's output for that frame.
- **E5-c, the gather:** as the exe's update, from the agents' properties; the parts of the filter not yet tied to properties are listed in docs/areas/s2.md.
- **E5-d, cost:** the visibility and incident lighting are kept while the lights are unchanged (the exe's light-hash skip); no per-frame buffer is allocated on the Dart side (the light array and output views are made at open).
- **E5-e, bindings:** `RenderEnlighten` stops the update as feature 11's disabled bit does; `RenderEnlightenTexture` and `RenderLightmaps` keep flags no code reads.
- **E5-f, snapshots:** a codec, not a warm-up: the bounce, input lighting and last output of each system are what a frame carries over, so a restore with them continues bit for bit; a warm-up only reconverges near the old values.
- **E5-g, acceptance:** Rival Town's oracle runs replayed in the session (Lua toggles of a directional, a point and a spot light) give the exe's light structs and outputs within one RGBM step for every dumped frame, with the dump's material buffers until the per-material albedo is traced.

### E2, E4 and the duster as built (2026-11-03)

- **E2-a, materials:** the mesh materials' Enlighten values (agent properties under the materials' runtime names, else the materials' own) are resolved at slice time into `materials.json`; the session queues them as the exe's draws do (all three kinds at a mesh's first draw, then what moved) and hands them over at the next update; the SDK's dynamic-material workspace is ported byte for byte; the queue and workspace are in the snapshot.
- **E2-b, the gather:** the record flags, group mask, thresholds and colour order are tied to properties (docs/formats/s2/enlighten.md "Light gather").
- **E2-c, the sweep:** all 30 scenes sliced with `--only=enlighten`; each scene's chain over a light change follows the exe's own code within one RGBM step, and the oracle's dumps where a debug start reaches the scene.
- **E2-d, the duster:** the pass's inputs and output dumped from the oracle with RenderDoc (`research/2026-11-03/s2h4/duster.sh`); our program run on them on Metal (`duster_gpu`) differs in 33 of 12,316 and 8 of 27,592 bits, which light the systems within one RGBM step on 99.4 % or more of texels (`tests/duster_oracle.rs`); the session's bookkeeping (`EnlightenDusters`: arming, the three-update latency, the snapshot) is tested on its own; running it in the frame is S2d's (the contract).
- **E4-a, the probe solve** runs every frame for every probe set, bit-equal to the exe's code; a frame whose inputs equal the last one's bit for bit skips it.
- **E4-b, the consumer:** the probe-lit mesh's draw locates its sample point in the scene's tetrahedral probe mesh (`probe_mesh.bin`) and weights the four corner probes; ported (`probeLocate`, `probeSH`) and bit-equal to the oracle's lookups.
- **T5, cost** (bench, two workers, Mac, measured while other jobs ran): Rival Town 3.5 ms; the heaviest probe scenes (adv_underneathRoad 122,526 probes, adv_underneathCliffs 96,495, adv_underneathRomeoTown, adv_templeHub204) 4–5.4 ms while a light changes every frame (probes 2.9–4.0 ms of it), 1.3 ms with static lights; the exe also solves every probe set every frame on its job threads. Further tuning goes to the later perf runs (docs/areas/s2.md).

Order: E1 → E2 → E3 → E4. E5 can start after E3's first output within tolerance, and E6 waits for S2d's material shaders. Total XL, as in the roadmap.

## Risks and open questions (technical, for the phases)

1. **Approximate SSE instructions** in the kernels: decided 2026-11-02: not emulated; plain float maths, matched within tolerance.
2. **Frame alignment:** whether a frame renders its own solve. Settled in E5 with the oracle's captured renders: it does (docs/formats/s2/enlighten.md "Frame alignment").
3. **Duster visibility exactness** depends on shadow maps matching the exe's (S2d); the program itself was checked on the exe's maps (E2-d).
4. **The four system name Symbols** are not resolved to strings. They need not be: meshes carry the same Symbols.
5. **Probe consumer:** traced in E4 (E4-b below); how the shaders apply the SH is S2d's.
6. **Scene scan:** `scene_lights.py` matches lights to agents by the nearest preceding name, so its counts are approximate. E2 reads the real per-agent property sets.

**Product questions:** none. Fidelity, scope (all 30 scenes, reimplemented) and the offline scope were settled by the roadmap decision. The only change is the acceptance scene, which is technical.
