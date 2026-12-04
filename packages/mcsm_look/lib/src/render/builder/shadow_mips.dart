import 'dart:typed_data';

import 'package:prismarine_frame/prismarine_frame.dart';

import '../tables/effect_table.g.dart';
import 'effect_passes.dart';
import 'effect_programs.dart';
import 'frame_context.dart';
import 'frame_targets.dart';
import 'post_draws.dart';

/// One rectangle of a moment-atlas layer MakeMipLevel_Array redraws: x0,
/// y0, x1, y1 in UV (0..1, y down) of the layer.
typedef AtlasRect = (double, double, double, double);

/// The whole layer.
const AtlasRect wholeLayer = (0, 0, 1, 1);

/// [atlasMips]' last rectangles list and its quads.
/// Each layer's quads and the rectangles they were made of: the cascades'
/// layer and the local lights' alternate within a frame, so one memo for
/// both missed twice a frame.
final _quadsByLayer = <int, (List<AtlasRect>, (Uint8List, Uint8List))>{};

(Uint8List, Uint8List) _quadsOf(int layer, List<AtlasRect> rects) {
  final had = _quadsByLayer[layer];
  if (had != null && _sameRects(had.$1, rects)) return had.$2;
  final made = _quads(rects);
  _quadsByLayer[layer] = (List.of(rects, growable: false), made);
  return made;
}

/// The same rectangles, bit for bit (a sign of zero shows in the quads).
bool _sameRects(List<AtlasRect> a, List<AtlasRect> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    final (x0, y0, w0, h0) = a[i];
    final (x1, y1, w1, h1) = b[i];
    if (!_bits(x0, x1) || !_bits(y0, y1) || !_bits(w0, w1) || !_bits(h0, h1)) {
      return false;
    }
  }
  return true;
}

bool _bits(double a, double b) => a == b && a.isNegative == b.isNegative;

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
///
/// [stamp]: of what the layer's rectangles hold (FramePlan.retained), or 0.
void atlasMips(
  BuildFrame f,
  int layer,
  List<AtlasRect> rects, {
  int stamp = 0,
}) {
  final c = f.context;
  final prog = _mipArray;
  final atlas = c.targets[TargetNames.shadowAtlas]!;
  // The layer's quads of the same rectangles again (perf: two lists and
  // their records a call).
  final (verts, idx) = _quadsOf(layer, rects);
  final d = PostDraws(f);
  for (var mip = 1; mip < atlas.mips; mip++) {
    final w = atlas.width >> mip, h = atlas.height >> mip;
    // The pass's name and attachments, and the draw offered to the keep,
    // made once per layer and mip while its inputs hold (perf: a draw, its
    // geometry, resources, lists and names per mip a frame; the keep still
    // takes it each frame).
    final memo = (_mips[layer] ??= {})[mip] ??= _MipMemo(layer, mip);
    final pass = c.renderPass(memo.name, memo.colors);
    if (stamp != 0) c.retain(memo.name, stamp);
    final camera = d.camera(w, h);
    final again = memo.made;
    final screens = c.screens;
    if (again != null &&
        identical(memo.verts, verts) &&
        identical(memo.prog, prog) &&
        memo.w == w &&
        memo.h == h) {
      if (identical(memo.camera, camera)) {
        pass.draws.add(
          screens?.kept(pass.name, 0, again, c.frameBlocks) ?? again,
        );
        continue;
      }
      // Only the camera's bytes moved: with a keep, the memo's draw is only
      // compared and copied (the keep binds the block by its role), so its
      // camera is set in place (perf: the draw made again per mip a frame
      // while the camera moves). Without one the draw goes into the plan
      // and is made anew.
      if (screens != null) {
        again.vertexResources.blocks['BufferCamera'] = camera;
        memo.camera = camera;
        pass.draws.add(screens.kept(pass.name, 0, again, c.frameBlocks));
        continue;
      }
    }
    final made = DrawPlan(
      label: 'atlasMip L$layer M$mip',
      vertex: prog.vertex,
      pixel: prog.pixel,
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
      vertexResources: StageResources(blocks: {'BufferCamera': camera}),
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
    memo
      ..made = made
      ..verts = verts
      ..camera = camera
      ..prog = prog
      ..w = w
      ..h = h;
    // The same quads and inputs as last frame: last frame's draw.
    pass.draws.add(c.screens?.kept(pass.name, 0, made, c.frameBlocks) ?? made);
  }
}

/// One layer's and mip's pass name and attachments, and the draw last
/// offered to the keep with what it was made from ([atlasMips]).
final class _MipMemo {
  _MipMemo(int layer, int mip)
    : name = 'atlasMip L$layer M$mip',
      colors = List.unmodifiable([
        Attachment(TargetNames.shadowAtlas, mip: mip, layer: layer),
      ]);
  final String name;
  final List<Attachment> colors;
  DrawPlan? made;
  Uint8List? verts, camera;
  EffectProgram? prog;
  int w = 0, h = 0;
}

final _mips = <int, Map<int, _MipMemo>>{};

/// MakeMipLevel_Array as the app's effect.
final _mipArray = EffectForms(effectTable['post/mip_array']!).program();
