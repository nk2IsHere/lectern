---
name: feedback-no-pkill
description: Never pkill mcsm_player by name — the user plays the game at the same time; stop only the process you started
type: feedback
---

Never run `pkill -f mcsm_player` (or any kill by process name) after a run. The user plays the player while agents work, and a name match kills their session too (user, 2026-10-14: "please don't pkill!! i'm playing too!").

**Why:** a blanket kill ends the user's play session and loses their state.

**How to apply:** stop only the PID you launched. `tool/run.sh` and `tool/profile.sh` already kill their own process on exit or timeout, so no cleanup step is needed after them. This supersedes the older "always pkill after runs" habit. Since 2026-10-15, play.sh builds HEAD into `data/work/mcsm-head`. Never build there, or in `data/work/head-src`, while the user plays. Agents use their own mirrors ([[feedback-agent-workflow]]). The same rule covers other processes: a stray tool process you didn't start (e.g. PID 33296 `./profile`) goes to the user instead of being killed.
