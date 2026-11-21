# E6: the renderer draws Enlighten

**Questions.** Does the port's GPU duster pass, run by the frame builder on the port's own moment shadow maps, give the exe's visibility words? And does the port's solve, given the exe's words, give the exe's maps?

**Answers.** Yes, within about 1 % of the bits in Cave Wonders for `light_ENV_P_TunnelPoint05`, the one light that frame gives a shadow layer in both (docs/formats/s2/enlighten.md "The renderer's contract").
In Ep204's Fred Town basement under Jesse's torch the exe's input job gets 0, 390, 0 and 16 visible points in the four systems where the port's pass gives 0, 390, 0 and 17, and the port's solve with the exe's words gives the exe's maps (irradiance sums within 1 %, fit scale 1.00–1.02); unshadowed it is 2.4× (system 1) and 3× (system 3) too bright.
With the radius untouched (`TORCH_NUDGE=0`) the exe runs the torch's pass at every update while Jesse walks: the light's frame update re-arms it.

**Files.**
- `plan_cave.sh`: the port's frame with the duster capture's lights, headless (plan_check.dart).
- `cave_dusters.py`: its replay's read-backs against the exe dispatches of `research/2026-11-03/s2h4/duster.sh` (`$MCSM_DATA/evidence/s2h4/duster/cap3/replay`).
- `torch_gdb.sh`, `torch.gdb`, `gdb_s2.sh`: Minecraft2.exe in the basement, the torch light's radius nudged each frame so its duster pass is due; logs the Enlighten update, each gathered light's duster gate (shadow object flags, layer) and each dispatched duster, and writes each read-back copy the update hands the input job to `out/rb_<object>_<call>.bin` (objects in system order).
- `torch_rdc.sh`, `rdc_enlmaps.py`: the same frame captured with RenderDoc and its four Enlighten maps (two-layer RGBA8 arrays) written out.
- `torch_solve.dart`: the port's solve of the torch light, unshadowed and with the exe's words, against those maps.

**Run.** `plan_cave.sh <worktree> <ep201 slice> <out>`, `mcsm_player --plan-replay=<out> --slice=<ep201 slice>`, `python3 -I cave_dusters.py <cap3 replay> <out>`.
`torch_gdb.sh <out>` and `torch_rdc.sh <out>` from the repo root under `winelock.sh --s2`, with the Ep204 frame dump's FRAME_* settings (research/2026-11-03/s2r/oracle/frame.sh); then `torch_solve.dart` as its header says, with the light's position and radius from `<out>/light.txt` and colour (1, 0.579, 0.133), the torch's colour (1, 0.78, 0.4) to the power 2.2.
