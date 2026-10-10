---
name: feedback-autonomy
description: Work autonomously through spec → plan → implementation; only stop for decisions that genuinely need the user's input
type: feedback
---

Standing instruction (2026-10-10, repeated after the overnight run): "go for it, in such cases only call for me if something decision needs my input."

**Why:** the user prefers progress over check-ins. Process gates such as spec review, plan review and choosing an execution method are delegated to Claude.

**How to apply:**
- Run brainstorm → spec → plan → execute without pausing for approval. Use recommended defaults, and record each choice as a ruling in the spec, plan or ledger and in the final report.
- Stop and ask only for:
  - choices with real product or taste consequences that aren't covered by recorded decisions;
  - spending money or creating accounts;
  - anything irreversible, or outward-facing (pushes, publishing);
  - deleting the user's data.
- Merge locally when done ([[feedback-own-the-tooling]]).
