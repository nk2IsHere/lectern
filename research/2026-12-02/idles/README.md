# Jack's place where his cutscene drives nothing

**Question.** Minecraft2.exe's place for Jack in the Map Shop while `cs_hiJack_10` keys nothing for him (20.22–20.50 s) and his ArmsOut idles key an `absoluteNode` at the origin.

**Answer.** He keeps his place through the gap with both idles playing, frame by frame ([s2/chores](../../../docs/formats/s2/chores.md) "Idles move nothing").

**Files.**
- `jack_gap.txt`: the harness script, Ep201's debug start 16 with Jack shown, `cs_hiJack_10` sought to 19.9 s, 24 frames at 1/30 s captured with Jack's place and controllers, fetched to `${OUT}`.
- `idles_fixture.py`: the frames that `mcsm_game`'s `test/idles_move_nothing_data_test.dart` compares with, from the capture's archive, into `test/fixtures/idles_move_nothing_oracle.json`.

**Run.** From the repository root, with dart on the PATH:
```sh
OUT=/tmp/b2 data/work/coordinator/winelock.sh --s2 <name> dart private/oracle/harness.dart run research/2026-12-02/idles/jack_gap.txt
python3.14 -I research/2026-12-02/evidence/evidence_zip.py pack /tmp/b2/b2 "$MCSM_DATA/evidence/jacknurm/oracle/b2.zip"
python3.14 -I research/2026-12-02/idles/idles_fixture.py "$MCSM_DATA/evidence/jacknurm/oracle/b2.zip" packages/mcsm_game/test/fixtures/idles_move_nothing_oracle.json
```
The game keeps running after the script; stop the instance with the oracle's stop script.
