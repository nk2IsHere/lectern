# Light probes and the camera Light Composer

**Question.** How does GameApp.exe sample a scene's light probes, and what does the Light Composer script do to the camera light rig each frame?

**Answer.** `probe/probe.py` decodes S1's `.probe` files (LightProbeData, MSV5) and ports the exe's tetrahedral sampler and the LightEnv part of the BufferLights fill.
`composer/composer_ref.py` is a frame-stepped reference model of LightComposerCommon.lua, LightComposerCamera.lua and CameraCutDetector.lua, hand-decompiled and checked against the engine calls they use.

**Docs.** docs/formats/visual.md (LightProbeData, LightEnv, the Light Composer).

**Files.**
- `probe/probe.py`: decoder and sampler; `packages/mcsm_look/lib/src/probes.dart` ports `tet_weights` and `sample`, `packages/mcsm_look/test/probes_data_test.dart` uses its outputs as goldens, and the telltale/mcsm test fixtures follow its layout.
- `composer/composer_ref.py`, `composer/sym.py` (CRC-64 symbol helper).

**Run.** `python3 -I probe/probe.py` as its header says; `python3 -I composer/composer_ref.py [<slice>/json/scene/<scene>.scene.json]`.
