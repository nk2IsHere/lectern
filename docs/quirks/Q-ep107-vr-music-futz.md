---
id: Q-ep107-vr-music-futz
title: The headset's leaking VR music keeps playing in the lab shots of the zombie-view sequence
where: Ep107 adv_badlandsTownExcavated, env_badlandsTownExcavated_cs_Enter_*
kind: faithful
added: 2026-11-01
evidence: [ORACLE ep107 adv_badlandsTownExcavated cs_Enter]
---

**Shipped behaviour.**
The VR music `mus_VR4sectionDistance` is one event on `audio_music_VR`, an emitter in Harper's lab next to Jesse (1.16, −0.52, −191.11).
Its two tracks are crossfaded by FMOD's automatic Distance (99 → 100 m): a mono "futz" mix (the music leaking from the headset) near the emitter and the full stereo mix far from it.
The cutscene cuts between the town as the zombie sees it (camera about 322 m away: full music) and the lab (camera about 4 m away: the futz mix keeps playing).
The exe starts the event once at the scene start and never stops it or changes its volume through the whole 118 s sequence.

**Evidence.**
Wine harness from the "Town Excavated - Freewalk" debug start: cameras and emitter where the port has them to the millimetre.
The game's FMOD 1.06 plays the futz mix at 4.3 m (−32 dB here) and the full mix at 322 m (−26 dB); the port does the same.

**Patch idea.**
Silence or duck the futz track in the lab shots, or let the music stop when the view is back in the lab.
The mod Original Game Fixes silences it: the music fades out over 0.15 s as the view goes to the lab and is back 0.1 s after the first frames of the town.
