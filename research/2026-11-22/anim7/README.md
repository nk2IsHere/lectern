# Ep205 playtest snaps and Petra's face (#16, #34, #35, #39)

**Question.** What does Minecraft2.exe do where the owner's Ep205 run shows Petra's head snap upright (#16), Jesse slide across the dive's shot (#35), Petra's legs jump (#39) and Petra's lower face go black (#34)?

**Answer.** See docs/areas/s2.md (the owner's Ep203 and Ep204 playtests, animation and placement) and docs/formats/s2/chores.md ("Style idles", "Mirrored movers").

Outputs are game-derived and stay under `$MCSM_DATA/evidence/anim7`. A capture is kept as one archive, packed after its run with `python3.14 -I research/2026-12-02/evidence/evidence_zip.py pack <out dir>`.

**Files.**

- `exe_mouth.sh`, `mouth_every.lua`: a Minecraft205 debug start logging, every frame of a window, the agents' `Style Idle`, `Style Idle2`, `Speaker - Mouth Shape`, visible mouth meshes and controllers ("MW" lines); run from the worktree root inside `winelock.sh --s2 <name>`.
  Example: `KEYS="$(cat $MCSM_DATA/evidence/ep205/keysA.txt)" DRIVE=$MCSM_DATA/evidence/ep205/drive/ep205.json exe_mouth.sh $MCSM_DATA/evidence/anim7/oracle/s16 "Terminal Control Center" 10350 400 10 '{{"Petra","skM1_petra201"}}'`.
- `exe_pos.sh`, `pos_every.lua`: the same debug start logging, every frame a chore's controller (`ControllerFind`) plays, its time and the agents' world places and rotations ("PW" lines).
- `res_probe.dart`: research/2026-11-22/anim6/res_probe.dart with `--mouth=<skeleton stem>` (the agent's mouth shape and visible mouth meshes) and `--style` (its Style Idle keys); copy it under `packages/mcsm_game/tool/` to run it.
