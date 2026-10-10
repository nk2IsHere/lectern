# SP2h — Episode-Scoped Mounting Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** `mcsm slice` mounts exactly the resource sets the game enables when it boots the scene's episode, so every slice file is the copy that episode really loads. Today the VFS mounts every episode and takes the global winner: 957 of the treehouse slice's 2,742 files come from the wrong archive, and 561 of them differ.

**Architecture:**
- **`telltale`:** `GameVfs.mount` gains `includeUnregistered`. In an episode boot, archives that no descriptor registers are never mounted.
- **`tools/mcsm`:** `episode_profile.dart` encodes the MCSM boot rule:
  - the constant sets are always on;
  - plus the episode's bootable set;
  - plus its config prop's `SubProject - Resource Sets` (through the prop chain);
  - plus the sticky localization sets `PlayerChoice.lua` enables for male Jesse (`JesseMale`, `JesseMale<ep>`, `JesseMaleChores<ep>`). Female Jesse is the base data.
- **`mcsm slice`** gains `--episode` and `--jesse`, records the profile in the manifest, and the treehouse is re-sliced.

**Spec:** `docs/superpowers/specs/2026-10-10-sp3-runtime-proposal.md` D0.1.
- Evidence: `research/2026-10-10/sp3/REPORT-scenario.md` (open question 1).
- Scripts read for this plan, decompiled off-repo:
  - `SubProject.lua`: `SubProject_Boot` and `SubProject_Switch` enable `{project} ∪ "SubProject - Resource Sets"` and reset;
  - `PlayerChoice.lua`: choices > 3 enable `JesseMale` + `JesseMale<ep>` + `JesseMaleChores<ep>`;
  - `Project.lua`: platform sets come from `resourceSets.prop` "Platforms", which has no PC entry;
  - `Episode.prop`: `SubProject - Resource Sets` = `["UI","Menu"]`.

## Global Constraints

- The constant sets always stay on: the `PC_*` patch sets into `<Boot>/<Menu>/<UI>/<Project>/<JesseMale>`, Project, Shaders, Engine Lua and DebugMenu. The search-order walk already handles logical locations.
- Never enabled in an episode boot:
  - other episodes' bootable sets;
  - `Boot` (not in the switch list);
  - language sets (English is the base data);
  - the old localization-mode male patches `PC_103/104/105_Male` and `PC_D102_Male`, which no final script enables.
- Other episodes' voice sets are also off; only `JesseMale<ep>` / `JesseMaleChores<ep>` match.
- Without `--episode`, `slice` infers the episode: the unique bootable `Minecraft1xx`-style set (`SubProject` episode set) that contains the scene file. Zero or several matches is a usage error that asks for `--episode`.
- `--jesse` defaults to `male`, the iconic default voice; the choice is recorded.
- Other commands (`ls`, `cat`, `json`, `catalog`, `convert`) keep the global mount.

## Review Focus

1. **A scene present in several episodes:** inference refuses and names the candidate sets, rather than picking one silently.
2. **A config prop without `SubProject - Resource Sets`:** the profile is just {episode} + sticky sets; it doesn't fail.
3. **An unknown set name** in `--episode`, the config list, or the sticky sets: a usage error naming it, not a silent no-op.
4. **Unregistered archives** (S1: `MCSM_pc_JesseMale107_dlog`, `MCSM_pc_JesseMale108_dlog`, `MCSM_pc_DebugMenu_all`) aren't mounted in a profile mount.
5. **Female Jesse:** no `JesseMale*` sets are mounted.

---

### Task 1: `includeUnregistered` on `GameVfs.mount`

**Files:**
- Modify: `packages/telltale/lib/src/vfs/game_vfs.dart`
- Test: `packages/telltale/test/vfs/game_vfs_test.dart`

- [ ] **Step 1: Failing test.** In the existing fixture, `GameVfs.mount(inst, enabledSets: {'Ep1'}, includeUnregistered: false)`:
  - doesn't resolve `o.txt` (orphan archive);
  - its `mounts` contain no set-less archive;
  - `unmountedArchives` lists `orphan.ttarch2`.
- [ ] **Step 2: Run it.** `cd packages/telltale && dart test test/vfs/game_vfs_test.dart` → FAIL (no such parameter).
- [ ] **Step 3: Implement.** Add `bool includeUnregistered = true`, and guard the unregistered loop with it.
- [ ] **Step 4: Run it again.** PASS. Then run the whole telltale suite.
- [ ] **Step 5: Commit.** `telltale: GameVfs.mount(includeUnregistered:)`.

