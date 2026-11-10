# S2 dialog nodes: CancelChoices and StoryBoard

S2's dialogs add two node classes S1's do not serialize, `DlgNodeCancelChoices` and `DlgNodeStoryBoard`.
Their layouts are in [dlg](../telltale/dlg.md); our flow form is in [flow](../port/flow.md).

## Where they are [LOCAL]

- `DlgNodeCancelChoices` is in 4 S2 dlogs (`env_beaconTownTwisted_return`, `env_orderHallTreasureRoom`, `env_underneathRoad`, `env_wonderlandHub`), once each, all with `mCancelGroup` 1.
- `DlgNodeStoryBoard` is only in `env_rivalTown.dlog`, once, at the end of its chain.
- The `.dss` schema groups are 15 for CancelChoices and 18 for StoryBoard, the same numbers as their node-callback types ([data files](data-files.md) "`.dss`").

## StoryBoard [EXE2 0x140d26b78, 0x1407ac820, 0x1407ac4d0]

- `DlgNodeInstanceStoryBoard`'s vtable is 0x140d26b78; its update (0x1407ac820) is the same code as Marker's (0x1407ac4d0): run the node prologue, count the execution in modes 1 and 3, and finish with status 3.
- `mStoryBoardImage` is a Symbol the update never reads, a picture for the dialog tool. [INF]

## CancelChoices [EXE2 0x140d23a48, 0x14079a9c0, 0x14079abf0, 0x1402a6ab0, 0x140658c70, 0x140658b60, 0x1404f59f0]

- `DlgNodeInstanceCancelChoices`' vtable is 0x140d23a48 and its update 0x14079a9c0, which starts with the visibility prologue as most kinds do.
- In execute mode (1) it counts the execution, takes its node through a dynamic cast (0x14079abf0) and its dialog instance (0x1402a6ab0), and cancels that instance's choices (0x140658c70); then it finishes with status 3.
- The cancel (0x140658c70) clears the instance's `dlg active instance choices` and `dlg pending instance choices` values: 0x140658b60 takes the instance's property set and clears the key, for each of the two Symbols, the globals 0x14113c9a8 and 0x14113c9b0 that static initialisers make from those strings (0x1400388f0, 0x140038910). [EXE2 0x140658c70, 0x140658b60, 0x14113c9a8, 0x14113c9b0, 0x1400388f0, 0x140038910]
- It then runs the choices-changed callbacks with the instance's id: 0x1410bcb80 is that callback list (fired through 0x140324ee0), not a message queue, and the earlier reading of a posted message keyed by the two Symbols was wrong. [EXE2 0x1410bcb80, 0x140324ee0]
- Only `DlgAddCallbackChoicesChanged` (0x1404f59f0) adds to that list, and no S2 script calls it. [LOCAL S2 Lua]
- In evaluation mode (3) it only counts; in mode 2 it does nothing.
- The update does not read `mCancelGroup`; who does is not traced. [INF]
- S2's `Dialog.lua` registers a node-begin callback for "cancel choices" (`Dialog_OnCancelChoicesBegin`, then `Callback_DialogOnCancelChoicesBegin`), which `DialogChoices.lua` handles in `Dialog_OnCancelChoice`: the dialog UI takes the choices down from Lua. [LOCAL S2 Lua strings]

## Run-time differences from S1 [EXE2] [ORACLE2 ep201 BeaconTown cs_Enter, Rival Town]

- A Wait's time condition laps QueryPerformanceCounter (the instance keeps the count it started at), so it counts wall time where the engine's dt is fixed; at play speed the two agree ([exe](exe.md) "Wall-clock delta").
- A Jump to the parent (target class 3) lands after the node that owns the child chain, whatever the child's `mParent` names; S1's GameApp.exe follows `mParent` ([dialog-runtime](../telltale/dialog-runtime.md) "Target"), and the two differ only for children copied from another choices node, which keep their old link:
  - `mParent` naming no node of the dialog: BeaconTown's farewell choices' post-choice child; the exe plays `env_beaconTown_cs_Enter_12` in the frame the choice's child chain ends.
  - `mParent` naming another node: the rival treasure room's first sneak-talk choices (`env_rivalTownTreasureRoom`, node `dec015ba548fdbe3`), whose children and post-choice child link to `cs_treasureRoom`'s choices (`e637b8a3658fb245`); after "This is so sad." the exe plays `env_rivalTownTreasureRoom_cs_sneakPetraTalk_7` 251 frames after `_3` started (the owner's Idle and 1 s Wait skipped), where following `mParent` ended the dialog in a free walk with nothing to use [ORACLE2 ep201 Rival Town, `$MCSM_DATA/evidence/rest/oracle/rt`].
  - These two are Ep201's only children under a class 2 or 3 jump whose link and owner differ, and S1 has none [LOCAL]; class 2 is taken to resolve the same way [INF].
