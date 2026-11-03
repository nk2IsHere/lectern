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

## CancelChoices [EXE2 0x140d23a48, 0x14079a9c0, 0x14079abf0, 0x140658c70]

- `DlgNodeInstanceCancelChoices`' vtable is 0x140d23a48 and its update 0x14079a9c0.
- In execute mode (1) it counts the execution, takes its node through a dynamic cast (0x14079abf0) and posts a message about its dialog instance with 0x140658c70 (two Symbol keys at 0x14113c9a8 and 0x14113c9b0, the instance's id, the queue at 0x1410bcb80); then it finishes with status 3.
- In evaluation mode (3) it only counts; in mode 2 it does nothing.
- The update does not read `mCancelGroup`.
- S2's `Dialog.lua` registers a node-begin callback for "cancel choices" (`Dialog_OnCancelChoicesBegin`, then `Callback_DialogOnCancelChoicesBegin`), which `DialogChoices.lua` handles in `Dialog_OnCancelChoice`. [LOCAL S2 Lua strings]
- Who reads `mCancelGroup` and what the posted message does are open; they belong to S2 playback. [INF]
