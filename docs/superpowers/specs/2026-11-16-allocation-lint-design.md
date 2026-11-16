# Allocation lint

## Goal

Allocation on per-frame paths is a defect unless necessary (owner, 2026-11-15: "no allocations allowed, unless absolutely necessary. for that we need a lint tool (so that there is no guessing what is allocated and what is not)").
The lint says, from the code alone and the same way every run, which places a frame can reach allocate; a necessary one carries its reason in the code; the count of the others may not grow.
A second check, on the running player, holds the measured bytes a frame to a budget.

## What it is

`dart tools/lint/alloc.dart`, beside the other checks in `tools/lint` and ratcheted like them (`tools/lint/alloc_baseline.json`: per package and kind, no count may grow, a new kind may not appear).
It reads the resolved program with `package:analyzer` (types decide most of what allocates), so it runs where the packages are resolved: the pure-Dart workspace from the root, the Flutter packages from the gate's build mirror (`--flutter-root`, as `analyze.dart`).

**Per-frame code is what the roots reach.**
`tools/lint/alloc_roots.txt` names the frame's entry points (a library, a class or a member per line, with a word on what calls it): the sim's step, the snapshot's extraction, the plan build and codec, the Lua API tables' functions, the runner's record, the player's tick.
From them the lint follows every call it can resolve: static calls, constructors, getters, setters and operators; an instance call reaches every override of the member in our code; a closure's body belongs to the function that makes it; a tear-off makes its target reachable.
A call through a function-typed value has no known target and is followed no further (the function it runs is reachable through wherever its tear-off or closure is made).
`// alloc-cold: <reason>` on a function ends the walk there: code a frame does not run in steady state (a load, a first use, a miss path, an error).
`--why=<file>:<line>` prints the chain of calls from a root to a place.

**Kinds of allocation** (each a place in reachable code):

| Kind | What |
|---|---|
| `new` | a constructor call that is not const (our classes, SDK classes, typed data) |
| `literal` | a list, set, map or record literal that is not const |
| `string` | interpolation, `+` on strings, `toString`, a `StringBuffer` |
| `closure` | a function expression that captures a local or `this`; an instance-method tear-off outside a `late final` or `final` field initializer |
| `box` | a double flowing into `Object`, `dynamic`, `num`, a type parameter or a nullable type; a double passed as a named argument or to a function-typed value; `num.clamp` (integers are not checked: most fit unboxed) |
| `iterate` | `for … in` over anything but a `List` the type names; an `Iterable` method that makes a lazy view or a copy (`map`, `where`, `toList`, …) |
| `async` | a call of an `async`, `async*` or `sync*` function, an `await` |
| `sdk` | a call into `dart:` code not on the list of members known not to allocate (`tools/lint/alloc_sdk.txt`); reported, ratcheted apart, so the list can grow without hiding anything |

`// alloc: <reason>` at the end of a place's line, or alone on the line above, accepts it: it is listed with its reason (`--list=accepted`) and not counted.
A reason is words about why this must allocate, not a tag.

**Output.** The summary per package and kind; `--list[=<kind>,…]` every place with its line; `--json=<file>`; `--update-baseline` as the other ratchets (only when nothing grew).
Exit 0 clean against the baseline, 1 grown, 2 usage.

## The budget check

`apps/mcsm_player/tool/alloc_budget.sh <route> <t0> <t1> <MB a frame>`: a release run of a route's window with `--verbose_gc`, the new-space bytes between collections over the window's frames (the GC log's clock fitted to the frames'), against the budget; it also prints the frame gaps and the collections inside them.
It needs the player and a slice, so it runs with the corpus gate and by hand, not at every landing.
The first budget: the ep201 playtest route's 400–428 s at 0.65 MB a frame.

## The rule

`docs/memory/rules.md`: code a frame runs does not allocate; a place that must carries `// alloc: <reason>`; the lint's counts only fall.
The landing gate runs the lint.

## Order of work

1. The walker and the kinds over the pure-Dart workspace, tests on small fixtures, the baseline, the gate step, the rule.
2. The Flutter packages through the build mirror (the runner, the player, flutter_gpu's Dart side).
3. The budget script from the perf scripts in use.
4. Then the counts are worked down package by package, each necessary place marked with its reason.

## State (2026-11-16)

Step 1 is in: the walker, the kinds, the markers (with `// alloc-setup:` for a function that runs once and whose closures run per frame: the Lua API's bind functions), tests on a fixture, the baseline (7,326 places in 3,807 reached functions of the sim, Lua and build code, none marked cold yet), the gate step and the rule.
Not checked: doubles passed as named arguments (they stay unboxed in direct calls) and reads of a `List<double>` (a growable list's are already boxed).
To do: steps 2 to 4.
