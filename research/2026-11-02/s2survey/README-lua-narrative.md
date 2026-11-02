# S2 survey probes: Lua, engine names, narrative classes, first slice

Throwaway probes for the S2 survey (research only; nothing in packages/ changes).
Outputs live in `data/evidence/s2survey/lua/` (gitignored, game-derived).

- `lua_scan.dart <dir> <out.json>`: undump + re-dump every decrypted script with
  mcsm_lua, and list the `_ENV` globals each reads/writes. Run with
  `dart --packages=<worktree>/.dart_tool/package_config.json`.
- `make_s2_registry.sh <worktree> <ttk clone> <scratch>`: copies packages/telltale
  to `<scratch>/telltale_s2pkg`, generates `s2_types.g.dart` from TTK's
  `minecraft-story-mode-season-2-2017.vdb.json` (gen_meta_types.dart, prefix s2),
  with `S2_PICK="Type=crc;..."` choosing versions (the picks used are the versions
  found in S2's own class tables: `data/evidence/s2survey/lua/s2_pick.txt`), and
  writes `<scratch>/pc_s2.json`, a package config pointing `telltale` at the copy.
- `class_versions.dart <install> <out.json>`: every (class, versionCrc) in the
  class tables of the winning meta files.
- `s2_meta_check.dart <install> <ext,...> [max] [--out=dir]`: parse + byte-exact
  round trip per extension with the S2 registry.
- `flow_check.dart <dlog json dir> [flow out]`: S2 dlog typed JSON → our flow
  format (mcsm_convert dlogToFlow) + validateFlow.
- `first_choice.py <flow.json> <node>`: walks a flow from a named node to the
  first Choices node.
- `closure_estimate.dart <install> <sets> <roots> [--list=]`: rough reference
  closure (CRC-64 handles and name strings found in the bytes; scenes/dlogs other
  than the roots are leaves).
- `tex_survey.dart <install> [--glob=]`: reads every S2 T3Texture v9 header by
  hand and counts surface formats, layouts, types and sizes (and prints the odd
  ones).
