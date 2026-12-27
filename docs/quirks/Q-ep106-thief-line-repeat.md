---
id: Q-ep106-thief-line-repeat
title: Jesse reacts to "a thief" as news even after learning it in an earlier exchange
where: Ep106 adv_creepyMansionInterior, dinner free walk, Stampy and Stacy (StampyStacyChoices 7f9d88b22764a84f)
kind: story
added: 2026-11-01
evidence: [LOCAL]
---

**Shipped behaviour.**
"Who would kill TorqueDawg?" (choice `95cb289c8c1c90af`) plays exchange `ca2c2a54b72b4c4e` (`…_use_stampyStacy_17`) with no conditions on any line: Stacy's "Yeah... And a thief." then Jesse's "Thief, huh? Interesting." (367478572).
The thief news is already known if Jesse first took "Stacy was interested in his stuff." (choice `05c94a3dc6d1260b` → `…_use_stampyStacy_18`: "TorqueDawg was a pretty notorious thief", 367478576).
Or "Why doesn't Lizzie like him?" (choice `5995a864fdbf8689` → `…_use_stampyStacy_19`: "He broke into her house and stole a bunch of stuff from her", 367478899).
Jesse's reaction then makes no sense.

**Evidence.**
Shipped dialog data; the port plays it as written.

**Patch idea.**
Skip 367478572 (or give Jesse a different reaction line) when the `stampyStacy_18` or `_19` exchange has been played (their choices' execution counts).
The mod Original Game Fixes ends the exchange after Stacy's line when Jesse knows of the thief.
