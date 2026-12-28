---
id: Q-ep201-temple-door-sounds-cut
title: The sea temple's door-closing sounds stop at once as the exit cutscene ends
where: Ep201 adv_seaTempleExterior, env_seaTempleExterior_cs_EXIT_1's end (the cut into adv_seaTempleInterior)
kind: faithful
added: 2026-11-18
evidence: [ORACLE2 ep201 Sea Temple Exterior debug start, cs_EXIT_1: data/evidence/mix201/oracle/exterior] [LOCAL 310_seaTempleExterior/SFX/sfx_temple_door_1]
---

**Shipped behaviour.**
`env_seaTempleExterior_cs_EXIT_1` keys `sfx_temple_door_1` (1.5 s, fading over its last 0.5 s) and the stone hits up to its last half second.
When the chore ends, every one of its sounds with more than 0.5 s left gets FMOD's immediate stop, so the last door slam and its stone tails are cut mid-sound as the picture cuts to the temple's inside.
The same holds for every chore end and kill in Minecraft2.exe ([s2/sound-frame](../formats/s2/sound-frame.md) "Stops and start positions"); sounds that end before the chore, as in `env_seaTempleInterior_use_imprintDoor_1`, are not touched.

**Evidence.**
At the chore's natural end the exe stops the last two `sfx_temple_door_1` (started 1.1 s and 0.4 s before), `SFX_stone_hit_verb_3` and `SFX_verby_stone_short_1` with `stop` mode 1 in the same frame; a stone hit started two frames before with under 0.5 s left rings out (`exterior/vm/mix201ext/events.jsonl`, frames 804–837).
The port sends the same stops for the owner's run (`env_seaTempleExterior_cs_EXIT_1` end at 331.78 s, the last door started 0.37 s before).

The volume curves of the last slam and its stones fall to 0 at 17.6 to 17.8 s, up to 0.4 s before the chore's end [LOCAL].

**Patch idea.**
Let a chore's one-shots ring out at its end (or fade them over 0.2 s) when the chore ends naturally.
The mod Original Game Fixes corrects it: the slam keeps its volume, and a rule lets every sound of a chore with up to 2 s left play out and fades a longer one.
