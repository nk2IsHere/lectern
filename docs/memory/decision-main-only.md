---
name: decision-main-only
description: One long-lived branch, main; agent branches start from main and are deleted once landed (from the end of the 2026-10-20 perf pass)
type: feedback
---

User, 2026-10-20: "after this agent finishes work, we should only have main branch and subagents branching from it."

**Why:** sp4 and main were being kept identical by hand (`git fetch . sp4:main` on every landing). wip/* branches, a land branch and ~70 old fix-* branches in the scratch clone piled up.

**How to apply:**
- `main` is the only long-lived branch, locally and on origin. The user's tree is on main.
- An agent works on `fix-<name>` from main, in a worktree of the scratch clone `data/work/c2-src`. It lands by cherry-pick onto main in a detached landing worktree (`data/work/land`), passes the gate (merge only on `GATE OK`), `git merge --ff-only`, then `git push origin main`.
- Delete the agent's branch and worktree after landing. Delete unmerged branches only after checking they hold nothing wanted; list those for the user.
- Retiring sp4 (local and origin), wip/*, land and the landed fix-* branches is done once the perf agent of 2026-10-20 finishes. Docs and coordinator scripts then say main where they said sp4.

Related: [[feedback-agent-workflow]], [[feedback-own-the-tooling]].
