# Run-time skeletons: why the wrists don't turn, and routes' store snapshots

**Question.** Why does Minecraft2.exe leave `wrist_R` unrotated where a clip keys it (Jesse's sword 3° off, Ep204's mirrored QTE prompt on the giant's wrist)? And why can't a player start a copied run from its snapshots?

**Answer.** The exe poses each agent into a run-time skeleton that keeps only the joints its meshes name, their mirror joints and their ancestors; the CSPK2 evaluator skips every other clip bone, so those joints stay at rest (docs/formats/s2/frame.md "Skeletons keep their meshes' joints"). A run copied to another machine without its store snapshot boots on an empty store, so its snapshots (which name the store's bundles) cannot be read.

Outputs are game-derived and stay under `$MCSM_DATA/evidence/anim3`.

**Files.** Dart scripts run from `tools/mcsm` (`snap_open.dart` from `packages/mcsm_game`) with `dart run ../../research/2026-11-22/anim3/<file>`; the oracle scripts from the worktree root inside `winelock.sh --s2 <name>`.

- `wrist_clips.sh <out dir> <clip>:<t>,… …`: plays clips alone on Ep203's Jesse (`research/2026-11-03/s2a2/cspk2_oracle.lua`), plain and mirrored, and reads his bones; `wrist_local.py <jsonl>…` prints each wrist's local rotation from them.
- `wrist_lua.sh <out.jsonl> <clip> <t> <lua>…` (`CAP=1` captures each sample's frame): the same with a Lua chunk run before each sample.
- `wrist_gdb.sh <out dir> <clip> <t> <time scale>` with `wrist.gdb` (the evaluator's weights for one clip) or `GDB=skeletons` (`skeletons.gdb`: every run-time skeleton the evaluator poses into; `PRE` makes agents first, `PRESTEPS` waits).
- `joints_oracle.sh <out.txt> <clip> <t> <prop>…` with `joints_oracle.lua`: agents made from props play a clip alone; their wrists', elbows' and heels' local rotations.
- `skl_constraints.dart <s2> <skl> [names…]`: a skeleton's joints, constraints, flags and resource groups; `skl_groups.dart`, `skl_find.dart`, `skl_copies.dart`: skeletons by hand groups, by leading symbols, every copy of one.
- `mesh_bones.dart <s2> <skl> <filter>`: which joints the matching meshes name; `unposed_joints.dart <s2> <props json dir>`: per prop, the joints its run-time skeleton leaves out.
- `wrist_sweep.dart <s2> <archive substring>`: clips that turn a wrist, twist and swing apart.
- `snap_open.dart <route.jsonl> <t> <slice>`: opens a run's latest snapshot before `t` the way the player does.
