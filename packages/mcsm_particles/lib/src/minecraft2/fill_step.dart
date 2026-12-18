import 'dart:ffi';
import 'dart:typed_data';

import 'package:prismarine_ecs/prismarine_ecs.dart';

import 'fill.dart';
import 'particles.g.dart';
import 'sprites.dart';

/// The fills of the buckets that want one ([ParticleStore.wantFill]), each
/// into the native block at its address with room for all its records. A
/// bucket's drawn is the particles that its fill wrote. It reads the
/// emitters' look columns and the sprite runs of [runs].
final class FillStep extends ChunkSystem {
  // alloc-cold: once per store or pool
  FillStep(this.t, this.runs)
    : super(
        'particle fill',
        Query(t.particles.store, all: [t.particles, t.bucket]),
        writes: [t.particles, t.bucket],
        readsOthers: [t.emitter],
        parallelRows: 2,
      );

  final S2particlesTables t;
  RunTable runs;
  final _view = Float64List(6);

  @override
  void runChunk(int chunk, int from, int to, int since) {
    final p = t.particles..view(chunk);
    final b = t.bucket..view(chunk);
    final v = _view;
    for (var r = from; r < to; r++) {
      if (b.wantAt(r) == 0) continue;
      final n = p.countAt(r), layout = fillLayouts[b.formAt(r)];
      for (var c = 0; c < 6; c++) {
        v[c] = b.fillAt(r, c);
      }
      final size = n * 4 * layout.stride;
      final address = b.fillAt(r, 7).toInt();
      // alloc: a view of each bucket's block
      final bytes = Pointer<Uint8>.fromAddress(address).asTypedList(size);
      // alloc: a float view of each bucket's block
      final floats = Pointer<Float>.fromAddress(address).asTypedList(size >> 2);
      final m = fillRecords(
        t,
        runs,
        p.fOffsetAt(r),
        p.dOffsetAt(r),
        n,
        layout,
        v,
        b.spriteAt(r),
        b.fillAt(r, 6),
        bytes,
        floats,
      );
      b
        ..setDrawnAt(r, m)
        ..setWantAt(r, 0);
    }
  }
}

/// The layout of each form's bits (facing 1, 3D rotation 2, lighting 4,
/// wide colour 8).
// alloc: once per isolate
final fillLayouts = List<ParticleLayout>.unmodifiable([
  for (var i = 0; i < 16; i++)
    ParticleLayout(
      facing: i & 1 != 0,
      rotation3d: i & 2 != 0,
      lighting: i & 4 != 0,
      wideColour: i & 8 != 0,
    ),
]);

/// The bits of [layout] as a bucket's form.
int fillForm(ParticleLayout layout) =>
    (layout.facing ? 1 : 0) |
    (layout.rotation3d ? 2 : 0) |
    (layout.lighting ? 4 : 0) |
    (layout.wideColour ? 8 : 0);
