# SP2h: episode-scoped mounting (2026-10-10)

**The problem:** SP1's VFS mounts every episode and resolves each name to the global winner, but the game boots one episode.

The SP3 scenario research found that, for the treehouse slice under an Ep101 boot model, 957 of 2,742 files would come from a different archive, and 561 of those differ.

**What changed:**
- **`telltale`:** `GameVfs.mount(includeUnregistered:)`. An episode boot leaves archives that no descriptor names unmounted.
- **`tools/mcsm`:** `episode_profile.dart` encodes the boot rule (`docs/formats/lua-and-resdesc.md` "Episode boot"):
  - the episode set;
  - its config prop's `SubProject - Resource Sets`, through the prop chain;
  - for male Jesse, `JesseMale` + `JesseMale<n>` + `JesseMaleChores<n>`.
  - Constant sets are always on.
- **`mcsm slice`** infers the episode from the scene: the unique `…<digits>` bootable set that holds it.
  - Menu scenes keep the global mount.
  - `--episode` and `--jesse` (default male) override it.
  - The manifest records `profile` and `converter: 2h`.

**Proof on S1 (gamedata test):**
- The treehouse infers `Minecraft101`.
- The male profile = {Minecraft101, UI, Menu, JesseMale, JesseMale101, JesseMaleChores101}.
- Copy sizes:

  | File | Global winner | Ep101 profile |
  |---|---:|---:|
  | `env_theEnd.dlog` | 60,827 B | 2,194 B |
  | `skM1_jesse.prop` | 1,581 B | 1,319 B |

**Treehouse re-slice (Ep101, male Jesse):**

| | Global mount (before) | Ep101 profile |
|---|---:|---:|
| Converted / failed | 2,750 / 0 | 2,709 / 0 |
| Asset sources | 2,541 | 2,502 |
| Unresolved | 84 | 91 |
| Chores / anims / textures / meshes in the closure | 294 / 699 / 295 / 1,036 | 288 / 690 / 267 / 1,005 |
| Render-proof graph | 5,493 nodes, 3,303 meshes, 417 skinned | 5,462 nodes, 3,273 meshes, 386 skinned |

**What the asset changes are:**
- **Removed (42):** later-episode content that the later copies of props and chores referenced. That's 31 textures, 6 chores and 5 animations, e.g. `skM1_mineCraftGMHoldSwordOpen_swingSwordBigD.chore` and `skM1_action_oliviaPressesButton.anm`.
- **Added (3):** textures that the Ep101 copies reference.

**The new unresolved references:** 10 names that Ep101's own files reference but that only Ep102–108 archives contain. For example:
- Axel's look-at chores, referenced by `skM1_axel.prop`;
- sword chores and an Olivia action anim, referenced by `cs_treeHouse_*` chores; the scenario research lists the sword resources as disabled.

An Ep101 boot can't load these either, so they stay unresolved, as in the game.

**Visible result:** the render proof now shows Olivia and Axel with their Ep101 models (Olivia's braided pigtails and goggles). The global mount had picked later-episode copies. Images: `/Volumes/external/mcsm-data/reports/2f/treehouse-*-ep101.png`.

**Numbers that moved:** the SP2 reports (2d-1, 2d-2, 2e, 2g, 2f) and the SP3 research reports counted the global-mount slice. Their format findings stand, but their per-slice counts are pre-2h. Re-derive any count a plan depends on from the current slice.

## Review fixes

The final review found that patch descriptions join their set through `setName`, and it asked how the engine orders patches. An RE pass on GameApp.exe answered the ordering question (`docs/formats/lua-and-resdesc.md`, "Resource sets in GameApp.exe").

**What changed:**
- **`setName` joins.** Enabling a set brings every description with that `setName`. `PC_P_J101` / `PC_DLOG_J101` join `JesseMale101`, `PC_P_JC101` joins `JesseMaleChores101`, and `PC_103/104/105_Male` / `PC_D102_Male` join `JesseMale`.
- **Naming outside the boot.** Names come from the global mount, and only resolution is restricted to the boot. A reference to a file outside the boot is now `named, but not in this boot` rather than `name not in install`.
- **Exe ordering.** There is one resource set per `setName`, with its priority taken from its first-visited member. Boot sets (game data, constant) are enabled before script sets, and equal priorities keep enable order.
  - So constant `PC_P_M101` beats the male patch `PC_P_J101` at 550 in `<Minecraft101>`, as in the shipped game.
  - The engine's per-launch random visit order (Lua `pairs()`) is fixed to one real launch. A shared set's members are visited highest priority first.

**Treehouse re-slice** (Ep101, male Jesse; with 3a's banks):
- 2,713 converted, 0 failed, 89 unresolved:
  - 23 names not in the install;
  - 10 named, but not in this boot;
  - 56 runtime-side (agents without skeletons, runtime-only agents, no player, no lipsync).
- The ordering fix changes the winner of 2 slice assets, both `PC_P_J101` → `PC_P_M101`:

  | Asset | Size before | Size after | Bytes |
  |---|---:|---:|---|
  | `env_forestTreehouse.dlog` | 110,671 B | 110,671 B | differ |
  | `env_foresttreehouse_english.landb` | 50,821 B (male delivery tags) | 50,817 B | differ |

**Episode-wide (RE analysis, Ep101 male):** 122 files are fixed and differ from the old VFS (100 landb, 17 dlog, 5 chore). 143 files vary per launch in the real game; for all of them, the old pick was one of the possible outcomes.

**Executor rulings:**
- `--jesse` defaults to male, the iconic default voice. The choice is recorded in the manifest.
- A scene held by no episode set (menus) falls back to the global mount with `profile: null` rather than an error.
- The engine's random per-launch set order is fixed to one real launch: registration order, with a shared set's members highest priority first. It matches the per-description model wherever the launch order doesn't decide.
- The shipped shadowing of the male patches by `PC_P_M101` is kept, for fidelity.
