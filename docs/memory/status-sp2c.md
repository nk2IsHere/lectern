---
name: status-sp2c
description: SP2c (S1 animations → glTF clips) is done — engine bone-transform rule traced and applied; all 26,083 .anm round-trip and convert; what the clips contain and what's left
type: project
---

As of 2026-10-10 on branch `sp2-converters`, every S1 `.anm` round-trips byte-exactly (the `CompressedSkeletonPoseKeys` codec) and converts to a glTF clip. `mcsm convert --skeleton <skl> --glob '*.anm'` writes `animations/<stem>.glb` + `.json`. The pieces:
- `telltale`: `AnimationS1`, `decodeCspkS1`;
- `mcsm_convert`: `convertAnimationS1`, `BoneAdjust`.

Jesse's 2,653 clips are in `/Volumes/external/mcsm-data/converted/s1/animations`. The uncapped Khronos validator gives 0 errors and 0 warnings across all 26,083 clips. Report: `docs/reports/2026-10-10-sp2c-anim-sweep.md`.

**Why:** these are the D4 clips (glTF animations) that the 2d slice driver binds to characters and the harness plays.

**How to apply:**
- The bone rule: local T = R·(S·Ts), S = |localPos| (1 if zero), R from `mAnimTranslationScale`; Q replaces the rest rotation. It lives in `BoneAdjust`; don't re-derive it. Evidence: `research/2026-10-10/REPORT-anim-translation.md`.
- Clip layers: `<name>` (pose, local space), `#additive` (stored space; compose per visual.md with `extras.boneScale`/`boneRotationAdjust`), `#root`, `#root+additive`. The root-vs-pose precedence on joint 0 is untraced.
- Clips depend on their skeleton. 2d must convert each animation against the skeleton of the agent that plays it (chore → agent → prop `module_skeleton`).
- Joint nodes share naming with mesh skins via `jointName`.

Related: [[status-sp2b]], [[decision-sp2-converters]].
