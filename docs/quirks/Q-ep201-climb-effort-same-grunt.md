---
id: Q-ep201-climb-effort-same-grunt
title: Male Jesse's climbing grunt is the same recording at each of the four climbs
where: Ep201 adv_caveWonders, env_caveWonders_choredMovement_keepClimbing_1 (the climb after Colossus's whisper)
kind: faithful
added: 2026-11-17
evidence: [ORACLE2 ep201 Cave Wonders debug start, the climb: data/evidence/cw/oracle/x2 frames 7440–7670] [LOCAL keepClimbing_1.chore, Common bank's NV_Jesse_Effort_Light]
---

**Shipped behaviour.**
The chored climb keys `audio_eventEmitter_jesseNV`'s `Sound Event Emitter - Play` false then true four times (at 1.02, 3.06, 4.47 and 6.50 s of the chore), one per block climbed, with Event Name `NV_Jesse_Effort_Light` and Volume 0.517; each rising edge starts the event again.
The event has two tracks crossfaded by `logic_genderSFX`: female Jesse's is a multi of four `NV_FemaleJesse_EffortLight` takes picked at random, male Jesse's (`logic_genderSFX` 1) a single waveform, so male Jesse grunts the identical take four times in seven seconds.

**Evidence.**
The exe starts `NV_Jesse_Effort_Light` four times during the climb, with `logic_genderSFX` 1 and volume 0.517, between the same body pats, footsteps and whispers as the port's run of the owner's route (both at about 1.1, 3.2, 4.5 and 6.6 s after the climb starts) [ORACLE2 `$MCSM_DATA/evidence/cw/oracle/x2/vm/cwx2/events.jsonl` frames 7474, 7535, 7577, 7639; port `$MCSM_DATA/evidence/playfix/session10.jsonl`].
The male track's single instrument and the female track's four-entry multi are in the Common bank's event model [LOCAL].

**Patch idea.**
Give the male track a multi of Jesse's other effort takes (`NV_Jesse_Effort_*`), as the female track has.
The mod Original Game Fixes gives the second to the fourth climb other efforts of the male Jesse, `NV_Jesse_Effort_Struggle_multi` and `NV_Jesse_Effort_Medium`.
