---
id: Q-ep108-hadrian-deal-lines-only
title: Accepting Hadrian's deal changes only lines; Jesse never throws a match
where: Ep108 adv_snowyVillagePalace to adv_arenaWalls, Hadrian's deal
kind: story
added: 2026-11-02
evidence: [LOCAL]
---

**Shipped behaviour.**
env_snowyVillagePalace choices node `435818c100b3133c`, "Not a chance. / You have a deal." (`cs_collateralPrisoners_19` / `_18`; hidden timeout `_29`), sets logic_game `16499d7068504d5a`, true only for "You have a deal" (`Notification_ShowChoice("choice_hadrian")`).
Accepting changes lines only: the key is read in env_snowyVillageNight `cs_friendsBeat` and `cs_planTime`, and in env_arenaWalls (conditionals `5aabab07ae496589` and `fa8afc4e0f813a7e`, the announcers and `cs_oldBuildersRollOut`).
Jesse never throws a match; the story and ending are the same either way.

**Evidence.**
The dialog flow read from the shipped dlogs (choices, logic keys and the conditionals that read them).

**Patch idea.**
Story mod: a "play along" path; take the deal, deliberately lose the walls, and branch into a new ending (Jesse in the mines, his friends sent home).
