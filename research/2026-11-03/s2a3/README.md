# S2a: the first S2 slice

**Question.** Does `mcsm slice s2 adv_orderHallTreasureRoom201` give a slice our runtime opens and whose Jesse and treasure room interior look right beside the exe?

**Answer.** The slice converts every texture, mesh and rig; the runtime's slice index opens its manifest, chores, clips, skeletons and props, and the `.fscene` with every prefab and override resolving, and the session stops only at S2's Lua profile (S2c); the interior rendered from the slice through the oracle's camera lines up with the exe's frame, and Jesse's rig with the male default look matches the exe's Jesse.

**Docs.** docs/superpowers/specs/2026-11-03-s2a-slice-design.md; docs/areas/pipeline.md and s2.md.

Outputs are game-derived and stay under `$MCSM_DATA`.

**Files.**

- `load_check.dart <slice> [<script> <command>]`: opens the slice through `SliceIndex`, loads every chore, clip, skeleton and prop, checks each `.fscene`'s prefabs and override targets, and with a script builds a `GameSession` and boots that debug entry, printing where it stops.
- `treasure-view.txt`: an S2 oracle script (`harness.dart run`) that captures one treasure room frame at a cs_Enter_1 time with the state and the camera's field of view; the capture directory is a path in the game's file system, copied back by hand.
- `render_view.py <slice> <state.json> <out.png> --fov=<deg>`: a software renderer that draws the slice's scene meshes from an oracle state's camera, with base colour and the lightmap atlas through UV set 5 (`--mode=albedo|lit|lightmap[-bgr]`).
