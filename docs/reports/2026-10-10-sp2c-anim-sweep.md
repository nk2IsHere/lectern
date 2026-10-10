# SP2c: S1 animation conversion sweep (2026-10-10)

S1 animations (`.anm`, Animation v4) become glTF clips that animate a skeleton's joint nodes. The clips follow the engine's own bone-transform rule, traced in `GameApp.exe` (`research/2026-10-10/REPORT-anim-translation.md`; `docs/formats/visual.md` "Animation → bone transforms"). The output went to `/Volumes/external/mcsm-data/converted/s1/animations/` (off-repo; game-derived).

## Results

| Check | Files | Result | Time |
|---|---:|---|---:|
| `mcsm json s1 --glob '*.anm' --check` (byte-exact round-trip) | 26,083 | 0 failed. Before the `CompressedSkeletonPoseKeys` codec: 10,783 failed | 14.2 s |
| `mcsm convert --glob '*.anm' --skeleton skM1_jesse.skl`, every S1 animation against one rig (decode + self-validation; scratch output, deleted) | 26,083 | 26,083 converted, 0 failed | 51.8 s |
| Khronos glTF-Validator, uncapped, over those 26,083 clips | 26,083 | **0 errors, 0 warnings**. Infos: `NODE_EMPTY` only (leaf joints) | 7.4 s |
| `mcsm convert --glob '*jesse*.anm' --skeleton skM1_jesse.skl` (kept) | 2,653 | 2,653 converted, 0 failed; Khronos 0 errors, 0 warnings; 757 MB | 8.7 s |

**Layers in the full sweep:**

| Layer | Clips |
|---|---:|
| `<name>` (pose) | 23,627 |
| `#root` | 4,494 |
| `#additive` | 684 |
| `#root+additive` | 495 |

- No same-layer conflicts.
- One clip has a non-homogeneous (kind-3) value on a Jesse bone.
- There are no STEP samplers: no root track has every key non-interpolating.
- 11,363 clips list bones outside Jesse's rig in `extras.unboundBones`, which is expected when one skeleton is used for everything.
- 1,772 clips have no channel on Jesse at all: other rigs, or non-skeletal values only.

## Pose sanity (`packages/mcsm_convert/test/anim_gamedata_test.dart`)

Ten `skM1_jesse_*` clips were converted and evaluated at every key time, with joint world positions built down the hierarchy. Each clip counts once (the median over its frames):
- **Lowest joint y** (feet): median **−0.0015**, so the feet are on the floor. The research measured −0.001.
- **Lowest-to-highest joint span:** median **1.737**. Upright clips span 1.39–1.92, with the top joints at the eyes, about 1.79. A crouched cart-lowering clip spans 1.19 and a spider-struggle clip 0.93.
- **With the bone scale S undone:** a span of **11.33**, so the test does see the rule.

## Executor rulings (plan 2c)

- **Root values get their own layer** (`#root`). A root value (kind 9) drives joint 0, and the pose usually animates joint 0 too, with identical keys in most files. The order of the engine's root mixer (0x693a10) against the pose update wasn't traced. Keeping them apart loses nothing and never double-applies. Cost if wrong: the harness picks the precedence once it's traced.
- **Additive layers stay in stored (bone-normalised) space.** They compose with the base pose before the bone scale (`T' = T + Q·Ta`, `Q' = Q ⊗ Qa`), which can't be pre-baked into local space. The clip carries `boneScale` and `boneRotationAdjust` per joint. Cost: the harness implements the composition (the rule is in visual.md).
- **SPV spline tangent modes (3/4) → LINEAR.** Keys are 30 fps samples, so the difference is small. Recorded as an open item. Cost: slight interpolation differences between keys.
- **Mirroring isn't baked.** It's a playback-controller flag at runtime; the rule is in visual.md.
- **Kind-3 non-homogeneous values** apply as `A ⊙ Ts` on the named bone (one clip in the Jesse sweep). Whether the engine ever applies them depends on the order values are added.
- **The CLI's unknown `--skeleton`** is a `UsageException` (exit 64), asserted as the exception in-process.
- **The pose-sanity metric counts each clip once.** Pooled per-frame, two long crouching or struggling clips dragged the median span to 1.19. Per-clip, the upright clips sit at 1.4–1.9.

## Not covered

- **Binding each animation to the character that plays it.** That needs chore → agent → prop `module_skeleton`, which plan 2d does. Until then, clips are converted against an explicit `--skeleton`.
- **S2** (`CompressedSkeletonPoseKeys2`, Animation v5).
- **Runtime blending, weights and mixer priorities.** Those belong to the harness (sub-project 4).
