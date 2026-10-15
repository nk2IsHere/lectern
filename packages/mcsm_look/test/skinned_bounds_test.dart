import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

/// A random rigid-or-scaled transform.
Matrix4 randomTransform(math.Random r, {bool scale = true}) {
  final q = Quaternion(
    r.nextDouble() - 0.5,
    r.nextDouble() - 0.5,
    r.nextDouble() - 0.5,
    r.nextDouble() - 0.5,
  )..normalize();
  final s = scale ? 0.3 + 2 * r.nextDouble() : 1.0;
  return Matrix4.compose(
    Vector3(
      10 * r.nextDouble() - 5,
      10 * r.nextDouble() - 5,
      10 * r.nextDouble() - 5,
    ),
    q,
    Vector3(s, scale ? 0.3 + 2 * r.nextDouble() : 1, s),
  );
}

void main() {
  test('the placed joint boxes hold every linear-blend vertex in any pose '
      '(joint scales included)', () {
    final r = math.Random(7);
    const joints = 6, verts = 400;
    final inv = [
      for (var j = 0; j < joints; j++) randomTransform(r, scale: false),
    ];
    final pos = <double>[], ji = <int>[], w = <double>[];
    for (var v = 0; v < verts; v++) {
      pos.addAll([for (var a = 0; a < 3; a++) 4 * r.nextDouble() - 2]);
      final raw = [
        for (var k = 0; k < 4; k++) r.nextBool() ? r.nextDouble() : 0.0,
      ];
      if (raw.every((x) => x == 0)) raw[0] = 1;
      final sum = raw.reduce((a, b) => a + b);
      w.addAll([for (final x in raw) x / sum]);
      ji.addAll([for (var k = 0; k < 4; k++) r.nextInt(joints)]);
    }
    final b = SkinnedMeshBounds.fromVertices([
      (positions: pos, joints: ji, weights: w),
    ], inv)!;
    for (var pose = 0; pose < 50; pose++) {
      final world = [for (var j = 0; j < joints; j++) randomTransform(r)];
      final box = Float64List.fromList([
        double.infinity,
        double.infinity,
        double.infinity,
        double.negativeInfinity,
        double.negativeInfinity,
        double.negativeInfinity,
      ]);
      for (var j = 0; j < joints; j++) {
        b.addPlaced(j, world[j], box);
      }
      for (var v = 0; v < verts; v++) {
        final p = Vector3(pos[v * 3], pos[v * 3 + 1], pos[v * 3 + 2]);
        var x = 0.0, y = 0.0, z = 0.0;
        for (var k = 0; k < 4; k++) {
          final wt = w[v * 4 + k];
          if (wt == 0) continue;
          final j = ji[v * 4 + k];
          final s = (world[j] * inv[j] as Matrix4).transformed3(p);
          x += wt * s.x;
          y += wt * s.y;
          z += wt * s.z;
        }
        const eps = 1e-4;
        expect(x, inInclusiveRange(box[0] - eps, box[3] + eps));
        expect(y, inInclusiveRange(box[1] - eps, box[4] + eps));
        expect(z, inInclusiveRange(box[2] - eps, box[5] + eps));
      }
    }
  });

  test('weights that do not sum to 1, or a joint the skin lacks, give no '
      'bounds', () {
    final inv = [Matrix4.identity(), Matrix4.identity()];
    expect(
      SkinnedMeshBounds.fromVertices([
        (positions: [0, 0, 0], joints: [0, 1, 0, 0], weights: [0.5, 0.3, 0, 0]),
      ], inv),
      isNull,
    );
    expect(
      SkinnedMeshBounds.fromVertices([
        (positions: [0, 0, 0], joints: [2, 0, 0, 0], weights: [1, 0, 0, 0]),
      ], inv),
      isNull,
    );
    final b = SkinnedMeshBounds.fromVertices([
      (positions: [1, 2, 3], joints: [1, 0, 0, 0], weights: [1, 0, 0, 0]),
    ], inv)!;
    expect(b.boxes[0], isNull);
    expect(b.boxes[1], [1, 2, 3, 1, 2, 3]);
  });

  test(
    'mirrorZ/mirrorBox: the boxes of a mesh baked into flutter_scene\'s '
    'native frame (F·B·F, positions F·v) are the read ones with z negated',
    () {
      final r = math.Random(3);
      final b = randomTransform(r);
      final f = Matrix4.diagonal3Values(1, 1, -1);
      expect(
        SkinnedMeshBounds.mirrorZ(b).storage,
        (f * b * f as Matrix4).storage,
      );
      final v = Vector3(0.3, -1.2, 2.5);
      final local = b.transformed3(v);
      final baked = SkinnedMeshBounds.mirrorZ(
        b,
      ).transformed3(Vector3(v.x, v.y, -v.z));
      final box = SkinnedMeshBounds.mirrorBox(
        Float64List.fromList([
          local.x,
          local.y,
          local.z,
          local.x,
          local.y,
          local.z,
        ]),
      );
      expect(baked.x, closeTo(box[0], 1e-5));
      expect(baked.y, closeTo(box[1], 1e-5));
      expect(baked.z, closeTo(box[2], 1e-5));
      expect(box[2], box[5]);
    },
  );

  final rigs = Directory(mcsmPath('converted/s1/slices/ep101/rigs'));
  test('every skinned mesh of the ep101 rigs has bounds (weights sum to 1, one '
      'skin per mesh)', () {
    var meshes = 0;
    final missing = <String>[];
    for (final f in rigs.listSync().whereType<File>()) {
      if (!f.path.endsWith('.glb')) continue;
      final all = MeshBounds.readGlb(f.path);
      final skinned = SkinnedMeshBounds.readGlb(f.path);
      meshes += skinned.length;
      for (final MapEntry(:key, :value) in all.entries) {
        if (value.palettes.isNotEmpty && !skinned.containsKey(key)) {
          missing.add('${f.uri.pathSegments.last}: $key');
        }
      }
    }
    expect(meshes, greaterThan(100));
    expect(missing, isEmpty);
  }, skip: rigs.existsSync() ? false : 'no ep101 slice');
}
