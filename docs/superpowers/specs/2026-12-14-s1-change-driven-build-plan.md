# A change-driven S1 build: plan

The steps of the [design](2026-12-14-s1-change-driven-build-design.md). Each step keeps the design's proof: the plan
digests of the six census windows against the base tree, D1, `alloc_check` and the alloc lint, then a timing pair
against the base tree.

## Built

1. **The tool.** `route_plan` starts an S1 route from a snapshot of it (`--snapshot`), reopens the route's store and
   prints the timed builds' spread (p50 to max).
2. **The looks' reads.** `LookKeyReads` records each look's reads by key with their values. `LookFrame.refresh` keeps
   an agent's look and the scene's look while the keys they read read the same. `LookSource.lookKeyMarks`
   gives the store's key marks.
3. **Kept draws for camera-facing sets and agents out of the view.** The kept path is its own part
   (`look_agent_keep.dart`): it places the palette sets again and gives draws made in view to an agent out of the
   view by its opaque casting sets. A kept block's shadow members are written again from its constants when they
   differ.
4. **The agent's record by number.** `AgentMemo` for the agent memos of a view and frame, found once a view.
5. **The sets by versions.** `_AgentSets.heldBy` and the look's texture epoch.
6. **Bounds, lighting and view test by versions.** A posed agent's bounds while its world holds, the light groups'
   stamps and `LookFrame.solveHolds`, the packed lighting by its lighting object, the kept lighting compared bit for
   bit, the view's camera stamp and each agent's last answer.
7. **The duplicates by x.** The earlier rigid agents at the same world x, through a map.

## Next

- Keep the outline hulls' draws, with a form for a receiving hull of a frame whose shadows draw.
- The shadow passes' receivers and occlusion draws by their sets' versions.
- An agent's look kept while only its texture keys move, with the builder's constants by the look's texture epoch.
- S1's scenes listed ahead of their first frame, their meshes, rigs and fonts read off the frame.
