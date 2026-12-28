---
id: Q-ep204-admin-cabin-radar-sit-snap
title: Radar's seated body turns 5° in one frame while Jesse talks to him outside the Admin Cabin
where: Ep204 adv_underneathAdminCabin, env_underneathAdminCabin_use_radarExterior_2 at the end of env_underneathAdminCabin_bg_groupDisperses_1
kind: faithful
added: 2026-11-22
evidence: [ORACLE2 ep204 Admin Cabin debug start, Radar talked to]
---

**Shipped behaviour.**
`bg_groupDisperses_1` (12.03 s) starts as the group splits up and keys Radar's style to `skM1_idle_radarSitA`.
When it ends, 0.17 s after `adv_underneathAdminCabin_petraExterior` starts, his sit idle and his mood idles end with it, although the talk (`use_radarExterior_2`, which keeps him seated with `skM1_idle_radarSitFanRightFoot`) is still playing.
His root's rotation jumps from q(−0.097, 0.784, 0.126, 0.600) to q(−0.138, 0.782, 0.096, 0.600) between two frames, a turn of about 5°, and his body visibly shifts.
Minecraft2.exe does the same, to the same values, on the frame the sit idle ends (frames 1916–1917 of its run).

**Evidence.**
The exe's Admin Cabin debug start with Radar talked to (`$MCSM_DATA/evidence/anim5/oracle/acT`, the drive `anim5/drive/ac_talk.json`, `research/2026-11-22/anim5/ac_talk.lua`): Radar's root and pelvis every frame; the port's same debug start and drive (`anim5/port/acT`, `acT_probe.txt`) turns his root between the same two values at its bg end (43.52 s).
The exe's frames before and after beside the owner's Ep204 dump B3 (session B, 1724.43 and 1724.48 s): `anim5/sbs/b3_radar_exe_owner.png`.

**Patch idea.**
Keep Radar's sit idle while `use_radarExterior_2` plays (key `Style Idle2` SitA there again once the group chore ends), or let the group chore end before the talk can start.
The mod Original Game Fixes leaves it. The turn is five degrees and shows only when the talk starts in the last seconds of the group's walk.
