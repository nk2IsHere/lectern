# Plan: game-state snapshots

Spec: `docs/superpowers/specs/2026-10-29-state-snapshots-design.md`. Branch `fix-snap1`.

1. **Framework** — `packages/mcsm_snap`: writer/reader (varints, raw doubles, interned strings, identity table, deferred fills, container kinds with their element types, typed data, closures by recipe, records), registry, tests. *(done: e317c741)*
2. **Lua** — ids mutable for restore, boot capture (`luaWithBoot`), chunks on prototypes, codecs; round-trip test with suspended coroutines. *(done: e317c741)*
3. **Checker** — `tool/snap_diff.dart` (mirrors: field-by-field, identity), `tool/snap_census.dart` (what's reachable). *(done)*
4. **Runtime codecs** — property store/sets (find-or-create by store key, ids, records), views, world, camera, idle, scheduler-free handles, event-log tail. *(done)*
5. **Chore codecs** — engine, instances, controllers (callbacks by recipe), agent instances, clip layers, look-at, mixers' carried state. *(done)*
6. **Flow codecs** — DlgManager and everything under it. *(done)*
7. **Game codecs** — session fields, scenes/agents, LuaContext (boot objects, object cache, handles), script manager/threads, walk animators, path movers, nav cams, triggers, texts, style, subtitles, input, pad, store bundles, resource sets, periodics; closure recipes at every site the writer reports. *(done)*
8. **Audio bridge codec** and its resync to a fresh sink. *(done)*
9. **Orchestration** — `GameSession.writeSnapshot()` / `GameSession.restore()`; snapshot file format (header + zlib); route hash chain in recorder/replay; event-log base. *(done)*
10. **Checks** — `tool/snap_check.dart`: replay to T, snapshot, restore, diff; forward comparisons (fingerprints, events, audio commands) in separate processes; iterate until clean at many points of a long Ep105 route. *(done)*
11. **Tools** — route_check/route_bench/route_audio load snapshots (`--snapshots`, `--write-snapshots`); compare-events from the base. *(done)*
12. **Player** — snapshots written by a shadow process replaying the recording (scene opens, 180 s), pruning; `--start-at=t:` along a route loads them (command line, restart, debug saves); recorder seeded with the prefix; extractor after restore; bridge state from the tail, fast-forward runs the bridge and resyncs. *(done)*
13. **Proof** — Ep105 long route at mid-cutscene, mid-dialog, timed choice, free walk; D1 capture byte-identical snapshots on/off; timings before/after; write time and size. *(done: status-snapshots)*
14. **Landing** — four suites + player tests, docs/memory (status-debug-tools, status-snapshots, decision-state-snapshots, CLAUDE.md index), rebase, report.
