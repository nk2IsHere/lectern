---
name: feedback-no-skipped-bugs
description: Every bug the user reports gets fixed (or proven faithful against the exe) — never left "open", "not settled" or offered as optional scheduling
type: feedback
---

User, 2026-10-23, after the riders agent left the amulet render-to-texture, Soren underwater and the lab pig open and the coordinator asked whether to schedule the amulet: "you do these until they're fixed after lines agent, please don't skip bugs like that".

**Why:** the user reports bugs to get them fixed; an agent stopping at "not settled" or "needs a new feature" and the coordinator asking permission to continue just leaves the bug in the game.

**How to apply:**
- A reported bug ends only as fixed (verified at the user's moment) or proven faithful with exe evidence (harness frames/state, traced code). "Unknown", "not compared", "needs a feature" are not end states: build the feature, run the exe check.
- When an agent reports leftovers, queue them straight back to an agent (next slot) without asking the user whether to; tell the user it's queued.
- Agent prompts say so explicitly.

Scope (2026-10-31): this is for bugs the user reports or that are clearly visible in play. Small residuals an agent finds only by frame comparison go on `docs/known-differences.md` instead of to a new agent — [[feedback-stop-residual-chains]].

Related: [[feedback-autonomy]], [[feedback-agent-workflow]].
