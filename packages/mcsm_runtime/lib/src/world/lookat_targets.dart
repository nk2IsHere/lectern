import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:vector_math/vector_math.dart';

import 'world.dart';

/// ProceduralLookAt.lua `GenerateLookAtTargets` for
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

/// The look-at solver's input (see formats/telltale/chore-mixing.md,
/// "Solve"): the target
/// point P in [agent]'s host node frame, from [world] as the previous frame
/// left it. P = the target's world (its [LookAtSpec.targetNode] when it has
/// a skeleton) applied to the offset. The host node's world uses the last
/// absolute pose for stages 0 and 1, the last pose for stage 2. A target
/// named exactly `cam` (a full-string compare with "cam") is the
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
  // The matrices and the target point in scratch (worldInto writes every
  // element; perf: three matrices and a vector per look-at a frame).
  final p = world
      .worldInto(target.name, _target, joint: node)
      .transformed3(spec.targetOffset, _point);
  final host = spec.rotateHostNode
      ? _unrotatedHost(world, agent, spec, _host)
      : world.worldInto(
          agent,
          _host,
          joint: spec.hostNode,
          pose: world.pose(agent, absolute: spec.stage != 2),
        );
  // In scratch: the solver reads it at once (ChoreEngine's look-at).
  return (host..invert()).transformed3(p, _dir);
}

final _target = Matrix4.zero(), _host = Matrix4.zero();
final _point = Vector3.zero(), _dir = Vector3.zero();

/// Rotate Host Node's frame (see formats/telltale/chore-mixing.md, "Rotate
/// Host Node"): the host node's world from
/// the last (final) pose with its local rotation set to identity for the
/// measure, whatever the Compute Stage. With Use Private Node the host is
/// the private node, at zero translation under the host's parent: the
/// parent's world. Without it, the parent's world moved by the host's
/// local translation.
Matrix4 _unrotatedHost(
  AgentWorld world,
  String agent,
  LookAtSpec spec,
  Matrix4 out,
) {
  final slice = world.slice;
  final stem = slice.agent(agent)?.skeleton;
  final sk = stem == null ? null : slice.skeleton(stem);
  final pose = world.pose(agent);
  int? host;
  if (sk != null) {
    for (final (i, j) in sk.joints.indexed) {
      if (j.name == spec.hostNode ||
          j.name == symbolOf(spec.hostNode) ||
          symbolOf(j.name) == spec.hostNode) {
        host = i;
        break;
      }
    }
  }
  if (sk == null || host == null) {
    return world.worldInto(agent, out, joint: spec.hostNode, pose: pose);
  }
  final parent = sk.joints[host].parent;
  final m = parent < 0
      ? world.worldInto(agent, out)
      : world.worldInto(agent, out, joint: sk.joints[parent].name, pose: pose);
  if (spec.usePrivateNode) return m;
  final h = sk.joints[host];
  final t = (pose?[h.name] ?? h.rest).translation;
  return m..translateByVector3(t);
}
