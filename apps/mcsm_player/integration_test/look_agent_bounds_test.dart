// The tests read flutter_scene's render layer (0.24.3 is pinned).
// ignore_for_file: invalid_use_of_internal_member, implementation_imports
import 'dart:ui' show Size;

import 'package:flutter_scene/scene.dart';
import 'package:flutter_scene/src/render/viewport_camera.dart'
    show cullingFrustum;
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_look_scene/mcsm_look_scene.dart';
import 'package:vector_math/vector_math.dart';

bool gpuAvailable() {
  try {
    Scene();
    return true;
  } catch (_) {
    return false;
  }
}

/// AgentBounds' view culling on a synthetic skinned agent, in the macOS app:
/// `flutter test integration_test/look_agent_bounds_test.dart -d macos`.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  if (!gpuAvailable()) {
    test(
      'AgentBounds tests need a GPU',
      () => markTestSkipped('no Impeller GPU context'),
    );
    return;
  }

  setUpAll(Scene.initializeStaticResources);

  /// An agent at the origin with one joint and a skinned mesh node named
  /// `body` whose single vertex box (bind space) is [lo]–[hi].
  (Node agent, Node joint, AgentBounds bounds) skinnedAgent(
    Vector3 lo,
    Vector3 hi, {
    Matrix4? inverseBind,
  }) {
    final inv = inverseBind ?? Matrix4.identity();
    final joint = Node(name: 'joint');
    final body = Node(
      name: 'body',
      mesh: Mesh(CuboidGeometry(Vector3(1, 1, 1)), UnlitMaterial()),
    );
    body.skin = Skin()
      ..joints.add(joint)
      ..inverseBindMatrices.add(inv);
    final agent = Node(name: 'A')
      ..add(joint)
      ..add(body);
    final sb = SkinnedMeshBounds.fromVertices(
      [
        (
          positions: [lo.x, lo.y, lo.z, hi.x, hi.y, hi.z],
          joints: [0, 0, 0, 0, 0, 0, 0, 0],
          weights: [1, 0, 0, 0, 1, 0, 0, 0],
        ),
      ],
      [inv],
    )!;
    final bounds = AgentBounds(
      [('A', agent, const [])],
      agentNodes: {agent},
      skinnedOf: (mesh) => mesh == 'body.d3dmesh' ? sb : null,
    );
    return (agent, joint, bounds);
  }

  Frustum view(Vector3 eye, Vector3 target) => cullingFrustum(
    PerspectiveCamera(
      position: eye,
      target: target,
    ).getViewTransform(const Size(64, 64)),
  );

  testWidgets('a skinned agent is outside a view its posed vertex boxes miss, '
      'inside one they reach; its box follows the joints', (tester) async {
    final (agent, joint, bounds) = skinnedAgent(
      Vector3(-0.5, 0, -0.5),
      Vector3(0.5, 2, 0.5),
    );
    final scene = Scene()..add(agent);
    scene.update(1 / 60);
    bounds.beginFrame(scene.renderScene);
    final body = bounds.byAgent['A']!;
    expect(body.bounded, hasLength(1));
    // Looking at the agent: inside; looking away: outside.
    expect(
      bounds.outside(body, view(Vector3(0, 1, 5), Vector3(0, 1, 0))),
      isFalse,
    );
    expect(
      bounds.outside(body, view(Vector3(0, 1, 5), Vector3(0, 1, 10))),
      isTrue,
    );
    // The joint moves 20 to the side: the old view misses it, a view of the
    // new place sees it.
    joint.localTransform = Matrix4.translation(Vector3(20, 0, 0));
    scene.update(1 / 60);
    bounds.beginFrame(scene.renderScene);
    expect(
      bounds.outside(body, view(Vector3(0, 1, 5), Vector3(0, 1, 0))),
      isTrue,
    );
    expect(
      bounds.outside(body, view(Vector3(20, 1, 5), Vector3(20, 1, 0))),
      isFalse,
    );
    // Culling off: nothing is outside.
    AgentBounds.enabled = false;
    addTearDown(() => AgentBounds.enabled = true);
    expect(
      bounds.outside(body, view(Vector3(0, 1, 5), Vector3(0, 1, 10))),
      isFalse,
    );
  });

  testWidgets('a mesh whose skin uses other inverse binds (neither as read '
      'nor mirrored) is never culled', (tester) async {
    final (agent, joint, bounds) = skinnedAgent(
      Vector3(-0.5, 0, -0.5),
      Vector3(0.5, 2, 0.5),
    );
    final body = agent.children.firstWhere((n) => n.name == 'body');
    body.skin!.inverseBindMatrices[0] = Matrix4.translation(Vector3(1, 2, 3));
    final scene = Scene()..add(agent);
    scene.update(1 / 60);
    bounds.beginFrame(scene.renderScene);
    final b = bounds.byAgent['A']!;
    expect(b.bounded, isEmpty);
    expect(
      bounds.outside(b, view(Vector3(0, 1, 5), Vector3(0, 1, 10))),
      isFalse,
    );
  });
}
