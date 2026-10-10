---
name: status-sp2f
description: SP2f (render proof) is done — apps/render_proof renders the converted treehouse from disk in flutter_scene (Jesse posed, Telltale camera) to a PNG; how to build/run it and what isn't faithful yet
type: project
---

As of 2026-10-10 on branch `sp2-converters`, `apps/render_proof` (Flutter 3.47.7, flutter_scene pinned to 0.24.3) renders a converted slice offscreen to a PNG:
- **Input:** it loads the slice straight from the external drive and composes all 871 prefab GLBs, giving 5,493 nodes, 3,303 meshes and 417 skinned.
- **Camera:** a Telltale camera agent frames the shot. Cameras look along local −Z in the `.fscene` frame.
- **Poses:** characters are posed with converted clips (`--pose=Agent:clip.glb:seconds`).
- **Runs:** about 2 s end to end, with the window hidden.

The renders confirm meshes, textures, skins, clips, prefab overrides and the handedness mirror. The screenshots are on the drive at `/Volumes/external/mcsm-data/reports/2f/` and are never committed, because they're game-derived. Report: `docs/reports/2026-10-10-sp2f-render-proof.md`.

**Why:** this is the D7 render proof that closes sub-project 2: the converted formats render in the target engine.

**How to apply:**
- **Build and test** only in the synced copy on the APFS image, using `apps/render_proof/tool/sync.sh` and then `flutter build macos --release`. The internal disk is full, and exFAT breaks codesign. **Run** it with `tool/render.sh`.
- **flutter_scene workarounds** the runtime (sub-projects 3 and 4) will need too:
  - compose prefabs yourself;
  - rebase texture keys;
  - re-apply NEAREST sampling;
  - register `telltale.*` placeholder codecs;
  - put `#root` clips on the root joint's player.
- **Not faithful yet:** Telltale lighting, fog, lightmaps, outlines and LUT; additive clip layers; texture sharing; chore-driven poses.
- **Open checks:**
  - left/right against the original game;
  - whether the FOV is vertical;
  - joint 0. Binding `#root` to the root joint's own player makes `#root` win on joint 0 by construction, while the engine's precedence is untraced. Don't adopt that pattern in the runtime as settled fidelity.
- **Poses are checked against the manifest:** the clip's skeleton must equal the agent's, and every channel must bind.

Related: [[status-sp2d2]], [[target-engine-flutter-scene]], [[storage-external-drive]].
