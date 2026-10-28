---
name: decision-mod-patch-list
description: Shipped-game behaviour the user wants changed later goes on docs/mods/README.md (faithful default now, optional patch after porting)
type: project
---

User, 2026-10-23, on two faithful findings (Ep102's silent next-time-on narrator; male Jesse lines cut at female-timed block ends): "give it a voice if the game does, otherwise add to stuff to mod/patch" and "add to stuff to mod/patch". Earlier (2026-10-21) the user asked to keep a list of original-game bugs to fix after porting.

**Why:** the port stays faithful to the shipped exe by default; improvements the user wants are kept separately so they can become optional patches later ([[goal-editor]]).

**How to apply:** when a reported bug turns out to be the shipped game's own behaviour (proven with exe evidence) and the user wants it changed, keep the port faithful and add a row to docs/mods/README.md with the evidence and the patch idea. Don't build the patch now unless asked.

User, 2026-10-28: "lets add these automatically to mod list". Every finding proven faithful (exe evidence) from a user's bug report goes on docs/mods/README.md at once, without asking — the coordinator adds it when relaying an agent's report, and agents add rows in their branch. The user's own "add to mod list" notes in dumps go on too (same day, no confirmation). Not-reproducible or already-fixed items don't.
