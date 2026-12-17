import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_look/src/render/builder/joint_info_math.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

/// JointInfoMath gives vector_math's `w · posed · bind`, mirrored, bit for
/// bit.
void main() {
  final rnd = math.Random(7);
  Matrix4 random() {
    final m = Matrix4.zero();
    for (var i = 0; i < 16; i++) {
      m.storage[i] = (rnd.nextDouble() - 0.5) * 8;
    }
    return m;
  }

  // Row 2 and column 2 negated, as MirroredCamera.mirrored.
  Float32List mirrored(Matrix4 m) {
    final out = Float32List.fromList(m.storage);
    for (var c = 0; c < 4; c++) {
      for (var r = 0; r < 4; r++) {
        if ((r == 2) != (c == 2)) out[c * 4 + r] = -out[c * 4 + r];
      }
    }
    return out;
  }

  Int32List bits(Float32List f) => Int32List.view(f.buffer, 0, f.length);

  test('joints by index in a table, binds and the identity', () {
    const count = 6, palette = 4;
    final w = random();
    final joints = [for (var i = 0; i < count; i++) random()];
    // A run that starts after another agent's joints.
    const at = 48;
    final table = Float32List(at + count * 16);
    for (var i = 0; i < count; i++) {
      table.setAll(at + i * 16, joints[i].storage);
    }
    final idx = Int32List.fromList([3, -1, 0, 5]);
    // Three binds for four joints. The last joint takes the identity.
    final binds = [random(), random(), random()];
    // Written at a place of a longer list, as into a joint table's range.
    const outAt = 32;
    final out = Float32List(outAt + palette * 16);
    JointInfoMath.write(
      out,
      outAt,
      palette,
      w.storage,
      table,
      at,
      idx,
      JointInfoMath.bindFloats(binds),
    );
    for (var k = 0; k < palette; k++) {
      final posed = Matrix4.identity();
      if (idx[k] >= 0) {
        final j = joints[idx[k]].storage;
        for (var c = 0; c < 4; c++) {
          for (var r = 0; r < 3; r++) {
            posed.storage[c * 4 + r] = j[c * 4 + r];
          }
        }
      }
      final bind = k < binds.length ? binds[k] : Matrix4.identity();
      final want = mirrored((w * posed as Matrix4)..multiply(bind));
      final got = Float32List.sublistView(
        out,
        outAt + k * 16,
        outAt + k * 16 + 16,
      );
      expect(bits(Float32List.fromList(got)), bits(want), reason: 'joint $k');
    }
  });

  test('without a table every joint is the identity', () {
    final w = random();
    final out = Float32List(32);
    JointInfoMath.write(out, 0, 2, w.storage, null, 0, null, null);
    final want = mirrored(w.clone());
    for (var k = 0; k < 2; k++) {
      final got = Float32List.fromList(
        Float32List.sublistView(out, k * 16, k * 16 + 16),
      );
      expect(bits(got), bits(want));
    }
  });
}
