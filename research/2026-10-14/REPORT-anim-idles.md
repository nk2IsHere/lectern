# Animation-valued WalkAnimator base layers: traced and implemented

Characters whose `Walk Animation - Idle` or `- Idle Face` names an `.anm` now play that clip on themselves, the way the exe does. The animals and monsters affected include pigs, chickens, chicks, sheep, squids, zombies, creepers, endermen and the Skeleton. The old warning "… is an animation (…), not played" is gone. All tests pass in mcsm_chore, mcsm_runtime and mcsm_game; mcsm_game is 333/333, including the 4-minute Ep101 episode data test. mcsm_look and mcsm_audio analyze clean.

The patch is at `/Volumes/external/mcsm-data/research/2026-10-14/animidle/animidle.patch`. It was made with `git add -N` for the two new files, `git apply --check` passes on the main tree, and the worktree has been removed. Git config was not changed.

### What the exe does

From `idle_6dd2d0.asm`, `idleface_6dd780.asm`, `eyes_6de120.asm` and `talkplay_6dcf90.asm`, plus PE constants read from GameApp.exe:

- **Setup is shared by both kinds.** Before choosing anim or chore, each handler builds the same controller [EXE]:
  - a new PlaybackController (0x5fcca0)
  - its priority set (0x5fc660)
  - flags `|= 0x40`, which is looping
  - its length set to the AnimOrChore's length (0x5fc260)
  - the random draws, then SetTime (0x5fc7b0)
- **The animation is tried first.** The animation handle sits at AnimOrChore+0. If it resolves (loaded at +0x1c, or loadable through 0x40de10), the anim branch runs (Idle 0x6dd5e6–0x6dd6a3) [EXE]:
  - It gets the **owner's** AnimationManager with 0x61f790 on agent+0x50.
  - It adds the controller with 0x95fae0, flags **−1** (0x6dd68f). Those flags keep the Mover-routing bit 0x2; the forward clip's −3 clears it.
  - It does **not** wrap the clip in a chore and does **not** use the remap (this+0xc0 is passed only to Chore::Play).
  - It names the controller and plays it (0x5fc2a0, 0x5fc2d0).
  - Otherwise the chore branch runs with Chore::Play.
- **Priorities.** The anim path keeps the priority set before the branch; the chore path has it overwritten by Chore::Play's argument:

  | Key | Anim path | Chore path |
  |---|---|---|
  | Idle | −1000 `[0xc2d424]` (0x6dd4ea) | −1000 |
  | Idle Face | **−1001** `[0xc2d428]` in every mode (0x6dd969) | −1000, or −1001 after Ver2 |
  | Eyes | −1000, or `[0xd892e0]` = −548 when `[0xdd5a84]` bit 1 is set (0x6de2b3–0x6de2c7) | −598 / −548 |

- **Ver2.** `WalkAnimatorUsePrioritiesVer2` → 0x6db470 sets `[0xdd5a84] |= 3`, `[0xd892dc]` = −549 and `[0xd892e0]` = −548 [EXE]. The session's existing Ver2 table (−1000 / −1001 / −548) is therefore exactly right for animations too.
- **Talking / Talking Idle** (0x6dcf90) have the same shape: priority 10000, anim first with flags −1 (0x6dd1b8–0x6dd1cc) [EXE, partly read]. These keys are not implemented anywhere in our stack.

### Ep101 data census [LOCAL]

- 83 Idle and 86 Idle Face slots hold animations.
- No Eyes slot holds an animation, and no key holds both an animation and a chore.
- Every clip already exists for the owner's skeleton, so the slicer needed no change.
- The treehouse has 32 such slots: sheep, chicken and squid faces, and creeper idles.
- Only `skM0_idle_witherstormStageBDestroying.anm` has a mover (`absoluteNode`).

### Changes

- **`packages/mcsm_chore/lib/src/engine.dart`**
  - `playClip(..., {mover, owned})`:
    - `mover`: the clip's kind-4 movers go into the agent's mover layer.
    - `owned`: `advance()` steps the controller.
    - A layer now removes itself when its controller stops.
  - New public `clipFor(agent, anm)`.
  - `ClipLayer` gains the `mover` and `owned` fields.
- **`packages/mcsm_runtime/lib/src/runtime.dart`**
  - `startBaseLayer` tries `mhAnim` first and hands it to the new `startBaseClip`. That builds a looping controller with the clip's length at `priority ?? baseLayerAnimPriority(key)` (−1000 / −1001 / −1000), on the owner, with the Mover and engine-advanced, and returns a `ChoreHandle` named after the `.anm`.
  - A missing clip logs "`<agent>: <key> <anm> not in the slice`".
  - New helpers `baseLayerAnim` and `baseLayerFile`.
- **`packages/mcsm_game/lib/src/session.dart`** (`_syncBaseLayer`)
  - The "same value" check now compares the animation or chore file.
  - An animation layer is bound to the owner's scene time scale, as AddAnimation binds an unbound root (0x95fb2b) [EXE prior: REPORT-pause].
  - The idle randomisation applies to animations as well as chores. `AgentGetWalkAnimatorIdleController` works for both.
- **Docs**
  - `docs/formats/narrative.md` ("Animations owned by props"): two new tagged bullets covering the anim branch, priorities, census and draws.
  - `docs/formats/engine-api.md`: the WalkAnimator paragraph now points there.

### Tests (written first)

- **mcsm_chore `engine_test`:** a Mover-linked clip layer routes `absoluteNode`; an owned controller advances, loops, and leaves when killed; a layer without the Mover bit has no mover and is not advanced.
- **mcsm_runtime `base_layer_test`:** clip on the owner at −1000/−1001/−1000 with no warning and the remap ignored; it advances, wraps and poses `root`; kill removes it; an explicit priority (−548) wins; a missing clip warns; `baseLayerFile`.
- **mcsm_game `walk_animator_test`:** with Ver2, the priorities are −1000/−1001/−548; the clip layers are on Runner; the Lua idle controller reports `-1000 2`; scene time scale 0 freezes the layer; the same value keeps it and a chore value replaces it.
- **slicedata:**
  - `mcsm_runtime/test/base_layer_data_test.dart`: every one of Ep101's ≥169 animation slots plays on its owner, including pig and chicken idles and faces, with no warnings.
  - `mcsm_game/test/base_layer_data_test.dart`: `bootDebugScene('Minecraft101','TownFairDestroyed')`, where Chicken01's idle and face clips run at −1000/−1001 with no `.anm` warnings.
  - `d1_data_test` also asserts the treehouse Sheep01/Chicken01/Squid01 faces and the Creeper01 idle.

### Open items, not done

1. **Idle Face and Eyes randomisation is still missing for both kinds.** The exe always gives them a time scale of 0.85 + 0.3·u (`[0xc4ce4c]`, `[0xc4ce50]`) and a start at u·length (0x6dd991–0x6dd9f5, 0x6de341–0x6de3a5). Today only the Idle is randomised. I left it out because it changes how many numbers the shared generator (0xda3f94) draws, which shifts every later random outcome. Now documented in narrative.md.
2. **Talking / Talking Idle** are unimplemented for both kinds.
3. **Per-frame cost.** The treehouse D1 now evaluates 32 more small clip layers each frame. It was not profiled.
4. **Wither Storm mover.** The Wither Storm idle's `absoluteNode` now reaches its Mover, with no blocking frame. That is faithful to flags −1, but it has not been checked in that scene.
