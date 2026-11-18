---
id: Q-ui-s2-episode-more-options
title: S2's episode select shows "More Options" only for the episode the slot's latest save is in
where: S2 Episode Select (Menu_Episodes.lua), the legend under the carousel
kind: faithful
added: 2026-11-18
evidence: [LOCAL Menu_Episodes.lua Menu_Episodes_GenerateMoreOptions, Menu_Episodes_UpdateLegend] [LOCAL data/evidence/ui201b/sbs/d22_episode_previews.png]
---

**Shipped behaviour.**
The legend under the episode carousel shows "More Options" only when the selected episode has something to put in its popup.
`Menu_Episodes_GenerateMoreOptions` adds Restart only when the slot's latest save (`SaveLoad_GetLatestSave(SaveLoad_GetSlot())`) is of that episode, Uninstall only for episodes other than 1 where `MenuUtils_CanUninstall()` holds, Restore only on iOS.
`Menu_Episodes_UpdateLegend` (called from the carousel's `SelectElement` and `Populate`) suppresses `legendButton_moreOptions` when the list is empty.
So on PC, Episode 1 with a slot that has no Ep201 save ("Start Episode 1") shows three buttons: Previous Menu, Crowd Play On/Off, What is Crowd Play?; with an Ep201 save ("Continue Episode 1" or "Restart Episode 1") it shows the fourth.

**Evidence.**
The game's own Lua decides it, and the port runs that Lua: the side-by-side's exe and the owner's dump had an Ep201 save in their slot and show four buttons; the fixed frame's store had none, its button reads "Start Episode 1", and it shows three.

**Patch idea.**
None needed; to always show the button, let the popup offer Restart for every installed episode.
