# The recap at the wall clock

Question: does Ep201's recap run behind the shipped game in real time, and where does the time go?

Answer: Minecraft2.exe's game time keeps up with the wall clock through the whole recap: from the recap's open to Lukas's fifth line its wall time is within 0.1 s of its game time, and its only long frames come in the blocking load before the open.
The player lost wall time on its first frames of the scene (the S2 renderer's first loads and pipelines, 4.7 s, while the disclaimer runs) and on cuts to agents it had not drawn yet (0.2–0.5 s each), each frame's dt clamped at 0.1 s as the exe's is.

- `recap-realtime.txt`: the S2 harness script. The menus run at the fixed dt; from just before Episode 1's Start the exe runs at the wall clock (`dt 0`), every frame emits its dt, and the harness's frame marks (`trace`, wall clock per frame) are fetched every second.
  Under `winelock.sh --s2`: `OUT=<dir> VMD=<name> SLOT=<name> dart tools/oracle/harness.dart --season=2 run research/2026-11-09/delay/recap-realtime.txt`, then `fetch C:/mcsm/oracle/harness/<name> <dir>/vm`.
- `realtime.py exe <OUT> <vm>/<name>/events.jsonl` prints the recap's events with their game and wall times since the open, and the long frames.
- `realtime.py player <profile dir> <run dir>` does the same for a player run with `--profile` (`--start=episode --choices=A --autopilot=on --saves=off --until=75`).

Docs: [areas/s2.md](../../../docs/areas/s2.md) (the recap's open items), [areas/perf.md](../../../docs/areas/perf.md).
