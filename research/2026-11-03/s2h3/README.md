# S2h E5: which frame draws an Enlighten change

**Question.** When a light change made by Lua between frames k and k + 1 reaches Enlighten, does frame k + 1 draw it with its own solve, or a frame later (S2h design, risk 2)?

**Answer.** Frame k + 1 draws it: in Rival Town, the sun's Enlighten Intensity set to 0 darkens the first frame after the call (mean colour −2.6 levels, 75 % of pixels change), as hiding the trees does in a second run; the following frames only add the bounce's decay.

**Docs.** docs/formats/s2/enlighten.md, "Frame alignment".

**Files.**
- `align.txt`: the harness session (two runs from a fresh debug start: the Enlighten change, then the trees hidden), each frame's own render captured.
- `align.sh`: runs it under the coordinator's `winelock.sh --s2` and fetches the captures.
- `align.py`: the change of each captured frame against the one before and against the last frame before the call (needs Pillow).

**Run.** `winelock.sh --s2 <name> research/2026-11-03/s2h3/align.sh <worktree> <out dir>`, then `python3 -I align.py <frame of the call> <out dir>/vm/<vm dir>`.
