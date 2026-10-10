---
name: status-sp2b
description: SP2b (S1 textures → PNG, meshes → glb, skeletons → JSON) is done — every S1 visual file converts and validates; what it provides and what's left
type: project
---

As of 2026-10-10 on branch `sp2-converters`, `packages/mcsm_convert` converts all 6,185 S1 textures, 20,131 meshes and 314 skeletons with 0 failures. It contains:
- own PNG encoder, BC1/BC3 decoders, glTF builder, GLB writer and structural validator;
- `convertTexture`;
- `convertMeshS1` (skinned when given a `SkeletonInfo`).

`mcsm convert <install> --glob …` writes to `/Volumes/external/mcsm-data/converted/s1/{textures,meshes,skeletons}`, and validates every GLB before writing it. Validation:
- our validator passes all GLBs;
- the uncapped Khronos validator gives 0 errors and 0 warnings on **all 20,131** GLBs.

Report: `docs/reports/2026-10-10-sp2b-visual-sweep.md`.

**Why:** these are the D1 assets (glTF + PNG) that the 2d `.fscene` export and the 2f render proof consume.

**How to apply:**
- The bulk `convert` writes meshes **unskinned**. The skeleton comes from the prop's `module_skeleton`, so the 2d slice driver must re-convert character meshes with their skeleton.
- glTF deviations are recorded in mesh extras:
  - `uvSets`: UV sets are renumbered contiguously;
  - `repairedZeroNormals`, `repairedZeroTangents`.
- Source slots with no glTF semantic travel as `_SLOT<n>`.
- Khronos is a dev-time check only. Run `research/2026-10-10/gltfval/validate-all.sh <dir>` (after `npm install` there) over the **whole** output after any glTF change. Never cap `maxIssues`: infos crowd out errors.

Related: [[status-sp2a]], [[decision-sp2-converters]].
