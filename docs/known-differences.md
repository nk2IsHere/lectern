# Known differences from the exe

Small differences between the port and GameApp.exe that were found by frame comparison, not reported from play, and are deliberately not being chased (user, 2026-10-31: "there is nothing we can do about being just a bit different"; [docs/memory/feedback-stop-residual-chains.md](memory/feedback-stop-residual-chains.md)). An entry goes back to an agent only if the user reports it or it is visible in normal play. Proven-faithful behaviour and deliberate changes live in [docs/mods/README.md](mods/README.md), not here.

| Scene, moment | Difference | Size | Evidence |
|---|---|---|---|
| Ep105 adv_skylandTownDestroyed, amb_timerSurviveFirstBlaze_1 ~3.13–3.17 s | Blaze burn flame outline slightly shorter than the exe's, with the idle phase aligned | Blaze-region mean diff 9.3–11.8 (main was 15–17) | `data/work/fx4/sbs/item2_blaze_burn_exeAligned_main_fix.png` (fx4) |
