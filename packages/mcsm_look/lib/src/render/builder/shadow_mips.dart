import 'dart:typed_data';

import '../frame_plan.dart';
import 'frame_builder.dart';
import 'frame_context.dart';
import 'frame_targets.dart';
import 'post_draws.dart';

/// One rectangle of a moment-atlas layer MakeMipLevel_Array redraws: x0,
/// y0, x1, y1 in UV (0..1, y down) of the layer.
typedef AtlasRect = (double, double, double, double);

/// The whole layer.
const AtlasRect wholeLayer = (0, 0, 1, 1);

/// [atlasMips]' last rectangles list and its quads.
List<AtlasRect>? _quadsFor;
(Uint8List, Uint8List)? _quadsMade;

/// MakeMipLevel_Array's quads: per rectangle four vertices of clip
/// position and UV (two floats each), drawn as two triangles by U16
/// indices 0 1 2 2 3 0 (formats/s2/lighting.md "Moment mips").
(Uint8List, Uint8List) _quads(List<AtlasRect> rects) {
  final v = Float32List(rects.length * 16);
  final idx = Uint16List(rects.length * 6);
  for (final (i, (x0, y0, x1, y1)) in rects.indexed) {
    final corners = [(x0, y0), (x1, y0), (x1, y1), (x0, y1)];
    for (final (k, (u, w)) in corners.indexed) {
      v.setAll(i * 16 + k * 4, [u * 2 - 1, 1 - w * 2, u, w]);
    }
    idx.setAll(i * 6, [
      for (final k in const [0, 1, 2, 2, 3, 0]) i * 4 + k,
    ]);
  }
  return (v.buffer.asUint8List(), idx.buffer.asUint8List());
}

/// The moment atlas's mip chain for [layer] over [rects]: one
/// MakeMipLevel_Array pass per mip 1..4, each sampling the level above
/// through a one-mip view of it (the exe's view takes mip n − 1; the
/// capture reports mip 1 for every pass after the first, a stale view in
/// RenderDoc's reading). [formats/s2/lighting.md] [ORACLE2 ep201 Treasure Room
/// Intro, passes 5–14 and 49–64]
void atlasMips(BuildFrame f, int layer, List<AtlasRect> rects) {
  final c = f.context;
  final prog = c.programOrNull('MakeMipLevel_Array');
  if (prog == null) return;
  final atlas = c.targets[TargetNames.shadowAtlas]!;
  // The quads of the same rectangles list again (the cascades pass a
  // const one each frame; perf: two lists and their records a call).
  if (!identical(_quadsFor, rects)) {
    _quadsFor = rects;
    _quadsMade = _quads(rects);
  }
  final (verts, idx) = _quadsMade!;
  final d = PostDraws(f);
  for (var mip = 1; mip < atlas.mips; mip++) {
    final w = atlas.width >> mip, h = atlas.height >> mip;
    final pass = c.renderPass('atlasMip L$layer M$mip', [
      Attachment(TargetNames.shadowAtlas, mip: mip, layer: layer),
    ]);
    final made = DrawPlan(
      label: 'atlasMip L$layer M$mip',
      vertex: prog.passes[0].vertex!,
      pixel: prog.passes[0].pixel,
      geometry: InlineGeometry(
        verts,
        16,
        const {0: ('R32G32_FLOAT', 0), 1: ('R32G32_FLOAT', 8)},
        rects.length * 6,
        indices: idx,
      ),
      state: const DrawState(
        cull: 'none',
        depthTest: false,
        depthWrite: false,
        depthFunc: 'always',
        blends: [
          Blend(color: ['zero', 'zero', 'add'], alpha: ['zero', 'zero', 'add']),
        ],
      ),
      viewport: [0, 0, w.toDouble(), h.toDouble(), 0, 1],
      vertexResources: StageResources(blocks: {'BufferCamera': d.camera(w, h)}),
      pixelResources: StageResources(
        textures: {
          'Sampler_sPostInput0': TargetTexture(
            TargetNames.shadowAtlas,
            mip: mip - 1,
            layer: layer,
          ),
        },
        samplers: {0: linearClamp},
      ),
    );
    // The same quads and inputs as last frame: last frame's draw.
    pass.draws.add(c.screens?.kept(pass.name, 0, made, c.frameBlocks) ?? made);
  }
}
