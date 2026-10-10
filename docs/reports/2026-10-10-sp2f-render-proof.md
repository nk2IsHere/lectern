# SP2f: render proof (2026-10-10)

The converted treehouse renders in our target engine. `apps/render_proof` is a Flutter 3.47.7 macOS app on flutter_scene 0.24.3. It reads the slice straight from the external drive, so nothing is bundled, and does five things:
- composes every prefab instance of `adv_forestTreehouse.fscene` from its GLB;
- realizes the scene with the PNG textures;
- poses Jesse with a converted clip;
- frames the shot from a Telltale camera agent;
- renders offscreen to a 1920×1080 PNG and exits.

## Result

| | |
|---|---|
| Prefab GLBs composed | 871 |
| Realized graph | 5,493 nodes, 3,303 mesh nodes, 417 skinned |
| `telltale.*` components kept | 397, as ForeignComponents |
| Load (release) | 0.45–0.68 s compose + 0.28–0.45 s realize |
| Whole run, one 1920×1080 frame set | 1.1–2.2 s |
| Jesse pose (`skM1_idle_jesseHoldSword` at 1.0 s) | 84/84 channels + `#root` 2/2 |

**Screenshots** (game-derived, so they stay on the drive):
- `/Volumes/external/mcsm-data/reports/2f/treehouse-jesse.png` — camera `cam_cutsceneChore`: the forest floor by the ladder, with Jesse posed next to Axel, Olivia and Reuben;
- `/Volumes/external/mcsm-data/reports/2f/treehouse-interior.png` — camera `cam_nav_treeHouse`: the treehouse interior.

**What the images confirm about the SP2 pipeline:**
- **Geometry and textures:** meshes, UVs and textures are right, and point sampling gives Minecraft-crisp pixels.
- **Composition:** rig and mesh prefab instances and their visibility overrides apply; unused face and hand variants are hidden.
- **Handedness:** the `.fscene` mirror matches flutter_scene's glTF convention. Banner text ("GABRIEL", "EC") reads correctly, and furniture and characters sit where they should.
- **Animation:** converted animation clips drive converted skins, with joints bound by name.
- **Cameras:** Telltale camera agents work as cameras. They look along local −Z in the `.fscene` frame, which is local +Z in Telltale's frame (`docs/formats/visual.md`).

## How it's built

- **Pure helpers** (14 `flutter test` cases): the command line, path joining and texture-key rebasing, Telltale camera → eye/target/up/FOV, and clip binding rules.
- **GPU code** (proven by the runs above): `load.dart`, `capture.dart`, `main.dart`. It ports the spike's proven workarounds (`research/2026-10-10/REPORT-flutter-scene-2f.md`):
  - compose prefabs with `composeSceneAsync`;
  - import GLBs in memory with `importGlbToSceneDocument` (from `src/`, so flutter_scene is pinned to exactly 0.24.3);
  - rebase `../textures/*.png` keys and serve them through a file `AssetBundle`;
  - re-apply NEAREST sampling;
  - register placeholder codecs for `telltale.*`;
  - put each clip's `#root` animation on the root joint's own player.
- **Error paths, checked against the real slice:**
  - a missing scene, prefab GLB, clip or texture → exit 1, naming the file;
  - an unknown camera or pose agent → exit 1, naming it;
  - a clip that binds no joint → exit 1;
  - a camera without `Field of View` → exit 1;
  - malformed arguments → exit 64.
- **Builds:**
  - run in a copy on the APFS toolchain image (`tool/sync.sh`);
  - the release app is 49 MB;
  - the app never shows a window.

## Final review and fixes

A fresh reviewer ran about 25 release scenarios against the real slice. Its verdict was "ready to merge with fixes", with no Critical findings. One fix pass followed, each fix tested first:
- **Wrong-character poses:** skeletons share joint names, so a wrong character still bound some channels; a Jesse clip on Reuben bound 40/84 and rendered a contorted pig.
  - Each pose is now checked against the manifest: the clip's `skeleton` must be the agent's. The check runs before loading.
  - Every channel must bind.
- **UTF-8:** the `.fscene` is decoded as UTF-8, as the slice writer encodes it. Non-ASCII names had been garbled.
- **Relative paths:** a relative `--slice` is resolved against the working directory instead of being re-rooted at `/`.
- **Corrupt textures:** a texture that exists but doesn't decode now fails the run. Before, the realizer only logged it, then rendered white and exited 0.
- **Argument checks:** these are now usage errors (exit 64):
  - empty flag values;
  - NaN, infinite or negative pose times;
  - a second `--pose` for the same agent, which would blend at half weight.
- **Docs:**
  - the `#root`-wins open check (above, plus `visual.md`);
  - spec ruling R5 for the screenshot location.

There are now 27 helper tests.

**Deferred minors:**
- agent and joint lookup by name only (safe on this slice; latent for skinned attachments);
- the FOV test covers the helper rather than the extraction path;
- `pubspec.lock` isn't committed;
- pubspec nits.

## Executor rulings

- **Screenshots aren't committed.** The spec says "a screenshot is saved to `docs/reports/`", but CLAUDE.md forbids committing anything derived from game files. The renders stay on the drive, and this report names their paths.
- **Flutter** lives in an APFS sparse bundle on the external drive (`/Volumes/mcsm-toolchain`). I recommended this to the user with a stated default and received no objection. It leaves the internal disk untouched and works around exFAT's codesign problem.
- **The window is always hidden:** the app is a command-line renderer. This was proven in spike run 22.
- **`importGlbToSceneDocument`** is imported from flutter_scene's `src/` with an exact version pin. The fully public alternative, pre-cooking `.fsceneb` with the importer CLI, is proven too (spike run 19) if the pin ever hurts.

## Not faithful yet (sub-project 3)

The images use flutter_scene's default image-based lighting and PBR. None of Telltale's look is there:
- the 40 `telltale.light` agents;
- fog;
- lightmaps (`extras.textures.lightmap` in our GLB materials);
- toon outlines;
- tone/LUT.

Also missing:
- **Additive clip layers:** flutter_scene's resolvers are absolute, so `#additive` animations are skipped.
- **Shared textures:** each prefab realizes its own copy (1,252 texture resources for 184 files).
- **Posing other characters:** Axel and Olivia stay in bind pose here because only Jesse was posed. The scene's actual poses come from chores, which is runtime work.

**Open checks:**
- left/right against the original game, which needs a reference frame from the original;
- whether Telltale's `Field of View` is vertical;
- **`#root` vs the pose layer on joint 0.** Both layers drive joint 0's translation and rotation (all 88 two-layer Jesse clips). Here `#root` binds to the root joint's own player, which updates after the character's and resets the joint, so `#root` wins by construction. The engine's actual precedence (root mixer 0x693a10) is untraced (`docs/formats/visual.md`).
