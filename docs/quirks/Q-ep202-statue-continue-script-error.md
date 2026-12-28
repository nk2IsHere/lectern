---
id: Q-ep202-statue-continue-script-error
title: A Continue of Ride A after the spider statue is finished raises a script error in Build.lua, which only stops the statue's completion from running again
where: Ep202 adv_wonderlandRideA, any Continue or checkpoint reload with "2 - Completed Statue" set and the player's finished statue in the save slot
kind: faithful
added: 2026-11-20
evidence: [ORACLE2 ep202 Wonderland Ride A (Petra) debug start, the statue's free build finished through Build.lua, a checkpoint at cs_allHellBreaksLoose and SaveLoad_AutoLoad]
---

**Shipped behaviour.**
On a load with the statue complete, `WonderlandRideA()` sets the statue's `Free Build - Load`, and Build.lua's scene-start callback loads the player's build from the save slot.
Each block it makes raises `Free Build - Number of Blocks`; the statue's key callback (`OnBlocksChanged`, WonderlandRideA.lua) runs as a thread of its own at each flush, and once the blocks match the design it calls `Build_OnComplete` with no free build open.
`SaveData` then indexes a nil build agent (`build.lua:745`, in `UpdateProp`), and that thread ends there: `cs_spiderHeadCompleted` is not run again, and the script error is the only trace.
The scene-start callbacks are not touched: QuickTimeEvent.lua's, Build.lua's and StruggleQTE.lua's all run, in that order, as they do on a new game.
With the designer's completed data instead (a slot without the player's build) the blocks never match at a flush and nothing is raised.

**Evidence.**
In Minecraft2.exe and in the port, on the same steps (`research/2026-11-20/ep202k/cb2.txt` with `driver.lua`; exe `data/evidence/ep202k/exe/cb2`, port `runs/tw1`): after the load the three callbacks' started flags turn true two frames in; one frame later the block-count callback runs 14 times, the last with the build matching, `Build_OnComplete` is entered and never returns, and no scene dialog follows.
The port's traceback names the key callback's thread (`UpdateProp` ← `SaveData` ← `Build_OnComplete` ← WonderlandRideA.lua's `OnBlocksChanged`), and the same continue from a player-made save (`runs/k1`, `k5u`) gives the same.
A callback that raises inserted after Build.lua's stops the loop in both: StruggleQTE.lua's never runs (exe `cb2`'s second load, port `runs/k2`), so an error inside the loop would cut off what follows it, as the owner's free-build case did; this one is not inside it.

**Patch idea.**
None needed: the error stops only a rerun of a cutscene the save is already past.
The mod Original Game Fixes takes the error away: a build is finished only while it is open.
