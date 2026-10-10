# Encrypted Lua and resource descriptors

Tags as in [ttarch2.md](ttarch2.md).

## Encrypted Lua

| Header | Decode | Output |
|---|---|---|
| `\x1bLEn` | Blowfish-decrypt bytes [4..end) with the season key, replace the first 4 bytes with `\x1bLua` | same size |
| `\x1bLEo` | Blowfish-decrypt bytes [4..end) and drop the 4-byte magic | 4 bytes shorter |
| `\x1bLua` | none (already a plain chunk) | |
| anything else | treat as plain source | |

The Blowfish here is the same modified variant as the archives, with the same tail rule. [SRC ttarchext L1674-1683; LOCAL]

What decrypting yields [LOCAL]:
- All 340 loose `Archives/_resdesc_50_*.lua` files (150 S1 + 190 S2) are `LEo` and decrypt to **plain Lua source** with CRLF line endings.
- The exception is S2 `_resdesc_50_Project_loc_gender_patch.lua`, which is `LEn` → **bytecode**.
- `_rescdesc_50_version_*.lua` (note `rescdesc`) are unencrypted source: `GameEngine_AddBuildVersionInfo("101 2015-RC 2016.05.17 15:35")`.
- In-archive scripts (231 sampled) are all `LEn` and decrypt to the header `1B 4C 75 61 52 00 01 04 04 04 04 00 19 93 0D 0A 1A 0A`:
  - **Lua 5.2**, format 0, little-endian;
  - int, size_t and Instruction are each 4 bytes;
  - **lua_Number is a 4-byte float** (the integral flag is 0).

  Standard 5.2 tools assume an 8-byte double, so they must be patched to read these files. TTK claims S1 uses Lua 5.1.2; that is wrong for this build.

## Resource descriptors (`_resdesc_50_*.lua`)

Each file is a straight-line script with the same shape (the bytecode one compiles the same shape):

```lua
local set = {}
set.name = "Boot"                 -- also setName, descriptionFilenameOverride
set.logicalName = "<Boot>"
set.logicalDestination = "<>"     -- "<>" = none; e.g. "<Minecraft101>" for voice sets
set.priority = 10
set.localDir = _currentDirectory
set.enableMode = "bootable"       -- constant | bootable | localization
set.version = "trunk"             -- trunk | patch | lang | dummydata (matters only in tool builds)
set.descriptionPriority = 0
set.gameDataName = "Boot Game Data"
set.gameDataPriority = 0          -- always 0 in MCSM
set.gameDataEnableMode = "constant"
set.localDirIncludeBase = true
set.localDirRecurse = false
set.localDirIncludeOnly = nil
set.localDirExclude = { "_dev/" }
set.gameDataArchives = { _currentDirectory .. "MCSM_pc_Boot_anichore.ttarch2", ... }
RegisterSetDescription(set)
```

Priorities seen [LOCAL]:

| Set | Priority | Notes |
|---|---|---|
| Engine Lua | -9989 | |
| Shaders | -9979 | |
| Project | -8888 | |
| Boot | 10 | |
| Menu | 20 | |
| UI | 30 | |
| Minecraft101–108 | 101–108 | bootable |
| JesseMale voice sets | 120–135 | localization, destination `<Minecraft10x>` |
| PC_10x patch sets | 200–720 | destinations such as `<Boot>` |
| Language sets | 1500 | |
| PC_106_CHN | 2100 | |

### Engine semantics

These come from the Lua embedded in the executables [LOCAL strings] and from Telltale Editor's reimplementation [SRC TE `EngineLuaAPI.cpp` L323-535, `ResourceRegistry.cpp` L1139-1154, L2790-2805].

- **Duplicate set names:** the higher `descriptionPriority` wins; on a tie the first registration is kept.
- **Main set**, per `enableMode`:
  - `constant` → static;
  - `bootable` → dynamic + bootable;
  - `localization` → dynamic + sticky.

  If `logicalDestination` is not `"<>"`, the location `<Name>` is mapped into the destination location at `priority`.
