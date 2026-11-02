---
id: Q-ep108-em-round-cannot-fail
title: Em always spares Jesse and joins; the rally speech and her rounds cannot fail
where: Ep108 adv_arenaWalls, env_arenaWalls_cs_emIsWithYou_3 (and env_snowyVillageNight's rally speech)
kind: story
added: 2026-11-02
evidence: [LOCAL]
---

**Shipped behaviour.**
Em always spares Jesse and joins.
The night before, the rally speech (env_snowyVillageNight `cs_rallySpeech`, `cs_timReal`, `cs_talkToEm`) can't fail; its choices only set flavour keys.
"Think about what WE have / Admiring Tim is pointless / I'll show you how to win" sets logic_game `2a26a6df6a2ba965`, read only in `cs_timReal`.
Em's round (choices node `ac50b39d1f1162b1`) sets `cce1fcbad20346d6` plus `8a389d403c69d853` or `8bb8ee47371a6582`; those keys only pick Em's line (env_arenaWalls conditionals `98202d8fb530546f`, `8a6af5f06763d970`; env_arenaWalls_battle `a0114b8cec334685`).
The arena round "Do what you gotta do / Don't do this, Em / You with us or not?" (choices node `7fc52490a3b5cec0`, `cs_justDirt_9–12`) joins `cs_emIsWithYou` on every branch.

**Evidence.**
The dialog flow read from the shipped dlogs (choices, logic keys and the conditionals that read them).

**Patch idea.**
Story mod: let the speech and Em's round fail (for example "I'm done helping you" plus a weak speech), so Em fights Jesse or stays out, and the walls battle, `cs_cavalryRescues` and the ending change.
