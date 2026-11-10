import 'dart:typed_data';

import 'package:mcsm_look/mcsm_look.dart';
import 'package:test/test.dart';

/// An agent at [world] (Matrix4 storage) whose `root` joint's skinning
/// rows are [root] (null: no skeleton).
S2SceneAgent _agent(Float32List world, Float32List? root) => S2SceneAgent(
  name: 'Nell',
  keys: (_) => null,
  position: const [0, 0, 0],
  rotation: const [0, 0, 0, 1],
  world: world,
  bones: root == null ? null : (_) => root,
);

void main() {
  // The agent stands at (−24.8, 2.04, 12.7); its root joint, posed seated
  // at Nell's stall, lies 0.69 m below its rest place (rest y 0.769, posed
  // 0.079). [ORACLE2 ep201 BeaconTown free walk, Nell's shop]
  final world = Float32List(16)
    ..[0] = 1
    ..[5] = 1
    ..[10] = 1
    ..[12] = -24.8
    ..[13] = 2.04
    ..[14] = 12.7
    ..[15] = 1;
  final seated = Float32List.fromList([
    1, 0, 0, 0, //
    0, 1, 0, -0.69, //
    0, 0, 1, 0,
  ]);

  test('a skinned agent is culled where its root joint is posed', () {
    final w = s2ViewWorld(_agent(world, seated));
    // The rest-pose eyelids' centre (0, 1.82, 0.25) lands 0.69 m lower.
    final s = s2WorldSphere((x: 0.0, y: 1.82, z: 0.25, r: 0.2), w);
    expect(s.x, closeTo(-24.8, 1e-5));
    expect(s.y, closeTo(2.04 + 1.82 - 0.69, 1e-5));
    expect(s.z, closeTo(12.95, 1e-5));
    expect(s.r, closeTo(0.2, 1e-6));
  });

  test('an agent without a skeleton is culled at its world', () {
    expect(identical(s2ViewWorld(_agent(world, null)), world), isTrue);
  });

  test('the main pass tests depth only with Render Depth Test', () {
    for (final translucent in [false, true]) {
      expect(
        s2MeshDrawState(0, translucent: translucent, blendMode: 1).depthTest,
        isTrue,
      );
      expect(
        s2MeshDrawState(
          0,
          translucent: translucent,
          blendMode: 1,
          depthTest: false,
        ).depthTest,
        isFalse,
      );
    }
  });
}
