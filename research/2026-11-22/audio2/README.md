# Ep203 and Ep204 playtest sound against Minecraft2.exe

Question: do the owner's sound notes of the Ep203 and Ep204 playtests (a line too early in the maze, the ambience at Cell Xara's "that's so not good", loud footsteps in the maze's return, a muffled Next Time On, the log's missing events) differ from what Minecraft2.exe plays?
Answer: no; each is the exe's behaviour (docs/areas/s2.md "The owner's Ep203 and Ep204 playtests", sound; the quirks it links).

- `node_run.sh`, `node_run.txt`: an exe debug start, then a node of the scene's dialog (Game.lua's `Game_RunSceneDialog`), with the FMOD calls logged; `FIRST` switches to another project first (the 202 → 203 bank check). Run under the S2 Wine lock.
- `focus_run.sh`, `focus_run.txt`: a debug start left alone, with an event each time the reticle's focus or a useable's validity, hull distance or alpha changes (ReticleSelection.lua's own fields).
- `start_run.sh`, `start_run.txt`: a debug start, a Lua thread after some frames (Next Time On's `Menu_Stats_EndEpisodeContinue`), FMOD calls logged.
- `persist_run.sh`, `persist_run.txt`: whether a persistent (0x80000) chore key on maze-Jesse outlives the maze's reload as its return.
- `run_mix.sh`: an audio session (`route_audio.dart`) rendered through FMOD 1.09.04 with the given banks (research/2026-11-03/s2e1); `RENDER_ARGS=--realtime` paces it so streamed music plays.
- `spectra.py`: two renders of one session aligned, their level per second and their octave bands, printed and plotted.

Data and outputs stay in `$MCSM_DATA/evidence/audio2`.
