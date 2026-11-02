# Game scripts and the Telltale Lua API surface

This file covers how a scene script is written and which engine functions the shipped scripts of both seasons call.
The numbers come from a static analysis of every in-archive script in both seasons. [LOCAL]
The bytecode format is in [lua.md](lua.md); how the exe configures and patches Lua (numbers, stdlib overrides, random numbers, the `require` searcher) is in [lua-runtime.md](lua-runtime.md).

## How a scene script looks [LOCAL]

`ForestTreehouse.lua` (source path `minecraft101/scripts/foresttreehouse.lua`):

```
local kScript = "ForestTreehouse"; local kScene = "adv_forestTreehouse"
function ForestTreehouse()
  Game_NewScene(kScene, kScript); Game_StartScene()
  -- debug-only: jump to a dialog node depending on LogicGet("1 - Build Choice") / skip-cutscene setting
end
SceneOpen(kScene, kScript)
```

- The script makes one direct engine call.
- The rest of the work happens in shared script modules (`Game_*`, `SaveLoad`, `Assets`, `Tools`, `Utilities`, `Crafting`, `GameDialog`, …).
- Its transitive static closure reaches 129 engine functions.
- Moving between scenes: `Game_EndScene(next)` → `EndScene` + `LoadScript(FileSetExtension(next, "lua"))`.
  - The treehouse dialog ends with `Game_EndScene("ForestStage")`.
- How the first scene is entered from the menu flow is not traced here; the episode boot is in [resdesc.md](resdesc.md) "Episode boot".
- The game's logic lives in about 2,000 or more script-defined Lua functions per season, on top of roughly 700 engine functions.

## API surface [LOCAL]

The surface is the set of global names the scripts read, minus script-defined names and the Lua 5.2 stdlib.
"Confirmed" means the exact string is present in the exe.

| | S1 | S2 | Union |
|---|---|---|---|
| Engine C functions confirmed in the exe | 582 | 673 | 703 (552 shared) |
| Names not in the exe (mostly editor-only, such as `ChoreAdd*`, `ToolUI*`) | 126 | 125 | 153 |
| All names | 718 | 808 | 866 |

- Hooks the engine calls by name: `EngineOnSceneAddFinished`, `EnginePostUpdate`, `GenerateLookAtTargets`.
- Lua embedded in both exes: the resource-registry code (`RegisterSetDescription`, `AssembleResources*`), `ttDoSystemFile`, `ttFixupLua51Script`.
- Non-5.2 stdlib extensions the scripts use: `table.getn`, `table.find`, `table.contains` and `math.mod` (see [lua-runtime.md](lua-runtime.md) "Engine overrides of stock functions").
- frostbone25/TelltaleLuaScriptingDocumentation's `LuaFunctions.txt` covers 701 of the 703 confirmed functions. [SRC TelltaleLuaScriptingDocumentation]

### Most-called functions

Static call sites in the winning scripts, S1 and S2 together.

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

### Functions by group

Confirmed functions per group.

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

How the port runs these scripts is decided in [decisions.md](../../memory/decisions.md).
