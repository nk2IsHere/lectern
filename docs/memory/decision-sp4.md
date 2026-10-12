---
name: decision-sp4
description: SP4 decisions (2026-10-12) — dialog graphs become our flow format with a Dart executor; all game Lua runs on our own pure-Dart Lua 5.2 runtime (float32, exe quirks) with scripts stored as decompiled source that recompiles byte-identically; the slice is the whole treehouse scene through loading ForestStage
type: project
---

The user answered the SP4 questions on 2026-10-12 (research: `research/2026-10-12/sp4/REPORT-flow.md`, `REPORT-lua.md`):
- **Lua logic = own runtime + decompiled source** (stored form and compiler revised below, 2026-10-12). Every piece of game Lua (the archive scripts, the Lua embedded in dialogs — Script nodes, visibility conditions — and `DoString` text from props) runs on our own pure-Dart Lua 5.2 VM keeping GameApp.exe's behaviour: float32 numbers with `%.14g`, non-raising `error`, the boot environment patches, engine-managed script threads, xorshift RNG. Scripts are stored in our data as decompiled Lua 5.2 source that must recompile byte-identically to the shipped chunk. The VM runs the shipped bytecode first, so the slice gets real logic early, and serves as the decompiler's oracle.
- **Dialogs:** Dlg graphs convert node-for-node into our flow format (node ids, names, user props, links kept, since scripts call 50 Dlg* functions on the graph); a Dart executor reproduces the exe's DlgExecutor/DlgInstance/node state machines.
- **Slice scope = the whole treehouse scene to ForestStage:** scene open (ForestTreehouse.lua) through the three choice rounds, the dragon costume, the free walk (moving Jesse, using the chests, the trapdoor), the montage with struggles and QTEs, to `Game_EndScene("ForestStage")` loading the next scene.

**Update (2026-10-12, after SP4a):** the user asked why we reimplement what exists and chose, for the compiler and stored form:
- **Compiler = stock Lua via FFI.** Source text (Script nodes, visibility conditions, `DoString`) is compiled by stock PUC-Rio Lua 5.2.3, configured like the exe and shipped as a native library (`packages/mcsm_lua_native`, build hook, as the audio decoders are), behind an interface in `mcsm_lua`. No Dart port of llex/lparser/lcode. The VM stays the pure-Dart `mcsm_lua` (4a).
- **Stored form = decrypted shipped bytecode.** Scripts are stored as decrypted bytecode, which is what the VM runs, proven identical to the reference. Decompiled source from an existing decompiler (unluac, Java, a dev-time tool on the drive) is kept beside the bytecode as the readable view and the starting point for edits; the runtime also accepts `.lua` source scripts, compiled by the stock compiler. Our own decompiler (old plan 4e) is dropped, and so is the byte-identical-source requirement. Edited or decompiled code is checked for equivalence with differential traces ([[goal-editor]]).

**Why:** fidelity first and "produced from the original data, not written by hand" ([[decision-faithful-re-custom-flow-format]]); the user chose the most faithful Lua option and the full scene.

**How to apply:**
- Don't hand-port game logic into Dart; implement the Telltale engine API in Dart and let the game's Lua call it.
- Verification: the reference PUC-Rio 5.2.3 float build (research-only, `research/2026-10-12/sp4/build_ref_lua.sh`) as the oracle; byte-identical recompile for the decompiler; the CrossOver bottle as the behavioural oracle.
- The full-scene scope pulls input, navigation and QTE systems into SP4; SP5 keeps menus, saves and choice tracking.

Related: [[decision-sp3-runtime]], [[decision-vertical-slice]], [[decision-prior-art-as-reference]], [[status-sp4a]].
