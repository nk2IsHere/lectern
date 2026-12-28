---
id: Q-ui-s2-inventory-timeout
title: The inventory stays hidden after a reticle choice until an item changes
where: Ep201 BeaconTown, Wink's bone (use_dog)
kind: faithful
added: 2026-11-11
evidence: [LOCAL Inventory.lua]
---

**Shipped behaviour.**
With `Inventory - Time Out` on (Inventory.lua sets it at start; only Build.lua and Crafting.lua turn it off), the inventory shows a new item for 5 s, and once a reticle choice hides it (`Inventory_Hide`), `Inventory_Show` brings it back only when an item changed since (`InternalShow`'s early return on `not mbChanged`).
So after the Pet / Give bone choice the bone does not reappear.

**Evidence.**
Inventory.lua's InternalShow: `if not mbInventoryVisible or mbCurrentlyShown or #mCurrentItems == 0 or not mbChanged and AgentGetProperty(kLogicAgent, kTimeOut) then return end`; the port runs this Lua unchanged, and the owner's run shows the bone's add (746.0 s), the hide with the choice (748.75 s) and no show after.

**Patch idea.**
Show the inventory while a reticle verb needs one of its items.
The mod Original Game Fixes corrects it: an inventory that a choice or a scene hid before its 5 seconds were over shows again after it.
