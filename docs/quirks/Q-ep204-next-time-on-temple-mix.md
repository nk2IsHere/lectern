---
id: Q-ep204-next-time-on-temple-mix
title: Next Time On's music and sounds sound muffled
where: Ep204 adv_nextTimeOnMC204, env_nextTimeOn_cs_nextTimeOn_1
kind: faithful
added: 2026-11-22
evidence: [ORACLE2 ep204 Next Time On debug start, past the stats screen] [ORACLE FMOD 1.09.04 render of the port's session]
---

**Shipped behaviour.**
Next Time On starts the `Reverbs/TempleExt` snapshot, sets the SFX and Langs mix events' Snap Reverb to −10 and −20 and crossfades the credits' `MUS_JackShanty_080_A` into `MUS_Admin_088_Vos_A`; the scene's sound has a spectrum that falls from 250 Hz.

**Evidence.**
The exe's FMOD calls at the scene are the port's: the same snapshot, the same parameters and the same fades on the same frames (`$MCSM_DATA/evidence/audio2/oracle/nto`).
The port's session of the scene renders through FMOD 1.09.04 as through the port's mixer, within 0.1 dB in every octave band from 62 Hz to 16 kHz over 14–35 s (`$MCSM_DATA/evidence/audio2/b11/nto204_levels.png`).
The owner's run reaches the scene with the same mix-event values as the debug start (`b11/owner_session.jsonl`, from the run's snapshot with the bridge's state resynced).

The reverb is not the cause.
Without the snapshot and both sends the port's mix is at most 0.6 dB lower, at 63 Hz between 10 and 15 s, and within 0.2 dB in every other octave band up to 16 kHz over 9–30 s [LOCAL].

**Patch idea.**
None, as the cause is not known.
