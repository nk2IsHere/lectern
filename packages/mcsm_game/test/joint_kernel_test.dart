// The build's posing: the kernel's joints and skin rows are vector_math's
// products bit for bit, and the joint system over the sim store's poses gives
// the same rows on one isolate and on two workers.
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_game/src/look/joints/joint_binds.dart';
import 'package:mcsm_game/src/look/joints/joint_kernel.dart';
import 'package:mcsm_game/src/look/joints/joint_worlds.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart'
    show JointValue, SkeletonData, SkeletonJoint;
import 'package:prismarine_ecs/prismarine_ecs.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

/// A skeleton of [n] joints with parents after some children, rotations
/// with zero components and random rests.
SkeletonData _skeleton(math.Random r, int n) => SkeletonData([
  for (var i = 0; i < n; i++)
    SkeletonJoint(
      'j$i',
      i == 0 ? -1 : (i == 2 ? 4 : (i == 4 ? r.nextInt(2) : r.nextInt(i))),
      JointValue(_rotation(r), Vector3.random(r) * 3.0),
      const {},
    ),
]);

Quaternion _rotation(math.Random r) {
  final q = Quaternion(
    r.nextBool() ? 0.0 : r.nextDouble() - 0.5,
    r.nextDouble() - 0.5,
    r.nextBool() ? -0.0 : r.nextDouble() - 0.5,
    r.nextDouble(),
  );
  return q..normalize();
}

/// The joints and skin rows as JointPoser and the old skin rows made them.
(Float32List, Float32List) _reference(
  SkeletonData sk,
  Map<String, JointValue> pose,
) {
  final n = sk.joints.length;
  final joints = Float32List(n * 16), rows = Float32List(n * 12);
  final t = Matrix4.zero(), one = Vector3(1, 1, 1);
  List<int> chain(int i) =>
      [for (var k = i; k >= 0; k = sk.joints[k].parent) k].reversed.toList();
  for (var i = 0; i < n; i++) {
    final m = Matrix4.identity(), rest = Matrix4.identity();
    for (final k in chain(i)) {
      final j = sk.joints[k];
      final v = pose[j.name] ?? j.rest;
      t.setFromTranslationRotationScale(v.translation, v.rotation, one);
      m.multiply(t);
      t.setFromTranslationRotationScale(
        j.rest.translation,
        j.rest.rotation,
        one,
      );
      rest.multiply(t);
    }
    joints.setAll(i * 16, m.storage);
    final e = (m.clone()..multiply(Matrix4.inverted(rest))).storage;
    for (var r = 0; r < 3; r++) {
      for (var c = 0; c < 4; c++) {
        rows[i * 12 + r * 4 + c] = e[c * 4 + r];
      }
    }
  }
  return (joints, rows);
}

void _sameBits(Float32List a, Float32List b) {
  expect(
    Uint32List.sublistView(a),
    Uint32List.sublistView(b),
    reason: 'bits differ',
  );
}

void main() {
  test('the kernel gives the products of vector_math bit for bit', () {
    final r = math.Random(7);
    final binds = JointBinds();
    final kernel = JointKernel();
    for (var round = 0; round < 20; round++) {
      final sk = _skeleton(r, 5 + r.nextInt(40));
      final n = sk.joints.length;
      // A pose of some joints in another order, the rest at rest.
      final names = [
        for (final j in sk.joints)
          if (r.nextInt(4) != 0) j.name,
      ]..shuffle(r);
      final keys = PoseKeys(names);
      final pose = <String, JointValue>{
        for (final name in names)
          name: JointValue(_rotation(r), Vector3.random(r) * 2.0),
      };
      final flat = Float32List(names.length * 7);
      for (var i = 0; i < names.length; i++) {
        final v = pose[names[i]]!;
        flat.setAll(i * 7, [
          v.rotation.x,
          v.rotation.y,
          v.rotation.z,
          v.rotation.w,
          v.translation.x,
          v.translation.y,
          v.translation.z,
        ]);
      }
      final b = binds.rowOf(sk, keys, keys);
      final joints = Float32List(n * 16 + 16), rows = Float32List(n * 12 + 12);
      kernel.pose(binds.views, b, flat, 0, names.length, joints, 16, rows, 12);
      final (wantJoints, wantRows) = _reference(sk, pose);
      _sameBits(Float32List.sublistView(joints, 16), wantJoints);
      _sameBits(Float32List.sublistView(rows, 12), wantRows);
    }
    binds.close();
  });

  for (final workers in [0, 2]) {
    test('the joint system over the sim store on $workers workers', () async {
      final r = math.Random(11);
      final w = FrameWriter.create(
        simSchema,
        capacity: 64,
        pools: {'Pose.joints': 4096, 'LookState.meshList': 64},
      );
      final t = SimTables(w);
      final binds = JointBinds();
      final sk = _skeleton(r, 30);
      final keys = PoseKeys([for (final j in sk.joints) j.name]);
      final b = binds.rowOf(sk, keys, keys);
      final rowsTable = JointRowViews.create(64, 64 * 30);
      final v = JointRowViews(rowsTable);
      w.begin(1);
      for (var i = 0; i < 40; i++) {
        final id = w.spawn();
        t.pose.add(id);
        t.pose.setSkeleton(id, 3);
        t.pose.writeJoints(
          id,
          Float32List.fromList([
            for (var k = 0; k < 30; k++) ...[
              ..._rotation(r).storage,
              ...(Vector3.random(r) * 2.0).storage,
            ],
          ]),
        );
        v.bind[id] = i.isEven ? b : -1;
        v.skeleton[id] = 3;
        v.skin[id] = i % 3 == 0 ? 1 : 0;
        rowsTable
          ..place(3, id, 30)
          ..place(4, id, 30);
      }
      w.publish();
      final reader = FrameReader.attach(simSchema, w.describe());
      reader.listen((_) {}, keep: true);
      w.begin(2);
      w.publish();
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(reader.bindFrame(1), isTrue);
      final rt = SimTables(reader);
      final local = JointWorlds(rt, binds.views, v);
      WorkerPool? pool;
      final Schedule s;
      if (workers == 0) {
        s = Schedule(reader, [local]);
      } else {
        pool = await WorkerPool.spawn(
          reader,
          workers: workers,
          setup: jointSystems,
          context: (binds.describe(), rowsTable.describe()),
        );
        s = Schedule(reader, pool.systems, pool: pool);
      }
      s.run();
      final kernel = JointKernel();
      final joints = Float32List(30 * 16), rows = Float32List(30 * 12);
      for (var id = 0; id < 40; id++) {
        if (v.bind[id] < 0) continue;
        kernel.pose(
          binds.views,
          b,
          rt.pose.jointsData,
          rt.pose.jointsOffset(id),
          30,
          joints,
          0,
          rows,
          0,
        );
        final at = v.jointsAt[id];
        _sameBits(Float32List.sublistView(v.joints, at, at + 30 * 16), joints);
        if (v.skin[id] != 0) {
          final ra = v.rowsAt[id];
          _sameBits(Float32List.sublistView(v.rows, ra, ra + 30 * 12), rows);
        }
      }
      await pool?.close();
      reader.close();
      await w.close();
      rowsTable.close();
      binds.close();
    });
  }
}
