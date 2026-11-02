# Scene post colour: FX_PostColor and FX Color

**Question.** What do S1's scene post keys (tonemap, filmic curves, RGB curves, levels, vignette, FX Color) do to the final image, and which scenes use them?

**Answer.** `postfx_ref.py` is an independent reference of the post colour written from the disassembly (the CPU side that builds the post parameters and BufferPost, the filmic curve and the feature selection); `census.py` lists the post keys of the Ep101 slice's scene agents.

**Docs.** docs/formats/visual.md "Scene post effects: FX Color and FX_PostColor".

**Files.**
- `postfx_ref.py`: the reference.
- `gen_dart_vectors.py`: writes `packages/mcsm_look/test/support/post_vectors.dart`, the test vectors `mcsm_look`'s post tests compare against at 1e-5.
- `census.py`: the scene-key census (reads the slice under `$MCSM_DATA/converted/s1/slices/ep101/`).

**Run.** From this directory: `python3 postfx_ref.py vectors.json && python3 gen_dart_vectors.py vectors.json <out.dart>`; `python3 -I census.py`.
