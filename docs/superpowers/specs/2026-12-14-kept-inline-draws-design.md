# Kept draws of inline vertices

The particles of both seasons make one draw per emitter or bucket. That draw was a new object in each frame, since
its vertices and their count change. A new draw object costs in every isolate: the builder makes the
draw, its resource maps and a copy of the vertices, the plan writer sends the draw by value, the reader makes the draw
and its maps again and the runner makes its setup, its pipeline key, its stage inputs and its fixed state. At Ep101's
Town Fair 34 of 46 new draws a frame are particles. This design keeps such a draw as one object while only its
vertices change, as the kept draws already do for blocks that change from frame to frame.

## Inline geometry by role

An `InlineGeometry` whose `bytes` is the block of a frame role (`FrameRole`) takes its vertices from the plan's role
bytes of the frame (`FramePlan.frameBlocks`). An indexed one gives its `indices` by role too. Its count is that of the
frame's bytes: the index bytes over 2 when it is indexed, else the vertex bytes over its stride
(`InlineGeometry.countIn`). The builder keeps the draw while the rest of its inputs hold.

- The plan writer and reader need no change. A role crosses once by name and its bytes go with each plan, through
  the native plan blocks in the player. Vertices that the builder marks rewritten are copied without a hash.
- The plan's JSON writes the frame's bytes and count, as it writes a role block's bytes. A plan with a geometry by role
  then has the same JSON and the same digest as the plan with the bytes in place.
- The runner makes the setup of such a draw once, with its pipeline and the packing of its vertex shader's inputs. In
  each run it packs the frame's bytes into the uniform ring of the run and draws the frame's count. A draw by role goes
  to its pass without a record, since its vertex bytes are new in each run.
- `DrawKeep` keeps the role blocks of an inline geometry as they are, where it copied the bytes of others.

## Roles of a kept draw

A builder takes the roles of a kept draw from a `RolePool`: sets of roles named by a prefix, a number and a part. A
set that a draw gave back is taken first. The roles in an isolate then stay as many as the draws that held them at once.

- S1 keeps one draw per view and emitter (`ParticleBucket.key`), with a role for its vertices, while its sprite
  block, its texture and the view's size hold. An emitter that does not draw in a frame gives its role back.
- S2 keeps one draw per bucket, with roles for its vertices, its indices and its BufferObject, while its program
  keys, its blocks, its textures and the view's size hold. It binds the camera, the scene and the light groups by the
  view's roles, as the mesh passes' kept draws do. The fill writes into a buffer of the bucket that it keeps
  (`FillBuffer`). The indices are a view of the shared quad indices kept while the count holds. The draw's label
  leaves out the particle count.
- The vertices of a frame go into three buffers that take turns (`RoleBytes` in S1, `FillBuffer` in S2). A plan that
  holds them keeps them while the next two fills write the others, as the role rings of `FrameSlots` do. S1 copies an
  emitter's quads, which the emitter's next fill writes again.

## Not in this design

- Replays of the draws by role. Their vertex count changes in each run and the engine's record holds the count. An
  indirect draw whose arguments and vertices are at places of the frame table would let the engine send it again. The
  particles are a few dozen draws of several hundred in a frame.
- The water and lava of S1's fair. Their draws are new when a chore swaps a flipbook's texture, every 2 to 8 frames.
  A texture bound by role would keep them.
- S1's text draws. A text agent keeps its draws while its vertices and the inputs of its sprite blocks hold. A text
  that moves or reveals its glyphs makes new draws. No text draw was new in the measured windows.

## Checks

- The plan digests through the codec with native blocks over S1's courtyard and Town Fair and S2's Beacon Town and
  Fred Town, against main with S2's particle label without its count.
- D1 against its reference, the alloc lint, the tests of the touched packages and prismarine's.
- Release players with `--verbose_gc` and `--profile` over the four windows, back to back against main.
