---
id: Q-ui-s2-reticle-verb-gap
title: S2's stacked reticle verbs have gaps between them, and the reticle in a gap drops the target and its verbs
where: S2 reticle choices with several verbs (Ep201 BeaconTown, the slime dive's Bellyflop, Swan Dive, Double Twist)
kind: faithful
added: 2026-11-11
evidence: [EXE 0x81a560, 0x81a520, 0x81a540] [LOCAL Reticle.lua, ui_reticle.scene]
---

**Shipped behaviour.**
On PC a verb is chosen by clicking with the reticle on its label; a click on the object itself chooses nothing (Reticle.lua's Reticle_OnMouseLDown looks only for the verb icons).
The verb icons stand 0.5 apart in the reticle scene and each picks over its Extents box, ±0.22 high, so there is a strip between two labels that is no icon's.
While the reticle is in that strip and off the object and the expand box (`ui_reticle_expandDefaultParent`), Reticle_KeepSelection fails, the selection drops and the verbs hide; the pan camera keeps moving the object and its labels under a still reticle, so a reticle resting on a label's edge can fall into the strip.

**Evidence.**
The owner's dump 25 (`$MCSM_DATA/runs/20261111-014924`, the slime dive, 1175–1181 s) replayed headless: the click at 1175.66 s had the reticle on the slime blocks, not a label; at 1177.5 s the reticle (0.6989, 0.6437) sat on the bottom edge of Double Twist's box, by 1177.6 s the labels had moved 0.001 up and the reticle was in the strip, so the verbs were gone at the click of 1177.84 s; the click at 1180.88 s on Swan Dive chose it (`$MCSM_DATA/evidence/ptr201/d25/probe2.out`, `probe2.lua`).
Picking takes the Extents keys as they are ([agents](../formats/telltale/engine-api/agents.md) "Picking"); no text layout writes them.

**Option.**
The exe's behaviour ships; the player option Keep Selection Between Verbs (the settings' Gameplay tab; the prefs key `Reticle - Keep Selection In Verb Gaps` in both seasons' prefs, off by default) grows each shown verb icon's pick box toward a shown neighbour in its column by half the strip between them, so the strip is split between the two verbs, for the reticle's keep test and the click alike (`mcsm_game` `api/verb_gaps.dart`).
Off, picking is the exe's: the owner's dump 25 replays the same with and without the change.