### Task 2: The episode boot profile and `slice --episode/--jesse`

**Files:**
- Create: `tools/mcsm/lib/src/episode_profile.dart`
- Modify: `tools/mcsm/lib/src/commands/slice_command.dart`, `tools/mcsm/lib/src/slice_job.dart` (mount, and record `profile` in the manifest)
- Test: `tools/mcsm/test/episode_profile_test.dart` (fake install via `buildFakeInstall`, with props built by `test/support/asset_bytes.dart`), plus a slice command test

**Interfaces:**
- `enum JesseVoice { male, female }`
- `class EpisodeProfile { String episodeSet; JesseVoice jesse; Set<String> enabledSets; }`
- `EpisodeProfile episodeProfile(GameInstall install, String episodeSet, {required JesseVoice jesse, required MetaTypeRegistry registry})`:
  - mounts constant sets + `episodeSet`;
  - reads `<episodeSet>.prop` and looks up `SubProject - Resource Sets` (`DCArray<String>`) through `PropChain`;
  - adds the sticky Jesse sets for male;
  - checks that every name is a registered set;
  - throws `UsageException` naming any unknown set.
- `String inferEpisodeSet(GameInstall install, String sceneFile)`: the unique bootable set whose name matches `^Minecraft\d+$` and which holds a copy of `sceneFile`.

**Steps:**
- [ ] **Step 1: Failing tests.** The fake install has:
  - constant `Project`;
  - bootable `Ep101`, holding `Ep101.prop` (parent `Episode.prop`, which lists `["UI"]`) and `a.scene` (`ep101`);
  - bootable `Ep102`, holding `a.scene` (`ep102`, a higher-priority copy);
  - bootable `UI`;
  - localization `JesseMale` / `JesseMaleEp101`.

  Assertions:
  - the profile for `Ep101` with male Jesse is {Ep101, UI, JesseMale, JesseMaleEp101, JesseMaleChoresEp101 if registered};
  - with female Jesse, there's no Jesse set;
  - an unknown episode is a usage error;
  - a profile mount resolves `a.scene` to `ep101`;
  - inference with two candidates throws, naming both.

  The plan's sticky-set names are parameterised by an episode suffix, so the fixture can use `Ep101`.
- [ ] **Step 2: Run them.** FAIL.
- [ ] **Step 3: Implement.** In `slice`:
  - `--episode` (optional) and `--jesse` (`male` | `female`, default `male`);
  - the mount uses `enabledSets` and `includeUnregistered: false`;
  - the manifest gets `"profile": {"episodeSet", "jesse", "enabledSets": [sorted]}`;
  - bump the manifest `converter` to `2h`.
- [ ] **Step 4: Run them again.** PASS, and the tool suite is green.
- [ ] **Step 5: Commit.** `mcsm slice: episode-scoped mounting (--episode, --jesse); manifest records the profile`.

### Task 3: Real data, re-slice, docs

- [ ] **Step 1: Gamedata test** (`tools/mcsm/test/episode_profile_gamedata_test.dart`, tagged `gamedata`). On S1:
  - the inferred episode for `adv_forestTreehouse.scene` is `Minecraft101`;
  - the male profile's enabled non-constant sets = {Minecraft101, UI, Menu, JesseMale, JesseMale101, JesseMaleChores101};
  - in that mount, `env_theEnd.dlog` is 2,194 bytes and `skM1_jesse.prop` is 1,319 bytes. (The global winners are 60,827 B and 1,581 B; record those too, to show the difference.)
- [ ] **Step 2: Re-slice the treehouse from clean.** Diff the new manifest against the old one: assets added, removed or changed, and the changed counts.
  - The old manifest goes to `/Volumes/external/mcsm-data/research/2026-10-10/sp2h/manifest-global.json`; copy it before deleting the slice.
  - Re-run the render proof, and look at the image.
- [ ] **Step 3: Docs.**
  - `docs/formats/lua-and-resdesc.md`: a new "Episode boot" section with the rule above and the evidence.
  - A report: `docs/reports/2026-10-10-sp2h-episode-mount.md`, with the diff numbers, what changed in the slice, and which SP2/SP3 numbers moved.
  - `docs/memory/status-sp2h.md` plus its index line.
  - Commit.
