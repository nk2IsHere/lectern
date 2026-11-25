# One frame builder

Status: spec, 2026-11-24. Step B3 of the [prismarine project plan](2026-11-24-prismarine-project-plan.md), after
[S1's cook](2026-11-24-s1-cook.md). The coordinator does the work itself.

## Where it starts

Two builders turn a `FrameSource` into a `FramePlan`, both in `packages/mcsm_look/lib/src/render/builder/`:

- S2's `FrameBuilder` (about 16,000 lines). `build` makes a `BuildFrame` around a `FrameContext` and runs its groups
  in Minecraft2.exe's order: collect, skinning, local shadows, dusters, G-buffer, depth, HBAO, cascades, light grid,
  main, post. The frame is built in kept slots (`frame_slots.dart`, the retained-passes design): each pass is built in
  its slot's scratch and published by comparison, so an unchanged pass hands on the same objects and the codec and
  the runner compare by identity.
- S1's `TtFrameBuilder` (about 5,000 lines). `build` takes S1's `LookFrame` beside the source, makes each scene's pass
  list with a map of targets of its own, and lays the views over the shown scene (`tt_views.dart`). Draws are kept
  from frame to frame by `tt_kept.dart`; the passes and the plan are new each frame.

The player has a plan maker per builder (`FramePlanMaker`, `TtPlanMaker`) and picks one by the slice
(`PlanKind`). The survey ([research/2026-11-24/merge](../../../research/2026-11-24/merge/survey.md)) lists the parts
side by side with a verdict each.

## The shape

One `FrameBuilder`. What both seasons do one way is the builder's:

- the frame context and its kept slots: targets, frame buffers, roles, passes, warnings, timings, publishing by
  comparison;
- kept draws, the mesh resources over the cooked pools and arrays, and the pulled form;
- the views over the shown scene, the screen overlays, the cursor and the render scale's upscale passes;
- text, and the draws of particles (their simulations stay per season).

What each exe does its own way is a pass set: an object that adds a season's passes to the frame in its exe's order,
with its exe's constants. S2's is the present group list. S1's is the present scene passes: shadows, main pass,
display chain, outlines, render textures and stage duplicates. The pass sets are named by function, not by season:
the effect passes (Minecraft2.exe's effects) and the look passes (S1's look over its cooked materials).

A pass set is chosen by the slice, as `PlanKind` chooses today, and the player keeps one plan maker.

## The folds

Each fold lands on its own through the gate. Each checks:

- D1 byte-identical, unless the fold says why it moves;
- the plans byte-identical over a replay, by `route_plan --digests` on an S2 route (Ep201's treasure room) and, from
  fold 1 on, on S1's D1 route;
- the allocation lint, and the frame's allocation on a release replay where the fold touches a hot path.

1. **S1's plan digests.** `route_plan --digests` for an S1 slice (`tool/src/tt_route_plan.dart`), as the S2 side has
   it. Nothing in the builders changes.
2. **S1 on the frame context.** `TtFrameBuilder` declares its targets and buffers, makes its roles and adds its passes
   through a `FrameContext` without slots. The plan's content stays the same; where the context orders or names a
   target differently, the fold states it and D1 shows nothing moves.
3. **S1 in kept slots.** The context gets the view's slots. Passes are published by comparison, and `tt_kept.dart`'s
   kept draws give way to the slots' and to `mesh_draw_kept.dart`'s mechanism where the two differ only in form. A
   release replay measures the allocation per frame, which should fall.
   **3b. S1's passes built in the slots.** Every S1 render pass is its slot's scratch pass, taken by name and
   occurrence in the order the builder makes them (`FrameSlots.slotPass`, which leaves the pass's place in the frame
   to the builder: a scene's render textures are made after its own passes and drawn before them), and `adopt` goes.
   What fills the passes is kept the same way S1's set and occlusion draws are: the shadow maps' caster draws per
   set and tile while their set's draw, light fit and camera hold, their FrameInfo bound by role; the occlusion
   filter, resolve, upscale and display chain's full-screen draws per slot while their programs, targets and
   textures hold, their constant blocks bound by role; the rows written in place into kept storage, the lights,
   maps and casters in kept lists. The plans stay byte-identical (digests, D1) and the release replay measures the
   allocation per frame. Done (2026-11-25): the passes are slot passes, the shadow passes fill kept state (0.21 →
   0.01 MB a frame headless), and every pass of full-screen draws keeps them through `ScreenDrawKeep` (360 of 368
   draws a frame kept on D1's route).
4. **The shared parts, one at a time**, each a fold of its own in this order: the camera block, the render scale's
   upscale passes, the screen overlays, the cursor (S1's drawn on the GPU as S2's, from the frame source's
   `GameCursor`), the text, the particles' draws, the views over the shown scene. Each keeps one implementation with
   the season's constants as data; where the survey found two versions of the exe's work (SMAA's weights and blend,
   the depth of field's blurs and composite), both stay, as passes of their sets.
5. **One class.** `FrameBuilder` takes a pass set; `TtFrameBuilder` and `TtPlanMaker` go; `PlanKind` keeps only
   where a slice's programs live.
6. **The skinning in one dispatch.** S1's skinned draws skin in the frame's compute dispatch, as S2's do, with an
   S1 skinning program of S1's arithmetic; the pulled skinned stages then read the dispatch's output. D1 is checked
   and taken again if float order moves it.

The generic parts of the result (kept draws, rows, the skinning batch, the target allocation) move to prismarine
in B5.

## Open

- Fold 6's world normal. S1's skinned stage takes the world normal and tangent through the inverse transpose of
  model × skin, and their sign through its determinant. A dispatch that writes skinned positions and normals
  matches that only where the skin has no non-uniform scale; one that writes the skin matrix per vertex keeps the
  arithmetic but writes 48 bytes a vertex. The fold measures how many of S1's palettes scale non-uniformly (the
  rigs' binds and the chores' scale keys) before it picks, and the D1 it takes again says which it is.

- S1's `LookFrame` is an input of the build today. The look pass set takes it from the frame source or keeps it as
  its own state; fold 2 decides by what reads it.
- Fold 3 changes when objects are new, not what they hold; a plan held across frames by the runner must still see
  the bytes of its own frame, which the slots' role rings provide.
