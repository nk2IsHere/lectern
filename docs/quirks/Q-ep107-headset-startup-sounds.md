---
id: Q-ep107-headset-startup-sounds
title: The VR stand's plates light up without a sound of their own
where: Ep107 adv_labMesaInterior, env_labMesaInterior_use_pressurePlate_3
kind: enhancement
added: 2026-11-01
evidence: [ORACLE ep107 env_labMesaInterior_use_pressurePlate_3]
---

**Shipped behaviour.**
The headset startup's sounds are the power hum fading out (`sfx_helmet_power_hum_lp`, stopped at chore 6.4 s), `sfx_headset_boot_swtnr` (5.74 s) and `sfx_headset_boot_success` (5.81 s), after the pick-up, handling and wear foley.
Nothing else plays, not even a low-level channel.
The plates lighting up 2.5 s after the boot sounds start have no sound of their own.

**Evidence.**
Wine harness event stream, and gdb on `System::playSound` (no call in the chore).
The port posts the same events at the same chore times; its render matches the game's FMOD 1.06 render of the same commands within 0.3 dB per second (boot sounds peaking at −14.4 dB in both).

**Patch idea.**
The option Headset Sounds of Story Mode Extras plays three sounds of the bank of Ep107 that no scene uses.
`sfx_headset_piston_hvy_swtnr_01` starts the stand a second before the boot sound, and a light one comes with the lamps in
each of the two shots that show them go on. All plates light at once, as they are one mesh.
