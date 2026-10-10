import 'dart:math' as math;

import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

import 'package:mcsm_chore/testing.dart';

void main() {
  final s = math.sqrt1_2;
  final glb = glbBytes(
    nodes: ['root', 'arm'],
    extras: {
      'length': 2.0,
      'boneScale': [1.0, 2.0],
      'boneRotationAdjust': [
        [0.0, 0.0, 0.0, 1.0],
        [0.0, 0.0, s, s],
      ],
    },
    animations: [
      (
        'walk',
        {'layer': 'pose', 'additive': false, 'space': 'local'},
        [
          (1, 'translation', [0, 2], [0, 0, 0, 2, 4, 6], 'LINEAR'),
          // 0 → 90° about z.
          (1, 'rotation', [0, 2], [0, 0, 0, 1, 0, 0, s, s], 'LINEAR'),
          (0, 'translation', [0, 1], [0, 0, 0, 5, 5, 5], 'STEP'),
          (0, 'rotation', [0], [0, 0, 0, 1], 'STEP'),
        ],
      ),
      (
        'walk#root',
        {'layer': 'root', 'additive': false, 'space': 'local'},
        [
          (0, 'translation', [0], [9, 9, 9], 'LINEAR'),
          (0, 'rotation', [0], [0, 0, 0, 1], 'LINEAR'),
        ],
      ),
      (
        'walk#additive',
        {'layer': 'pose', 'additive': true, 'space': 'stored'},
        [
          (1, 'translation', [0], [1, 0, 0], 'LINEAR'),
          (1, 'rotation', [0], [0, 0, 0, 1], 'LINEAR'),
        ],
      ),
    ],
  );

  test(
    'pose tracks sample: LINEAR lerps, rotations interpolate, ends hold',
    () {
      final c = Clip.parse(glb, name: 'walk');
      expect((c.name, c.length), ('walk', 2.0));
      final mid = c.sample('arm', 1)!;
      expect(mid.translation.storage, [1.0, 2.0, 3.0]);
      final half = Quaternion.axisAngle(Vector3(0, 0, 1), math.pi / 4);
      expect(mid.rotation.z, closeTo(half.z, 1e-6));
      expect(mid.rotation.w, closeTo(half.w, 1e-6));
      expect(c.sample('arm', 5)!.translation.storage, [2.0, 4.0, 6.0]);
      expect(c.sample('arm', -1)!.translation.storage, [0.0, 0.0, 0.0]);
    },
  );

  test('STEP holds the previous key', () {
    final c = Clip.parse(glb, name: 'walk');
    expect(c.sample('root', 0.99)!.translation.x, 0);
    expect(c.sample('root', 1)!.translation.x, 5);
  });

  test('#root is not loaded; #additive is its own layer; extras per bone', () {
    final c = Clip.parse(glb, name: 'walk');
    expect(c.pose.keys.toSet(), {'root', 'arm'});
    expect(c.additive.keys, ['arm']);
    expect(c.sample('root', 0)!.translation.x, 0, reason: 'not #root (9)');
    expect(c.sample('arm', 0, additive: true)!.translation.x, 1);
    expect(c.sample('nope', 0), isNull);
    expect(c.boneScale, [1.0, 2.0]);
    expect(c.boneRotationAdjust[1].z, closeTo(s, 1e-6));
  });

  test('additive in stored space onto a local pose: T + R·(S·(Q·Ta))', () {
    final c = Clip.parse(glb, name: 'walk');
    final ops = c.jointOps(1);
    final base = JointValue(Quaternion.identity(), Vector3(1, 0, 0));
    final r = ops.applyAdditive(
      base,
      JointValue(Quaternion.identity(), Vector3(1, 0, 0)),
    );
    // Q = I; S = 2; R = 90° about z: (1,0,0) → (0,2,0).
    expect(r.translation.x, closeTo(1, 1e-6));
    expect(r.translation.y, closeTo(2, 1e-6));
  });

  test('property values come from the sidecar', () {
    final c = Clip.parse(
      glbBytes(nodes: [], animations: [], extras: {'length': 1.0}),
      name: 'talk',
      sidecar: {
        'values': [
          {
            'name': 'adabdb16901a7989',
            'kind': 'property',
            'type': 'KeyframedValue<String>',
            'value': kv('String', 'adabdb16901a7989', [
              sample(0, 'U', 1),
              sample(0.1, 'Default', 1),
            ]),
          },
        ],
      },
    );
    final mouth = c.properties['adabdb16901a7989']!;
    expect(mouth.values.step(0.05), 'U');
    expect(mouth.values.step(0.2), 'Default');
  });

  test('mover values (kind 4) come from the sidecar', () {
    final c = Clip.parse(
      glbBytes(nodes: [], animations: [], extras: {'length': 1.0}),
      name: 'lunge',
      sidecar: {
        'values': [
          {
            'name': 'e469742866da9111',
            'kind': 'mover',
            'value': kv('Transform', 'e469742866da9111', [
              sample(0, {
                r'$type': 'Transform',
                'mRot': [0.0, 0.0, 0.0, 1.0],
                'mTrans': [0.0, 0.0, 0.0],
              }),
              sample(1, {
                r'$type': 'Transform',
                'mRot': [0.0, 0.0, 0.0, 1.0],
                'mTrans': [0.0, 0.0, 1.0],
              }),
            ], flags: 0x4090000),
          },
        ],
      },
    );
    final m = c.movers.single;
    expect((m.kind, m.additive), (4, true));
    expect(m.transformAt(0.5)!.translation[2], closeTo(0.5, 1e-6));
    expect(c.properties, isEmpty);
  });
}
