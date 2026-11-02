# FMOD leftovers: polyphony, property 9, scatterer pitch, chorus

**Question.** How does FMOD 1.06 apply an event's polyphony limit, the multi-instrument property 9, a scatterer's pitch envelope and the chorus DSP?

**Answer.** Measured with the game's own FMOD 1.06 on patched copies of the banks; the results are in docs/formats/fmod-bank.md ("Polyphony", "Property 9", "3D events", the chorus paragraph).

**Files.** `render_poly.py` (copy it into the oracle bottle's `C:\mcsm`): starts several instances of one event (`--starts=t[:volume],…`) and logs each instance's playback state as it changes; `--chanlog` logs the low-level channels, `--poslog` every playing channel's PCM position per 1,024-frame update (a sound's playback rate per block), `--marker=<event>` starts a reference event at t = 0 for alignment, `--maxch=` sets Studio's channel count (the game's is 128).

**Run.** In the bottle of `research/2026-10-10/sp3d/oracle/`.
Synthetic events come from patched banks: `dart run packages/fmod_bank/tool/patch_bank.dart <in> <out> <guid>.<field>=<value>…`; `packages/fmod_bank/tool/event_json.dart <bank> <strings bank> <text>` prints an event's resolved model.
`render_3d.py` takes `--banks=a.bank;b.bank` for events outside 101.
The chorus was compared with `render_dsp.py` against `packages/mcsm_audio/tool/render_dsp.dart`.
