---
id: Q-ep201-statue-walk-line-dry
title: Jack's "Pretty impressive" walk line plays dry and in full over Jesse's look-at line
where: Ep201 adv_seaTempleInterior, env_seaTempleInterior_amb_statueWalk_1 (Jack's 386024118) against use_colossus (Jesse's 386024522)
kind: faithful
added: 2026-11-18
evidence: [ORACLE2 ep201 Sea Temple Interior debug start, statue walk: data/evidence/mix201/oracle/interior] [LOCAL env_seaTempleInterior.dlog, env_seaTempleInterior_amb_statueWalk_1.chore] [SRC DialogInstanceManager.lua]
---

**Shipped behaviour.**
The statue walk is a Background dialog (`Dialog - Mode` on its start node), so DialogInstanceManager.lua leaves it running when the player looks at a colossus, and Jack's 8 s line starts over Jesse's two-second remark whenever the look comes up to 3 s into the walk.
Both lines are 2D (`Play in 3d On Chore Agent` false): Jesse's through `Character 2D`, Jack's through `Character 2D Alt2` at volume 1, pan 0, with no position or distance.
The walk chore keys `audio_mixEvent_LANGSalt2`'s Play false at 2.194 s (back on at 55.76 s), which stops `MIXEvent_LangsALT2`, so Jack's line also loses the scene's −15 dB voice reverb and sounds close and dry.

**Evidence.**
In the exe, setting the emitter's Play false stops `MIXEvent_LangsALT2` (mode 1) the next frame and Play true starts it again; the walk chore's key stops it 2.27 s into the chore; Jack's line starts 3.13 s into the chore on `Character 2D Alt2` with volume 1.0 and Langs Pan 0, no 3D attributes (`interior/vm/mix201int/events.jsonl`, frames 291–520).
The port sends the same: the mix event stopped 2.23 s into the walk, the line at 3.10 s, volume 1.0, pan 0.

**Patch idea.**
Hold a Background dialog's next line while a cutscene line plays, and keep the alt-voice reverb on.
The mod Original Game Fixes keeps the reverb of `MIXEvent_LangsALT2` on through the walk. Jack's line still starts over Jesse's, as holding it would stop the two walkers with it.
