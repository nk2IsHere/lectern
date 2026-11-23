---
id: Q-dialog-run-heap-order
title: A dialog run made inside the dialog update starts in that update or the next by where the heap puts it
where: S2, every DlgRun a node's script makes (Game_RunDialog, Game_RunSceneDialog, a scene swap's Game_StartScene): Ep201's tunnels (bg_spiderFight2), the new game's cs_Enter2, the alley's cs_atTheDoor, the night treasure room's cs_enter and bg_radarRamble, Ep202's hub (bg_radarRambles), Beacon Town's pagoda station after cs_pagoda_6 and cs_pagodaBuild_3
kind: faithful
added: 2026-11-23
evidence: [EXE2 0x1406537b0, 0x1406554b0, 0x140651960, 0x14003fa00, 0x14004e740, 0x14004e2c8] [ORACLE2 ep202 Wonderland Hub, ep201 new game, Beacon Town Alley, Order Hall Treasure Room Night and Cave Wonders Tunnels debug starts: ep202x/oracle/dlghub2, dlgng2, alh; ep201b/oracle/tuA, tuB, btA, btC]
---

**Shipped behaviour.**
Minecraft2.exe keeps the running dialog instances in a `std::set` of instance pointers, ordered by address (the insert 0x1406554b0 compares the pointers unsigned).
The executor pass (0x1406537b0) walks that set in place, taking each node's in-order successor after stepping it, so an instance a node's script adds while the pass runs is stepped in the same pass when its address is above the instance being stepped, and at the next update when it is below.
A Lua `DlgRun` makes its instance with `operator new(0x108)` (0x14003fa00), which is `HeapAlloc` on the engine's private heap (`HeapCreate(0, 0, 0)`, 0x14004e2c8), so the order follows the heap's free blocks at that moment: the same script can start its dialog's first chore a frame apart from launch to launch and from machine to machine (Windows' low-fragmentation heap hands out blocks of a size class in no fixed order).

**Evidence.**
The set, its insert and the pass are traced in the exe; under the Wine oracle five of the six traced runs started a frame later and the night treasure room's `bg_radarRamble` in the same update.
Two launches of the same drive through Beacon Town's errands (`btA`, `btC`) enter the pagoda's station mode after `cs_pagoda_6` and after `cs_pagodaBuild_3` in the cutscene's last frame in one and a frame later (a frame of Navigate between) in the other; the port's frames are the first launch's.
The binding passes the "step now" flag 0 (0x1404f60f6); only a Parallel node's elements and the nested runs of 0x1409403f0 step their new instance inside the run call.

The port's `mcsm_flow` manager steps its instances in id order, so a run made during the pass always steps in that pass: one of the two outcomes the exe shows, the one it shows when the heap gives the new instance a higher address.
A comparison with the oracle can show such a dialog's first node a frame apart; that frame is the exe's heap, not a timing difference of the port.

**Patch idea.**
Run a dialog made during the update at the next update always (or always at once), so every launch starts it on the same frame.
