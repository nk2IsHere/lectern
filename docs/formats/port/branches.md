# Branch tables (cooked/branches.json)

A branch table lists an episode's choices, the logic keys they set, the conditionals that read those keys and the cutscene variants each case plays, and which recorded runs cover which key combination, on the port and on the shipped exe.
The cook makes the table from the episode's own files (`mcsm cook <episode> --branches`, `tools/mcsm/lib/src/cook/cook_branches.dart`); `packages/mcsm_game/tool/branch_table.dart` adds a runs list's coverage to it beside the runs' evidence; the episode check's branches step ([testing](../../areas/testing.md) "The episode check") records its coverage there, and a later choice-flowchart view is meant to draw from it.

## Files

- `<episode>/cooked/branches.json` in the game folder, one per episode (S1's and S2's), derived like the rest of `cooked/`; gitignored with the rest of `data/`, as it holds the game's line ids and key names.
- With coverage: `$MCSM_DATA/evidence/branches/<episode>.json` (the tool's default `--out`): the cooked table plus `slice` and `coverage`.
- The runs list (`--runs`) is a JSON array of `{"name", "keys": {<key>: <value>}, "port": <events.jsonl>, "exe": <events.jsonl>?}`: a port run's runtime log (`debug_run.dart`, the player, the episode probe) and, when the exe played the same keys, the S2 harness's event log.
- JSON with one-space indentation; `format` is 1.

## Fields

- `slice` (with coverage only): the episode's absolute path.
- `keys`: per logic key that a branching conditional reads, by its name where the slice's Lua or props name it, else by its 16-digit symbol (dialog-only keys are stored hashed): `readBy` (`<dialog>#<conditional node id>`) and `setBy` (`<dialog>#<logic node id>` for every logic node that sets it, `<dialog>#<choices node id>/<option index>` for a choice option whose chain sets it).
  A key set by Lua (`LogicSet`) or carried from an earlier episode's save has an empty `setBy`.
- `choices`: every choices node, `{dialog, node, options}`; an option is `{index, lineId, requires?, sets, chores, then?}`:
  - `lineId`: its display text's language-resource id (the landb holds the text).
  - `requires`: the logic items its visibility rule tests.
  - `sets`: the logic items set along the option's chain, `chores` the exchanges' chores along it, both up to the next choices or conditional node, which `then` names (`choices:<id>`, `conditional:<id>`).
- `conditionals`: the conditional nodes with at least one case on a `logic_game*` store, `{dialog, node, cases}`; a case is `{name, when, chores, then?}`, `when` its rule's items (empty: the default case), `chores` the variants its chain plays.
- A logic item is `{store, key, value, negate?, comparison}`: the store agent (`logic_game`, `logic_inventory`, …), the key, the compared or set value, the rule's negate flag and comparison code (0 equal).
- `coverage`: per key combination of the runs list (`keys`, sorted), its `runs`:
  - `name`, `port`, `variants`: the branching variants the port log played (chore names lower-cased: logs and flows spell some differently, and the game's resource lookup ignores case).
  - With an exe log: `exe`, `linesInOrder` of `linesCompared` (the lines with text both logs hold, by id, in order, up to the shorter), `comparedVariants` and `exeVariants` (each run's variants up to its last compared line), `matched` (true: the same lines in order and the same variants; false: not; null: the lines match but a port-only variant may be among the exe's unnamed chore starts, `exeUnnamedStarts`, as the harness names no master cut).

## Conventions

- Names only: the table carries ids, key names and chore names, no line text; tools that show text look the ids up in the slice's landbs.
- A combination is the keys a run was started with (a debug start's `LogicSet`s, a new game's earlier-episode choices); the keys a run's own choices set on the way are in its logs, not in its combination.
- The S2 harness logs a line from its subtitle, so a line that starts under another line's subtitle (the exe keeps the first up) is missing from an exe log while the port's log has it: `linesInOrder` then falls short with the same voices playing (Ep202's damaged town, the Colossus's line 386216225).
