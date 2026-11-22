# The owner's Ep203 and Ep204 graphics notes against Minecraft2.exe

Question: what does the exe draw at each moment the owner marked (motion blur smears, the radial blur's "vignette", the dark enderman reveal, the cabin's glass and window panes, the journal's text, the peek labels)?
Answer: in docs/areas/s2.md "Episode 203" and "Episode 204", the owner's playtest, graphics; the traced facts in docs/formats/s2/frame.md "Which post passes run".

- `moment.txt`, `moment.sh`: a debug start, then a chore of the scene played from Lua (PLAY) once READY holds and SETTLE frames more, COUNT frames stepped at 1/30 s with the back buffer every EVERY and the chore's time, and POST's answer; under the S2 Wine lock.
- `moment_drive.py`: the same Lua as a drive for the port's `debug_run.dart`, so the port's route plays the same chore at the same point; its frames come from the player's capture at the chore's start plus the chore time.
- `keys_window.txt`, `run_window.sh`: research/2026-11-20/ep203's driven debug start capturing only from frame START on (the maze's exit, the recap's Spire shots, Cell Xara's peek).
- `dump_material_keys.dart`: one material's Mesh pixel shaders at every key, translated, with the slicer's surface, for research/2026-11-07/s2native/diff/sweep.py.

Frames, runs and side-by-sides stay in `$MCSM_DATA/evidence/look2`.
