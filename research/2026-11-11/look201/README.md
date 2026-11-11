# look201: S2's crafting items and preview against Minecraft2.exe

**Question.** Are the crafting table's small egg, the huge turning cake beside the Create button and the wide torch preview the port's or the shipped game's?

**Answer.** The shipped game's: each slot and the result preview show the item's own `*Crafting.d3dmesh` unscaled, the preview stood on end by `ui_crafting_objConfirm`'s 90° turn; the exe's egg and cake match the port's in size and pose on the same drive.

**Docs.** docs/quirks/Q-ui-s2-crafting-item-sizes.md; docs/known-differences/KD-ep201-crafting-placement-pose.md.

**Files.**
- `bt_craft.py`: BeaconTown's crafting drive (`python3 bt_craft.py > bt_craft.json`).
- Port: `dart run tool/debug_run.dart <ep201 slice> --script=BeaconTown.lua --command="LogicSet('1 - Jump To Beacontown Freewalk', true)" --drive=bt_craft.json --out=<dir> --max=70 --window=1280x720 --cursor=0.5,0.5` in `mcsm_game`, then the player's `--route=<dir>/route.jsonl --capture=<out> --at=<t>`.
- Exe: `DRIVE=bt_craft.json research/2026-11-10/cw/run_debug.sh <worktree> <out> <name> "Beacon Town - Freewalk" 1300 10` under the S2 Wine lock; the exe's frames run 49 frames behind the port's on this drive (the drive's steps).
- `research/2026-11-10/cw/window_frames.txt` (`SCRIPT=window_frames.txt START=<frame>`): the same run capturing only from frame START, used for CaveWonders' placement frames (the caves drive, `START=4580`, every 3 frames).
