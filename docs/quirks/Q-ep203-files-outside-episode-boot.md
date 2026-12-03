---
id: Q-ep203-files-outside-episode-boot
title: Some chores and animations the episodes name are not in their boot, and Minecraft2.exe plays nothing for them
where: Ep203 adv_prisonHallway (Geoff's lluna_eyeLids_blink_add and skM1_mineCraftGMCrouch_shiftLeft_add in env_prisonHallway_cs_choseWeapon_2 and _return_cs_oxbloodReturns_11), adv_prisonMaze (fx_fireballGhast_explosion_10, adv_prisonMaze_return_quickBuild_choreplay_02, skM0_endermanGiant's idle skM0_idle_endermanGiantStandA); Ep204 adv_previouslyOnPrisonCellXara (adv_prisonCellXara_jesseChooses, adv_prisonCellXara_nurmChoice as Jesse's and Nurm's idles); every episode's end (ui_keyArt_aspectRatio)
kind: faithful
added: 2026-11-22
evidence: [ORACLE2 ep203 and ep204 boots, ResourceExists after the project switch] [LOCAL MC2 archives]
---

**Shipped behaviour.**
An episode mounts only its own resource set and the constant sets ([resdesc](../formats/telltale/resdesc.md) "Episode boot").
These files are named by the episode's scene chores, preload packages, props or Lua, but sit in another episode's archive or in none:

| file | archives that hold it |
|---|---|
| `lluna_eyeLids_blink_add.anm`, `skM1_mineCraftGMCrouch_shiftLeft_add.anm` | Minecraft201, 204, 205 |
| `skM0_idle_endermanGiantStandA.anm` | Minecraft204, 205 |
| `adv_prisonCellXara_jesseChooses.chore`, `adv_prisonCellXara_nurmChoice.chore` | Minecraft203 |
| `fx_fireballGhast_explosion_10.chore` (`_0` to `_9` ship), `adv_prisonMaze_return_quickBuild_choreplay_02.chore` (`_01` ships), `ui_keyArt_aspectRatio.chore` | none |

Minecraft2.exe cannot load them in those episodes, so the resource, the chore or the idle plays nothing, as in the port, whose log names each one once (`no clip …`, `… not in the slice`).

**Evidence.**
After `SubProject_Switch` to Minecraft203, `ResourceExists` answers false for the first three rows' Ep203 files, for `fx_fireballGhast_explosion_10.chore`, `adv_prisonMaze_return_quickBuild_choreplay_02.chore` and `ui_keyArt_aspectRatio.chore`, and true for `fx_fireballGhast_explosion_9.chore` and `adv_prisonMaze_return_quickBuild_choreplay_01.chore`; after the switch to Minecraft204 it answers false for the two cell chores and the key art chore and true for the Lluna blink and the giant enderman's idle (`data/evidence/anim2/oracle/boot_files.log`).
`mcsm ls s2 --all-copies` lists the archives above.
What the owner saw beside these log lines (Lluna's face in Ep204's recap, the ghasts in the maze) has causes of its own: the look-at fix in [chore-mixing](../formats/telltale/chore-mixing.md) and [Q-ep203-ghasts-snap-to-walk-boxes](Q-ep203-ghasts-snap-to-walk-boxes.md).

**Patch idea.**
None: the data is the shipped game's.
