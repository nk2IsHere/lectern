# FMOD leftovers (2026-10-18): polyphony, cone angle, chorus, property 9

Oracle runs for plan `docs/superpowers/plans/2026-10-18-open-items.md` Task C. Results are in `docs/formats/fmod-bank.md` ("Polyphony", "Property 9", "3D events", the chorus paragraph). The bottle and banks are the SP3d oracle's (`research/2026-10-10/sp3d/oracle/README.md`); everything game-derived stays off-repo.

- `render_poly.py` (copy it into the bottle's `C:\mcsm`): starts several instances of one event (`--starts=t[:volume],…`), logs each instance's playback state as it changes, and with `--chanlog` the low-level channels (index, position, audibility); `--marker=<event>` starts a second event at t = 0 as an onset reference for aligning the WAV; `--maxch=` sets Studio's channel count (the game's is 128).
- Synthetic events come from patched banks: `dart run packages/fmod_bank/tool/patch_bank.dart <in> <out> <guid>.<field>=<value>…` (an EVTB's `maxPolyphony`/`polyphonyLimitBehavior`, an instrument's INST fields, a scatterer's SPIB fields, `<owner guid>#<property>.minimum`/`maximum` for a modulator). `packages/fmod_bank/tool/event_json.dart <bank> <strings bank> <text>` prints an event's resolved model from any bank.
- `render_3d.py` (sp3d) takes `--banks=a.bank;b.bank` for events outside 101 (the cone-angle event is in `103.bank`).
