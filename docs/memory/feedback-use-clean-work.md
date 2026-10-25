---
name: feedback-use-clean-work
description: Free disk with tools/toolchain/clean-work.sh (or tell the user to run it), not by hand-picking dirs to delete
type: feedback
---

User, 2026-10-25, after the coordinator deleted finished agents' mirrors in data/work by hand to make room for Ep105: "you could've just told me to use cleanup script."

**Why:** tools/toolchain/clean-work.sh already knows what in data/work is safe to delete (it keeps dirs marked `.in-use`); hand-picking wastes time and risks deleting something in use.

**How to apply:** when disk is low, run `tools/toolchain/clean-work.sh` (or tell the user to) first; only then look at what else is big (old `.prev` slices, runs). Keep agents' `.in-use` markers accurate so the script does the right thing.

Related: [[storage-data-location]], [[feedback-agent-workflow]].
