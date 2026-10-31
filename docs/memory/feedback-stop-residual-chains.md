---
name: feedback-stop-residual-chains
description: Small differences found only by frame-by-frame comparison with the exe go on docs/known-differences.md, not to a new agent; no follow-up chains on residuals nobody reported
type: feedback
---

User, 2026-10-31, after the vfx1 → vfx2 → fx3 → fx4 → fx5 chain (each agent's side-by-sides turning up smaller leftovers for the next): "stop please with endless fixing. there is nothing we can do about being just a bit different".

**Why:** the port is not bit-exact with the exe, so every close comparison finds something; sending each leftover to a new agent never ends and spends the nights on pixels instead of the plan (play S1 → refactoring → S2, [[decision-finish-s1-first]]).

**How to apply:**
- [[feedback-no-skipped-bugs]] covers bugs the **user** reports (and anything clearly visible in normal play): those still end only as fixed or proven faithful.
- Residuals an agent finds itself by frame comparison — a few levels, a few pixels, a frame of timing, a shape seen in two frames — are written to `docs/known-differences.md` (scene, moment, size, evidence path) and the agent's report; the coordinator does not dispatch a follow-up for them.
- Agent prompts say: fix what you were sent; list what you find beyond it, don't chase it.
- A known difference goes back to an agent only if the user reports it or it turns out visible in play.

Related: [[feedback-autonomy]], [[feedback-dont-interrupt-agents]].
