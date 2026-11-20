---
id: KD-ep202-recap-mood-idle-takeover
title: A mood key that takes effect when another chore resource takes over starts a style idle in the port, but not in the exe
where: Ep202 Previously On (the recap): Stacy at 11.6 s, Jesse at 34.6, 37.0 and 37.6 s, Jack at 37.0 s; Ride A at 57.9 s (Vos's NormalA in the exe, Jesse's in the port), 159.9 s (the Golem's AngryA) and 236.3 s (Jesse's SarcasticCM); Ride C's `cs_adminRising_1` (Lukas's WorryA)
size: a mood idle the port starts and the exe does not, until the agent's next transition or cut; the pose difference is the idle's own (a face or a stance)
added: 2026-11-20
evidence: [ORACLE2 ep202 Previously On debug start, `$MCSM_DATA/evidence/ep202x/oracle/poctl`, `oracle/pokc`] [ORACLE2 ep202 Wonderland Ride A (Petra) debug start, `$MCSM_DATA/evidence/ep202x/oracle/raA`]
---

**Difference.**
In the recap the exe starts 1 style idle the port does not (a camera drift a frame apart, timing) and the port starts 8 the exe does not (`$MCSM_DATA/evidence/ep202x/port/po8.cmp.txt`): Stacy's HappyDefault at 11.6 s, Jesse's SurpriseA, AngryA and WorryA at 34.6–37.6 s, Jack's FearA at 37.0 s, and three at the scene switch at 81.7 s.
Ride A played to Ride C by the same drive on both sides keeps its 1,016 chore starts and 92 lines on the exe's frames, with four style idles apart (`$MCSM_DATA/evidence/ep202x/ra/raA_whole.cmp.txt`).

**Evidence.**
In every one of the recap's cases the agent's `Style Idle` value changes on the port's frame in the exe too, and a Lua key callback on the agent's "Style Idle" (`PropertyAddKeyCallback`) fires there in the exe as in the port (`idle/kc.lua`: Jesse's SurpriseA, AngryA and WorryA at exe frames 1065, 1135 and 1154).
The exe's per-frame controllers (`oracle/poctl`) show Jesse's mood idles in that stretch starting only at transitions (a new idle one over the playing one at contribution 0, taking its time: HappyA at 1046, FearX at 1141, SadA at 1180); the three value changes start nothing.
Those values change because another resource of the playing chore takes over with its key already behind it, where a key crossed inside a playing resource does start the idle (Jesse's HappyA at frame 343, Olivia's AngryA in Ep201's treasure room); but Lukas's WorryA in Ride C and Jesse's WorryA in the recap's `escape_cs_Enter_1` are keys crossed on the frame of the agent's End Transition and start nothing either ([s2/chores](../formats/s2/chores.md) "Style idles").
"Ignore a value change while one of the agent's transitions is under way" is disproved there.
No single rule found fits every case; the style system's start test inside the exe is not traced.

**Status.**
Recorded; a fix waits for the exe's start test (the Style system's response to the key) to be traced.
