---
name: feedback-commit-own-paths
description: Commit only your own files with an explicit pathspec (git commit -- <paths>); the user stages their own edits in the same tree
type: feedback
---

Always commit with an explicit pathspec: `git add <your new files>`, then `git commit -m … -- <your paths>` (the pathspec leaves anything else staged out). Never a bare `git commit`. Never include files you didn't change.

**Why:** the user works in the same tree and stages their own edits (for example `packages/mcsm_look/test/look_frame_test.dart`). On 2026-10-14 a plain `git commit` swept their staged edit into 409cd1a, and it was pushed. It was reverted in a follow-up commit (caf8375) and their edit restored as staged.

**How to apply:**
- Run `git status --short` before committing. A file staged that isn't yours (`M ` in the first column) must stay out.
- If one slips in after a push, revert it in a new commit and put the user's working state back; don't rewrite pushed history.
