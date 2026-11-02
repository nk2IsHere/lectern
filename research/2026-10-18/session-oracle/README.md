# Session oracle: a capture's audio through FMOD 1.06

**Question.** Does `mcsm_audio`'s mix of a whole played stretch match what the game's FMOD 1.06 makes of the same commands?

**Answer.** It replays the commands the Telltale bridge sent (by 48 kHz frame) through the game's FMOD and writes a WAV to compare with our render; it measured the timelocked-waveform repeat and the EventInstance volume rule.

**Docs.** docs/formats/fmod-bank.md (the timelocked repeat; "The EventInstance volume is the master track's fader").

**Files.** `render_session.py`: commands apply at the first 1024-sample update at or after their frame; 3D events are placed around a listener at the origin; StopChannel follows the bridge's rule without the one-shot ring-out.

**Run.** A capture with `MCSM_AUDIO_SESSION=1` writes `audio_session.jsonl`; replay it with `packages/mcsm_audio/tool/session_levels.dart` (ours) and, in the bottle of `research/2026-10-10/sp3d/oracle/`, `python render_session.py <out.wav> <session.jsonl> <bank>… [--skip=<substring>] [--realtime]`.
