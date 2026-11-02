# Resource-set order: GameApp.exe against our VFS

**Question.** In which order does GameApp.exe enable resource sets, and does our VFS resolve every file name to the same archive?

**Answer.** One ResourcePatchSet per set name; its priority comes from the first `ResourceSetCreate` in `AssembleResources`' visit order, mappings append in visit order, and lookup is a depth-first walk where the first hit wins (constant and game-data sets enabled at boot).
The visit order is random per launch for set names that several descriptions share, so the script enumerates the launch orders and compares their outcomes per file with our VFS's fixed order.

**Docs.** docs/formats/lua-and-resdesc.md "Resource sets in GameApp.exe".

**Files.** `exe_order_model.dart`: the exe's ordering model, compared with `package:telltale`'s VFS per file name.

**Run.** Copy it to `tools/mcsm/bin/` and run `EP=101 dart run bin/exe_order_model.dart <out.tsv> [name…]` from `tools/mcsm` (`MCSM_S1` = the S1 install, default `s1`).
