---
id: Q-ep201-freewalk-music-loud
title: BeaconTown's free-walk music comes in loud after the credits cue
where: Ep201 adv_beaconTown, env_beaconTown_cs_beginFreewalk_3 into the free walk
kind: enhancement
added: 2026-11-11
evidence: [ORACLE2 ep201 Beacon Town debug start through beginFreewalk_3] [ORACLE fmod109 cut6_music]
---

**Shipped behaviour.**
`env_beaconTown_cs_beginFreewalk_3` keys the music interface to `MUS_Beacontown_126_AB` (Section 3) at volume 0.3 with a 2 s fade, while `MUS_Beacontown_126_A_Credits` fades out.
The free-walk track at 0.3 renders about 13 dB louder than the credits cue under the dialogue before it (−24 against −37 dBFS RMS), about as loud as the lines.

**Evidence.**
The exe starts the same track at the same chore time and steps the same volumes (0 → 0.3 over 2 s, the credits cue 0.27 → 0 and stopped) [ORACLE2 data/evidence/audio201/oracle/bt_intro].
FMOD 1.09 renders the port's music commands for the playtest's moment within 0.5 dB of the port's mixer per 2 s window, and sample for sample (−81 dB residual) without the mix events [ORACLE fmod109 data/evidence/audio201/oracle/cut6_music*].

**Patch idea.**
The mod Original Game Fixes starts the track at 0.067, 13 dB lower, and lets it rise in even steps to its 0.3 within 20 s (`mods/fixes/chores.yml` and `s2/scripts/BeaconTown.lua`).
It is a fault of the mix and no choice of the scene: the game gives both tracks nearly the same volume, and only the recording of the second one is louder.
