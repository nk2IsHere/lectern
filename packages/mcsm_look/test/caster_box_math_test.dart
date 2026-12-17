import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_look/src/render/builder/caster_box_math.dart';
import 'package:mcsm_look/src/shadows/shadows.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

/// CasterBoxMath gives vector_math's posed box of palette spheres
/// (`paletteBoxInto` over `posed × bind`), its corners (`exeCornersInto`) and
/// the scaled world's determinant test, bit for bit.
void main() {
  final rnd = math.Random(11);
  double next() => (rnd.nextDouble() - 0.5) * 8;
  Matrix4 random() {
    final m = Matrix4.zero();
    for (var i = 0; i < 16; i++) {
      m.storage[i] = next();
    }
    return m;
  }

  Int32List bits(Float32List f) =>
      Int32List.view(Float32List.fromList(f).buffer);

  test('the posed box of spheres through joints by index and binds', () {
    const count = 7, at = 32;
    final joints = [for (var i = 0; i < count; i++) random()];
    final table = Float32List(at + count * 16);
    for (var i = 0; i < count; i++) {
      table.setAll(at + i * 16, joints[i].storage);
    }
    // Four bones, one of them missing from the skeleton.
    final idx = Int32List.fromList([6, 0, -1, 3]);
    final binds = [for (var i = 0; i < 4; i++) random()];
    // Spheres of the bones out of order, one without a bone, a zero radius
    // and a centre with zeros.
    final bones = Int32List.fromList([2, 0, -1, 3, 1, 0, 3]);
    final entries = [
      for (var e = 0; e < bones.length; e++)
        PaletteSphere(
          'b$e',
          e == 4 ? Vector3(0, -0.0, 0) : Vector3(next(), next(), next()),
          e == 5 ? 0 : rnd.nextDouble() * 2,
          1,
        ),
    ];
    final spheres = Float32List(bones.length * 4);
    for (var e = 0; e < bones.length; e++) {
      spheres
        ..[e * 4] = entries[e].center.x
        ..[e * 4 + 1] = entries[e].center.y
        ..[e * 4 + 2] = entries[e].center.z
        ..[e * 4 + 3] = entries[e].radius;
    }
    final bindFloats = Float32List(binds.length * 16);
    for (var k = 0; k < binds.length; k++) {
      bindFloats.setAll(k * 16, binds[k].storage);
    }
    // The skins as _posedBox made them: the posed joint's first three rows
    // over the identity's last row, times the bind.
    final skins = [
      for (var k = 0; k < binds.length; k++)
        () {
          final m = Matrix4.identity(), e = m.storage;
          if (idx[k] >= 0) {
            final j = joints[idx[k]].storage;
            for (var c = 0; c < 4; c++) {
              for (var r = 0; r < 3; r++) {
                e[c * 4 + r] = j[c * 4 + r];
              }
            }
          }
          return m..multiply(binds[k]);
        }(),
    ];
    final mn = Vector3.zero(), mx = Vector3.zero();
    final want = paletteBoxInto(
      entries,
      [for (final k in bones) k < 0 ? null : skins[k]],
      mn,
      mx,
    );
    final box = Float32List(6);
    final got = CasterBoxMath.posedBox(
      box,
      spheres,
      bones,
      bindFloats,
      table,
      at,
      idx,
    );
    expect(got, want);
    expect(
      bits(box),
      bits(Float32List.fromList([...mn.storage, ...mx.storage])),
    );

    // The corners through the world times a render scale.
    final world = random(), scale = Vector3(1.5, 0.75, 2);
    final scaled = world.clone()..scaleByVector3(scale);
    final w = Float32List.fromList(world.storage);
    CasterBoxMath.scaleWorld(w, scale.x, scale.y, scale.z);
    expect(bits(w), bits(scaled.storage));
    expect(CasterBoxMath.places(w), !(scaled.determinant().abs() < 1e-12));
    final corners = Float32List(24);
    CasterBoxMath.corners(corners, 0, box, w);
    final wantCorners = exeCorners(mn, mx, scaled);
    expect(
      bits(corners),
      bits(Float32List.fromList([for (final c in wantCorners) ...c.storage])),
    );
  });

  test('without a table every bone is its bind, and no bone gives no box', () {
    final binds = random();
    final bones = Int32List.fromList([0]);
    final spheres = Float32List.fromList([1, 2, 3, 0.5]);
    final box = Float32List(6);
    expect(
      CasterBoxMath.posedBox(
        box,
        spheres,
        bones,
        Float32List.fromList(binds.storage),
        null,
        0,
        null,
      ),
      isTrue,
    );
    final mn = Vector3.zero(), mx = Vector3.zero();
    paletteBoxInto(
      [PaletteSphere('b', Vector3(1, 2, 3), 0.5, 1)],
      [Matrix4.identity()..multiply(binds)],
      mn,
      mx,
    );
    expect(
      bits(box),
      bits(Float32List.fromList([...mn.storage, ...mx.storage])),
    );
    expect(
      CasterBoxMath.posedBox(
        box,
        spheres,
        Int32List.fromList([-1]),
        Float32List(0),
        null,
        0,
        null,
      ),
      isFalse,
    );
    expect(
      CasterBoxMath.places(Float32List(16)),
      isFalse,
      reason: 'a world of zeros places no box',
    );
  });
}
