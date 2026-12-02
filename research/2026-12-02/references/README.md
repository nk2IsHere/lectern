# Reference runs as test fixtures

**Question.** The part of a private reference run (the port's recorded route, the exe's event log of the same drive, our own accepted runs) that a test needs, in a form the repository may hold.

**Answer.** A test needs the route, the exe's events of the kinds it compares with only the fields it reads, and the run's notes (residuals, segments). The subtitle text is left out, and the save slot's dialog node events become runs of a count and a hash, which `compareEventLogs` compares with the session's in the same form. The fixtures are kilobytes, gzipped ([testing](../../../docs/areas/testing.md) "Test data").

**Files.**
- `reference_fixture.py`: a reference folder of runs (`route.jsonl`, `oracle_events.jsonl`, `residuals.txt`, `segments.txt`, `segments.json`) into a fixture folder with `source.json`.
- `d1_fixture.py`: the accepted D1 run's events that `d1_test` reads, its choice texts hashed.
- `route_fixture.py`: the first seconds of a recorded route.

**Run.** From the repository root:
```sh
F=packages/mcsm_game/test/fixtures
python3.14 -I research/2026-12-02/references/reference_fixture.py "$MCSM_DATA/reference/s2c/current" $F/treasure_room "<source tag> research/2026-12-02/references/reference_fixture.py"
python3.14 -I research/2026-12-02/references/reference_fixture.py "$MCSM_DATA/reference/s2g/current" $F/ep201_new_game "<source tag> …"
python3.14 -I research/2026-12-02/references/reference_fixture.py "$MCSM_DATA/reference/s2g/rest" $F/ep201_rest "<source tag> …"
python3.14 -I research/2026-12-02/references/d1_fixture.py "$MCSM_DATA/reports/3g/accept/events.jsonl" $F/d1_baseline.json
python3.14 -I research/2026-12-02/references/route_fixture.py "$MCSM_DATA/corpus/runs/ep101-A/route.jsonl.gz" 140 mods/ui/packages/mcsm_ui_mod/test/fixtures/ep101_a_route.jsonl.gz
```
The source tag gives the oracle run, as each fixture's `source.json` holds it.
