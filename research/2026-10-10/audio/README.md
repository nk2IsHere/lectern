# FMOD Studio 1.x banks: event model, strings bank, Vorbis setups

**Question.** Can every metadata chunk of S1's FMOD Studio 1.06 banks be decoded exactly, and what does a Vorbis setup packet depend on?

**Answer.** Yes: the parser decodes all 30 S1 banks (FileVersion 0x3F) field by field, consuming every chunk exactly; `packages/fmod_bank` is the Dart port.
A setup packet carries no sample rate: the regenerated setups' (channels, rate, quality) only record where libvorbisenc emits that packet.

**Docs.** docs/formats/fmod-bank.md (event model, [LOCAL]); docs/formats/audio.md ("A setup packet carries no sample rate").

**Files.**
- `fev_events.py`: the deterministic event-model parser (strings banks through `stdt_layout.py`).
- `stdt_layout.py`: the STDT (strings bank radix tree) parser.
- `fev/summary_s1.txt`: the per-bank chunk census the parser printed; `packages/fmod_bank/test/events_gamedata_test.dart` and `model_gamedata_test.dart` check their counts against it.
- `setup_rates.py`: which sample rates make libvorbisenc emit each recorded setup.

**Run.**
- `python3 -I fev_events.py <bank or dir> [out dir]` (banks extracted with `mcsm cat`, kept under `$MCSM_DATA`).
- `python3 -I setup_rates.py packages/fmod_bank/tool/gen_vorbis_setups.py packages/fmod_bank/lib/src/vorbis_setups.g.dart` (no game data).
