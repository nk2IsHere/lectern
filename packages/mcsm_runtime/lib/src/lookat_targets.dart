import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:vector_math/vector_math.dart';

import 'world.dart';

/// ProceduralLookAt.lua `GenerateLookAtTargets` (REPORT-lookat §1.1) for
/// every agent with `Eye Look-At Properties`: `obj_lookAt<Name>` attached to
/// the agent's root at its `Eye Look-At Position`, and, with
/// `Eye Look-At Child Properties`, `obj_lookAt<Name>Eyes` attached to that
/// at the origin. Existing agents are kept (`AgentExists`). Returns the
/// agents created.
List<String> createLookAtTargets(SliceIndex slice) {
  String? file(Object? handle) => switch (handle) {
    {'file': final String f} when f.isNotEmpty => f,
    _ => null,
  };
  List<double> position(String agent) =>
      switch (slice.agentValue(agent, 'Eye Look-At Position')) {
        [final num x, final num y, final num z] => [
          x.toDouble(),
          y.toDouble(),
          z.toDouble(),
        ],
        _ => const [0.0, 0.0, 0.0],
      };
  final made = <String>[];
  void create(String name, String parent, List<double> at, String props) {
    if (slice.agent(name) != null) return;
    slice.addRuntimeAgent(name, {
      'kind': 'lookAt',
      'skeleton': null,
      'attachAgent': parent,
      'translation': at,
      'rotation': const [0.0, 0.0, 0.0, 1.0],
      'props': [props],
    });
    made.add(name);
  }

  for (final a in [...slice.agents]) {
    if (slice.isRuntimeAgent(a.name)) continue;
    final props = file(slice.agentValue(a.name, 'Eye Look-At Properties'));
    if (props == null) continue;
    final head = 'obj_lookAt${a.name}';
    create(head, a.name, position(a.name), props);
    final child = file(
      slice.agentValue(a.name, 'Eye Look-At Child Properties'),
    );
    if (child != null) create('${head}Eyes', head, const [0, 0, 0], child);
  }
  return made;
}

/// The look-at solver's input (0x826c50, REPORT-lookat §2.4): the target
/// point P in [agent]'s host node frame, from [world] as the previous frame
/// left it. P = the target's world (its [LookAtSpec.targetNode] when it has
/// a skeleton) applied to the offset. The host node's world uses the last
/// absolute pose for stages 0 and 1, the last pose for stage 2. A target
/// named exactly `cam` (0x826e4c: a full-string compare with "cam") is the
/// current [camera]. Null when an agent is missing.
Vector3? lookAtDirection(
  AgentWorld world,
  String agent,
  LookAtSpec spec, {
  String? camera,
}) {
  final slice = world.slice;
  final name = spec.targetAgent == 'cam' ? camera : spec.targetAgent;
  final target = name == null || name.isEmpty ? null : slice.agent(name);
  if (target == null || slice.agent(agent) == null) return null;
  final node = spec.targetNode.isEmpty || target.skeleton == null
      ? null
      : spec.targetNode;
  final p = world
      .worldOf(target.name, joint: node)
      .transformed3(spec.targetOffset);
  final host = world.worldOf(
    agent,
    joint: spec.hostNode,
    pose: world.pose(agent, absolute: spec.stage != 2),
  );
  return (host..invert()).transformed3(p);
}
