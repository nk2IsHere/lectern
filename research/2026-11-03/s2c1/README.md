# S2c: Minecraft2.exe's Lua profile and its engine bindings

**Question.** How does S2's Lua differ from S1's (numbers, text, maths, integers), and which engine functions do S2's scripts need that the port lacks?

**Answer.** The engine's patches are S1's, on an x64 build with a 64-bit `lua_Integer`, float arithmetic and the VS2015 UCRT; a probe of about 110,000 cases now prints the same in the exe and in `LuaProfile.minecraft2`. Of 233 unbound names, 53 are bound, 11 run on the treasure room's path, and the rest are ordered by need.

**Docs.** docs/formats/s2/lua.md, docs/formats/s2/bindings.md; the design is docs/superpowers/specs/2026-11-03-s2c-lua-profile-design.md.

**Files.**
- `run_probe.sh`: runs the probe in the exe through the S2 harness (under the coordinator's Wine lock).
- `path_counts.sh`: counts the engine calls from the treasure room's debug start to its first choice.
- `bindings_scan.py`: classifies the unbound bindings' C bodies (no-op, constant, real) and lists their call sites (needs `pefile`, `capstone`).

**Run.** From a worktree: `winelock.sh --s2 <name> research/2026-11-03/s2c1/run_probe.sh <out> restart`, then `dart run tool/s2_probe.dart <dir> --oracle=<out>` in `packages/mcsm_lua_native`; `python3 -I bindings_scan.py <exe> <bindings.tsv> <names.json> <views> <flows>`. Outputs derive from the game: keep them under `$MCSM_DATA`.
