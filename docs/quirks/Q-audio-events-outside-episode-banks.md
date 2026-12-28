---
id: Q-audio-events-outside-episode-banks
title: Sounds the episodes name that live only in another episode's banks, or in none, play nothing
where: Ep203 adv_prisonCellXara (cs_separated_1's two Prismarine stingers), adv_prisonMushRoom (drag_2); Ep204 adv_underneathFredTown (Kent's MUS_HowBright_132_Interior_A); Ep203–204 Nurm's NV_Nurm_Running_alt*; 14 chore sound resources (the maze's outerRing_11, the zombie mine, Fred Town's Blocco and bone, the key art and account chores); Ep205 adv_terminalControlCenter, the colossi's footsteps
kind: faithful
added: 2026-11-22
evidence: [ORACLE2 ep203 Prison Cell Xara cs_tunnelTalk2 → cs_separated_1, plain and after a switch from Minecraft202] [ORACLE2 ep205 Terminal Control Center, cs_deOp_5] [LOCAL banks, Master Bank.strings]
---

**Shipped behaviour.**
An S2 episode loads the banks of `_Project`, `Menu` and its own bank map only (`Minecraft20n`: 20n, 20n Music), so an event that only another episode's bank holds cannot start ([audio](../formats/telltale/audio.md) "Bank maps and load order").
Cell Xara's `cs_separated_1` keys `MUS_Prismarine_Stinger_GauntletReveal` (201 Music) and `MUS_Prismarine_Stingerloop_100_GauntletAttaches` (201 and 202 Music) on its music interface; the mushroom room's `drag_2` sits in 204's bank; Kent's emitter in Fred Town names 201 Music's `MUS_HowBright_132_Interior_A`.
`NV_Nurm_Running_alt`, `_alt1` and `_alt2` have paths in the strings bank but are in no shipped bank, and 14 chore sound resources name event Symbols that no bank or strings bank of the install holds.
Ep204's `fx_fireBlockFlames01`–`08` play an emitter whose event name is empty.
The Control Center's colossi step on a footstep bank whose event (`acea8617a8f7a1ad`, display name `/Common/205 Common/Colossus/Colossus_FS`) is in no bank and not in the strings bank; only `100+201 Common`'s `Colossus_FS` ships.
None of these sounds; the port's log names each (`no event …`, `unresolved sound event …`).

**Evidence.**
Minecraft2.exe starts every sound of `cs_separated_1` that the port starts, 34 in the same order and within a frame or two, and neither stinger, also when Minecraft202 was loaded before (`$MCSM_DATA/evidence/audio2/xara/separated_starts.txt`, `oracle/xara`, `oracle/xara202`); at Next Time On's key art it starts nothing for `13976c8aff5f760f` (`oracle/nto`).
Through Ep205's `cs_deOp_5` it starts the colossi's movement sounds and laugh and the characters' steps, and no colossus step (`$MCSM_DATA/evidence/ep205f/oracle/deop5`).
The banks' event GUIDs and the strings banks were searched for the rest (`mcsm ls s2 --glob='*.bank'`).

**Patch idea.**
Load the other episodes' music banks, so the stingers Cell Xara's cutscene was scored with play.
The mod Original Game Fixes gives the episodes the 249 of these sounds that their own scenes ask for and that another episode has, most of them in the recaps. Those that no bank of the season has stay silent.