- **Game-data set:** at `gameDataPriority` (0), maps every archive into `<Name>`. The filename suffix sets the cache mode: `_mem` → mem, `_sync` → hddsync, otherwise hdd.
- **Enabled at boot (retail):** every game-data set plus every `constant` main set. `bootable` and `localization` sets are enabled later by game scripts, e.g. on loading an episode or choosing Jesse's gender.
- **Lookup:** each logical location keeps a priority-ordered stack, and the highest priority is searched first; the first hit wins.
  - Example: patch set `PC_103_Boot` (priority 350, destination `<Boot>`) shadows Boot's own game data (0).

### Episode boot [LOCAL: S1 scripts + data; plan 2h]

The game plays one episode at a time:
- `SubProject_Boot` / `SubProject_Switch` (`SubProject.lua`) enable the project's own set plus the sets its config prop lists under `SubProject - Resource Sets`, and nothing else.
  - The switch path calls `ResetGame(firstScript, sets)`.
  - The constant sets stay on, including every `PC_*` patch, since those are constant sets mapped into `<Boot>/<Menu>/<UI>/<Project>/<JesseMale>`.

**Ep101 (S1) enables:**

| Set | Why |
|---|---|
| `Minecraft101` | the episode itself |
| `UI`, `Menu` | `Episode.prop` lists `SubProject - Resource Sets` = `["UI","Menu"]`; `Minecraft101.prop` inherits it |
| male Jesse only: `JesseMale`, `JesseMale101`, `JesseMaleChores101` | sticky localization sets that `PlayerChoice.lua` enables for choices 4–6; choices 1–3 (female) are the base data |

**Not enabled:**
- `Boot`, which isn't in the switch list.
- The other episodes' bootable sets and voice sets.
- Platform sets: `resourceSets.prop` "Platforms" has no PC or Win entry.
- Language sets: English is the base data.
- The old localization-mode male patches `PC_103/104/105_Male` and `PC_D102_Male`, which no final script enables.
- Unregistered archives.

**Why it matters:** the global "winner" view picks later episodes' copies. For example, `env_theEnd.dlog` is 60,827 B globally but 2,194 B in Ep101, and `skM1_jesse.prop` is 1,581 B against 1,319 B. Re-slicing the treehouse under the Ep101 profile:
- changed 42 assets;
- left 10 references that only Ep102+ archives provide unresolved, as they are in the game;
- gave Olivia and Axel their Ep101 models.

`mcsm slice` mounts this profile (`--episode`, inferred from the scene, and `--jesse`, default male).

Observed by the unpacker [LOCAL]:
- `gameDataArchives` is **optional**. Some sets register no game data at all, e.g. S1 `_resdesc_50_Chinese102.lua` (a localization set mapped into `<Minecraft102>`).
- Every archive named by a loose descriptor exists on disk in both seasons.
- Archives on disk that no loose descriptor references:
  - **S1 (3):** `MCSM_pc_DebugMenu_all`, `MCSM_pc_JesseMale107_dlog`, `MCSM_pc_JesseMale108_dlog`.
  - **S2 (20):** all localisation data, including `MC2_{Ar,Ch,De,Es,Fr,Pt,Ru,TC}_Minecraft20{2,3}_*_data`, `MC2_Jp_Minecraft203_Jp_data`, and `MC2_pc_{Arabic,Chinese,Traditional_Chinese}_compressed`.

  These are probably registered at runtime by scripts, or by descriptors inside archives (still to check). The VFS mounts them last, flagged as unregistered.

- **Duplicate set names happen.** In S1, `_resdesc_50_Shaders.lua`, `…Shaders102.lua`, `…Shaders103.lua` and `…Shaders104.lua` all register a set named `Shaders` with `descriptionPriority = 1000`. Shaders105–108 use distinct names.
  - Which of the tied registrations wins depends on the engine's descriptor discovery order, which is not yet known.
  - We keep the first one in sorted filename order (`_resdesc_50_Shaders.lua` → `MCSM_pc_Shaders_mem`). The other archives are reported as *unmounted* (superseded), not unregistered.
  - This only matters for D3D shaders, which the port does not use.

Not yet known:
- the order between archives of the same set (we use list order, first = highest);
- the meaning of "50" in the filenames;
- the exact order in which the engine discovers `_res*` files.
