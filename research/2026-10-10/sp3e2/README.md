# Specular band fit

**Question.** How does GameApp.exe turn a triangle set's specular power into the banded toon specular factors?

**Answer.** It fits sat(x·A + B)² as the minimax fit of x^(P/4) on [0, 1] (a line through (1, 1) touching the curve at a bisected point) and sets ToonThreshold = 0.5^(4/P) [EXE 0x668ce0 → 0x668ba0 → 0x668760].

**Docs.** docs/formats/visual.md (banded specular).

**Files.** `specfit.py`: the port of the fit; `packages/mcsm_look/lib/src/specular.dart` follows it line by line and `packages/mcsm_look/test/specular_test.dart` checks against it.

**Run.** `python3 -I specfit.py <P> [P …]` (no game data).
