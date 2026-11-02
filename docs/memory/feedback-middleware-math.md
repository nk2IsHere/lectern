---
name: feedback-middleware-math
description: Reimplemented middleware maths (Enlighten and similar) uses plain float maths matched within tolerance — never emulate SSE approximation instructions (rcpps/rsqrtps) or CPU-vendor bit patterns
type: feedback
---

User, 2026-11-02, after s2h2 spent its time emulating `rcpps`/`rsqrtps` results to get Enlighten's solver byte-equal to the exe: "it does not have to be *that* faithful i'm more than sure enlighten uses normal math on cpus". (The coordinator's brief had asked for that emulation; s2h1 had only raised it as an open question.)

**Why:** the goal is the shipped game's lighting, not its CPU's rounding. Approximate-instruction tables differ by CPU vendor even in the original, so byte-equality there buys nothing a player can see and costs agent time.

**How to apply:**
- Middleware numerics (Enlighten's input lighting, solver, probes; any similar SDK) are modelled with ordinary IEEE float maths: division, `sqrt`, the `libm` crate for transcendentals ([[decision-portable-float]] still holds for our own code's cross-platform determinism).
- Acceptance is a tolerance against the oracle (outputs within a few 8-bit levels, no structural differences) plus frame comparison, not byte-equality. Don't trace or emulate instruction-level approximations, FTZ corner cases or vendor tables unless a visible difference demands it.
- Agent prompts for such work say so explicitly. This doesn't relax the fidelity rule for game logic (Lua, chores, dialog), where exact behaviour still matters.

Related: [[decision-s2-roadmap]], [[feedback-stop-residual-chains]].
