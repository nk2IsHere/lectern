---
name: feedback-agent-workflow
description: How to run fix/investigation agents while the user plays — private build mirrors, play.sh builds HEAD, unattended silent runs, verify in real time, never accept "the exe does the same" against the user's evidence, commit by pathspec or temp index
type: feedback
---

Lessons from the 2026-10-14/15 play-test sessions, where several agents worked in parallel while the user played.

**Why:**
- An agent rebuilt the shared mirror under the user's running game.
- Unfinished edits in the working tree reached the user's build: Jesse rendered white, and startup crashed with a RangeError.
- Three shadow "fixes" were validated only with offline captures, and the user saw no change ("third time the charm huh?").
- Agents twice concluded "the exe does the same" when the user's evidence showed otherwise: the grain was really a missing FX_OcclusionFilter, and the mine stall really needed the props-less-choice exception.
- A diagnostic dump filled the system disk.

**How to apply:**
- **Builds:**
  - Every agent builds and runs in its own mirror, `data/work/mcsm-<name>`. Make it from `git archive HEAD` plus its changes, copying an existing mirror for caches and deleting `.dart_tool/hooks_runner` in the copy.
  - Nobody builds in `data/work/mcsm-head` or `data/work/head-src`: those are the user's play.sh build and its worktree.
  - `play.sh` builds HEAD only. `--tree` builds the working tree.
- **Runs:**
  - `tools/toolchain/env.sh` exports `MCSM_BACKGROUND=1`, so a player started from a script is unattended (no focus, no Dock icon, no pointer) and silent by default.
  - Real-time measuring runs pass `--saves=off`, or use a route with a recorded start: otherwise checkpoints land in the user's `data/saves/default`.
- **Verifying:**
  - A rendering or flicker bug must be reproduced in real time (consecutive frames, the F6 frame recorder or a frame-dump hook) before and after a fix. Offline captures alone don't count.
  - The user's screenshots and the gameplay footage (`data/reference/footage`) beat an inferred "the original does this too". Treat a contradiction as our bug, or ask the user what the original showed: they remembered the 4-choice mine round.
- **Agents:**
  - They report changed files and never commit. The main session commits with an explicit pathspec ([[feedback-commit-own-paths]]).
  - When two agents edit one file, commit by hunk through a temporary index: `GIT_INDEX_FILE=… git read-tree HEAD; git add …; git update-index --cacheinfo …; git commit`, then `git reset -q -- <paths>` in the real index. The user's staged `look_frame_test.dart` stays untouched.
  - Stage-commit scripts get checked first: every listed file must exist in its stage tree. One agent's stage 1 listed later-stage files.
- **Landing:** check the combined tree's release build through the same path play.sh uses (a clone of `mcsm-head` synced by `apps/mcsm_player/tool/sync.sh`), not only an agent's fresh mirror: on 2026-10-16 a new path dependency (mcsm_audio_out → mcsm_cargo) built in every agent mirror but broke the user's play.sh with a stale package config. sync.sh now re-resolves on any pubspec change.
- **"Fixed" means seen fixed at the user's moment** (2026-10-18: the user replayed Ep102 and found the camera-in-blocks at "THE MINECARTS!", the flicker and the missing faces unchanged after agents had called them fixed or faithful): reproduce the user's exact moment, record frames, look at them before and after, and back any "faithful" claim with footage or the oracle.
  - Again 2026-10-29 (Ep105 free fall: "so much for claiming it is fixed"): an agent called the white cow fixed after pinning the mark on a different blob, and another called the cut-off clouds faithful with no exe frames kept, and the coordinator relayed both without looking. Since then a visual fix or faithful claim needs a side-by-side PNG at the user's marked moment (exe | main | fix, the marked region visible), saved in the agent dir and named in its report; the coordinator opens it before telling the user "fixed" or "faithful", and a mods row needs one too.
- **Footage must be the same branch** (user, 2026-10-18: "agents literally look at wrong footage for olivia choice, not axel choice"): the Ep102 footage is the Olivia/Ellegaard branch, the user plays the Axel branch. Other-branch footage is no evidence; use the exe oracle for the user's branch, and name the branch of every reference.
- **Landing gates:** chain every check and the merge with `&&` (or `|| exit 1`), so a failing test or analyzer error stops the landing before `git merge`/`push`. On 2026-10-18 a player test that no longer compiled (tfdperf's `finish(lag:)` → `untimed:`) was landed and pushed because the commands were joined with `;`; fixed forward in 598c2eb. Again on 2026-10-20: the ep103 landing was merged and pushed after `grep -E "GATE|exit"` matched "GATE FAILED". Merge only on `grep -q '^GATE OK'` (or the gate's own exit code), never on a pattern that also matches the failure. The gate now exports MCSM_S1/MCSM_S2, because the gamedata-tagged mcsm_convert tests fail without the installs. Also on 2026-10-21, a cherry-pick of `$C` (in zsh an unquoted variable isn't split into words) failed silently. The gate tested the unchanged main, and the no-op ff printed LANDED. The gate now refuses a landing tree with nothing beyond main. Pass commit lists as zsh arrays (`C=(${(f)"$(…)"})`, `"${C[@]}"`), and grep for `fatal` too.
- **Fix proactively** (user, 2026-10-17: "PLEASE when you are doing issues, do it PROACTIVELY, as we want composite effect on later game"): for every bug, find and fix the general cause, then sweep the whole episode (headless probes over every scene, the slice's audit/unresolved lists, the run's warnings) and other sliced episodes for the same cause; report what the sweep found.
- **Disk:**
  - Keep scratch under ~5 GB and delete large intermediates.
  - The Bash safety check refuses `rm -rf $var` and `rm` inside `-c` scripts, so leave mirror cleanup to the user.

Related: [[feedback-no-pkill]], [[feedback-autonomy]], [[status-playtest]].
- **How many agents:** up to 3 at a time since 2026-10-29 (user: "from now on i allow 3 agents in parallel"); earlier 1–2 to save session limit. Heavy steps run at nice 15 below the user's game (they play while agents work); a landing gate or agent load can halve the user's frame rate, so check the machine load before blaming the game for a slow stretch.

User, 2026-11-01, after an agent's A/B ran two players (one a deliberate GPU hog) beside the user's game and made it laggy: "it can run, just not 50 players in parallel". Agents may run mcsm_player on the Mac while the user plays, but one at a time: sequential A/B, no parallel players, no deliberate load generator next to a player (load tests go on the workstation). Written into the coordinator's AGENT_BRIEF.

User, 2026-11-02, after the coordinator called ep107d's "eyes out of sockets" fix matched from a side-by-side where the head was right but the irises still hung below the whites: "not fixed. still eyes irises on face out of socket". When a report is about a small detail (eyes, a prop, a line of text), crop and zoom the side-by-side on exactly that detail and compare it with the exe before saying "fixed"; a whole-frame look is not enough. Agents' prompts ask for a zoomed crop of the reported detail.
