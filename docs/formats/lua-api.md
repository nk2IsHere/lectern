# Game scripts and the Telltale Lua API surface

Tags as in [ttarch2.md](ttarch2.md). The numbers come from a static analysis on 2026-10-10 of every in-archive script in both seasons. How the exe configures and patches Lua itself (numbers, stdlib overrides, the RNG, the `require` searcher) is in [lua-runtime.md](lua-runtime.md).

**Bytecode format**
- Every script is Lua 5.2 bytecode with 4-byte float numbers.
- Every one parses exactly to its end: S1 313 winners / 1021 copies, S2 322 / 553.
- Every one carries debug info: source paths, line numbers and local/upvalue names. [LOCAL]

## How a scene script looks

`ForestTreehouse.lua` (source path `minecraft101/scripts/foresttreehouse.lua`):

```
local kScript = "ForestTreehouse"; local kScene = "adv_forestTreehouse"
function ForestTreehouse()
  Game_NewScene(kScene, kScript); Game_StartScene()
  -- debug-only: jump to a dialog node depending on LogicGet("1 - Build Choice") / skip-cutscene setting
end
SceneOpen(kScene, kScript)
```

- The script makes **one** direct engine call. The rest of the work happens in shared script modules (`Game_*`, `SaveLoad`, `Assets`, `Tools`, `Utilities`, `Crafting`, `GameDialog`, …).
- Its transitive static closure reaches **129** engine functions.
- **Moving between scenes:** `Game_EndScene(next)` → `EndScene` + `LoadScript(FileSetExtension(next, "lua"))`. The treehouse dialog ends with `Game_EndScene("ForestStage")`.
- How the first scene is entered from the menu flow has not been traced yet.

## API surface

Global names read by scripts, minus script-defined names and the Lua 5.2 stdlib. "Confirmed" means the exact string is present in the exe.

| | S1 | S2 | Union |
|---|---|---|---|
| Engine C functions confirmed in the exe | 582 | 673 | **703** (552 shared) |
| Names not in the exe (mostly editor-only, e.g. `ChoreAdd*`, `ToolUI*`) | 126 | 125 | 153 |
| All names | 718 | 808 | 866 |

- **Hooks the engine calls by name:** `EngineOnSceneAddFinished`, `EnginePostUpdate`, `GenerateLookAtTargets`.
- **Lua embedded in both exes:** the resource-registry code (`RegisterSetDescription`, `AssembleResources*`), `ttDoSystemFile`, `ttFixupLua51Script`.
- **Non-5.2 stdlib extensions used:** `table.getn/find/contains`, `math.mod`.

**Most-called functions** (static call sites, winners, S1+S2):

| Function | Calls |
|---|---|
| PropertyCreate | 1701 |
| AgentSetProperty | 1648 |
| PropertyGet | 1353 |
| PropertySet | 1279 |
| AgentGetProperty | 1237 |
| Vector | 1196 |
| AgentHide | 1064 |
| InputMapperAddEvent | 1059 |
| Save | 724 |
| Print | 707 |
| AgentGetName | 632 |
| AgentFind | 595 |
| IsToolBuild | 571 |
| GetPreferences | 570 |
| PropertyAddGlobal | 561 |
| ChorePlay | 555 |
| PropertyExists | 552 |
| ThreadStart | 499 |
| AgentExists | 456 |
| Yield | 447 |

**Functions by group** (confirmed count):

| Group | Count |
|---|---|
| Agent | 88 |
| Platform/Engine/System/Tool | 84 |
| Store/DLC/Online/Telemetry | 81 |
| Resource/File/Save | 61 |
| Dialog | 57 |
| Render/Light | 39 |
| Math | 30 |
| Text/Lang | 30 |
| Scene | 28 |
| Controller | 26 |
| Property | 25 |
| Walk/Path | 21 |
| Symbol/Container | 19 |
| Input | 17 |
| Chore | 16 |
| Thread/Wait | 14 |
| Subtitle/Voice | 10 |
| Cursor, UI | 9 each |
| Anim/Style, Camera, Game/Logic/Rules | 8 each |
| Time, Sound | 6 each |
| Movie | 2 |

**Documentation:** frostbone25/TelltaleLuaScriptingDocumentation `LuaFunctions.txt` covers 701 of the 703. [SRC]

## What this means for the port

The game's logic lives in about 2,000+ script-defined Lua functions per season, on top of roughly 700 engine functions. The approved approach is "our own harness over a scene/choice flow format, produced from the original data" ([decision](../memory/decision-faithful-re-custom-flow-format.md)). Sub-project 4 therefore has to choose between three options, and these numbers size each one:

1. **Translate scripts and dialog graphs** into the flow format.
2. **Run the original bytecode** in an interpreter we write, against a reimplemented subset of the API.
3. **A hybrid:** dialog graphs, chores and logic properties become the flow format, and only script nodes and scene scripts run through an interpreter.
