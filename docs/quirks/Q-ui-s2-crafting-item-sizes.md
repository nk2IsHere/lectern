---
id: Q-ui-s2-crafting-item-sizes
title: S2's crafting table shows the egg small, and the result preview stands each item on end and spins it at its own size (a huge cake, a thick torch)
where: S2 crafting (Ep201 BeaconTown's table: the pumpkin pie and the cake; CaveWonders' table: the torch)
kind: faithful
added: 2026-11-11
evidence: [ORACLE2 ep201 BeaconTown free walk, crafting drive look201 bt2] [ORACLE2 Cave Wonders, cw2 craft_154] [LOCAL Crafting.lua, ui_crafting.scene, the *Crafting meshes]
---

**Shipped behaviour.**
A slot on the table shows the item's own `*Crafting.d3dmesh` through the slot agent's `D3D Mesh` (Crafting.lua's SetD3DMeshOnAgent), with no scale of its own: `obj_eggCrafting201` is 0.27 × 0.30 where the coal, sugar, wheat and stick meshes are 0.75–0.94 wide, so the egg is a small dot in its slot.
When the table holds a recipe, the same mesh goes onto `ui_crafting_objConfirm` beside the Create button; that agent hangs under `ui_crafting_objPreview` turned 90° about X, so a mesh modelled lying flat (top up) shows its top to the camera and turns about the screen's vertical.
The cake's mesh is 0.94 × 0.5 × 0.94, so the preview is a cake top as tall as the Create button and wider than it, its sides and frosting sweeping round as it turns; the torch's is 0.125 × 0.125 × 0.625, the held torch's own width, so it shows one or two faces wide as it turns.

**Evidence.**
The same drive on both sides (BeaconTown's free-walk debug start, the cake's items added, `use_craftingTable` run, the pie's egg laid alone, then the cake laid; `research/2026-11-11/look201/bt_craft.py`, the exe's through `research/2026-11-10/cw/run_debug.sh`): the exe's egg and cake preview match the port's in size and pose (`$MCSM_DATA/evidence/look201/sbs/egg_bt.png`, `cake_bt.png`, exe | port; the frames in `oracle/bt2` and `port/bt1cap`).
The cake's turn reaches the same faces on both sides a few frames apart (the drive's frames differ by when the confirm shows).
The torch preview at CaveWonders' table on the torch recipe is as wide in the exe as in the port (`$MCSM_DATA/evidence/look201/sbs/torch_cw.png`: exe | port from `$MCSM_DATA/evidence/cw2/sbs/craft_154.png` | the owner's dump 45 frame, its torch at another point of the turn).

**Patch idea.**
Scale each preview to a common height in Crafting.lua (Render Global Scale on `ui_crafting_objConfirm` by the mesh's bounding box), and the egg's slot mesh by its size against the others.
The mod Original Game Fixes corrects the sizes: a small item is at least 0.6 of a slot long, and the item beside the button has one length.
The pose of the preview stays.
