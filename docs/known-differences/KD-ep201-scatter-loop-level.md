---
id: KD-ep201-scatter-loop-level
title: S2's 5.1 scatter loops sound louder than FMOD 1.09 renders them
where: Ep201 adv_caveWondersTunnels `sfx_Spider_scatter_lp` (dump 37 of the 2026-11-11 playtest); the 8 S2 scatterer events with 5.1 tracks, a 5.1 master with a stereo-mode PAN and a stereo input bus
size: 8–11 dB per spawn on the loop alone; the playtest's window as a whole within about 1 dB
added: 2026-11-11
evidence: [ORACLE fmod109 ev/scatter*.wav, oracle/cut37_scatter.wav, data/evidence/audio201]
---

**Difference.**
`sfx_Spider_scatter_lp` alone at the same parameters renders at about −24 dBFS in the port and −34 dBFS in FMOD 1.09 (volume 1), per spawn as well as on average (peak −11.8 against −26.8 at volumes 1 and 0.5).
A plain multi of the same waveforms (`sfx_MC_spider_revamp1_Multi`) renders at the same level on both sides, and the master's stereo-mode PAN on a 5.1 input accounts for about 1.3 dB at most (rv51 and pan51 measurements).

**Evidence.**
FMOD 1.09 renders of the event alone and of the playtest's session cut to it; the port's renders of the same.
Not traced: the 1.09 scatterer's spawn level on 5.1 tracks.

**Status.**
Open; the scatterer's spawn path in 1.09 needs a trace.
