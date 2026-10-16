---
name: feedback-use-libraries
description: Use well-established libraries for general infrastructure (audio device I/O, allocators, queues, decoders, platform glue) instead of writing it from scratch; our own code is for the game's formats and engine behaviour
type: feedback
---

User, 2026-10-16, after the native mixer shipped a hand-written CoreAudio backend, arena allocator and lock-free ring: "just use libraries when it makes sense, we don't have to do everything from scratch?" and "there are no libraries doing arena allocators for you?"

**The line:**
- **Our own code:** everything that reproduces the original game — Telltale formats, the engine's traced behaviour (chores, look, Lua quirks, the FMOD 1.06 event/mixer semantics we match bit for bit). This is what [[feedback-own-the-tooling]] and [[decision-prior-art-as-reference]] are about: no FMOD runtime, no Telltale-tool code.
- **Libraries:** general infrastructure with nothing game-specific in it, when a well-known, maintained crate or package does the job: audio device output (`cpal`), real-time allocation (`rlsf`, deferred drops with `basedrop`, `assert_no_alloc` as a check), queues (`crossbeam`, `rtrb`), codecs where they're bit-identical to what we need, compression, hashing, platform glue.

**Why:** hand-written infrastructure costs time and safety (the first mixer had 111 `unsafe` uses and a hand-made allocator that Miri caught reading out of bounds), and it has to be ported per platform; vetted libraries are portable and tested.

**How to apply:**
- Before writing infrastructure, look for an established library; prefer popular, maintained, permissively licensed ones, and say which and why in the spec.
- Keep exactness requirements: a library on a fidelity path (decoders, float maths) must be proven bit-identical, or stay out.
- Prior art for the game's formats stays reference-only.
