import 'package:flutter_scene/scene.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart';
import 'package:vector_math/vector_math.dart';

import 'mouth.dart';

typedef Log = void Function(String message);

/// A property read for the binding (the runtime's property overlay).
typedef PropertyLookup = Object? Function(String agent, String key);

class _AgentNodes {
  _AgentNodes(this.node);
  final Node node;
  final joints = <String, Node>{};
  final scales = <String, Vector3>{};
  final mouths = <String, Node>{};
}

/// Applies chore output to the composed scene: joint local transforms, the
/// agent mover, `Runtime: Visible` and the mouth meshes. Values arrive in the
/// Telltale/glTF frame and are mirrored into flutter_scene's
/// (F = diag(1, 1, −1): t → (x, y, −z), q → (−x, −y, z, w);
/// research/2026-10-10/REPORT-flutter-scene-2f.md §5).
class SceneBinding {
  /// [agents] are all the scene's agent names: an agent's subtree ends where
  /// another agent (an attached camera or prop) begins.
  SceneBinding(this.root, {required Set<String> agents, required this.log})
    : _agentNames = {for (final a in agents) a.toLowerCase()} {
    void walk(Node n) {
      final lower = n.name.toLowerCase();
      if (_agentNames.contains(lower) && !_nodes.containsKey(lower)) {
        _nodes[lower] = n;
      }
      for (final c in n.children) {
        walk(c);
      }
    }

    walk(root);
  }

  final Node root;
  final Log log;
  final Set<String> _agentNames;
  final _nodes = <String, Node>{};
  final _agents = <String, _AgentNodes?>{};
  final _logged = <String>{};

  static final _mouth = RegExp(r'_mouth([A-Za-z]+)$');

  void _once(String message) {
    if (_logged.add(message)) log(message);
  }

  _AgentNodes? _agent(String name) =>
      _agents.putIfAbsent(name.toLowerCase(), () {
        final node = _nodes[name.toLowerCase()];
        if (node == null) return null;
        final a = _AgentNodes(node);
        void walk(Node n) {
          for (final c in n.children) {
            if (_agentNames.contains(c.name.toLowerCase())) continue;
            a.joints.putIfAbsent(c.name, () {
              final t = Vector3.zero(), s = Vector3.zero();
              c.localTransform.decompose(t, Quaternion.identity(), s);
              a.scales[c.name] = s;
              return c;
            });
            if (_mouth.firstMatch(c.name) case final m?) {
              a.mouths[m.group(1)!] = c;
            }
            walk(c);
          }
        }

        walk(node);
        return a;
      });

  /// [agent]'s node in the composed scene (case-insensitive).
  Node? agentNode(String agent) => _agent(agent)?.node;

  static Matrix4 _mirrored(JointValue v, Vector3 scale) => Matrix4.compose(
    Vector3(v.translation.x, v.translation.y, -v.translation.z),
    Quaternion(-v.rotation.x, -v.rotation.y, v.rotation.z, v.rotation.w),
    scale,
  );

  /// Writes [states]; visibility and mouths come from [props] for those agents
  /// and any in [propertyAgents].
  void apply(
    Map<String, AgentState> states,
    PropertyLookup props, {
    Iterable<String> propertyAgents = const [],
  }) {
    for (final MapEntry(key: agent, value: state) in states.entries) {
      final a = _agent(agent);
      if (a == null) {
        _once('no node for agent $agent');
        continue;
      }
      for (final MapEntry(key: joint, value: v) in state.pose.entries) {
        final n = a.joints[joint];
        if (n == null) {
          _once('$agent: no joint node $joint');
          continue;
        }
        n.localTransform = _mirrored(v, a.scales[joint]!);
      }
      if (state.mover case final m?) {
        final s = Vector3.zero();
        a.node.localTransform.decompose(Vector3.zero(), Quaternion.identity(), s);
        a.node.localTransform = _mirrored(m, s);
      }
    }
    for (final agent in {...states.keys, ...propertyAgents}) {
      final a = _agent(agent);
      if (a == null) continue;
      if (props(agent, 'Runtime: Visible') case final bool v) {
        a.node.visible = v;
      }
      final mouth = mouthVisibility(
        props(agent, 'Speaker - Mouth Shape'),
        a.mouths.keys.toSet(),
      );
      if (mouth != null) {
        for (final MapEntry(:key, :value) in mouth.entries) {
          a.mouths[key]!.visible = value;
        }
      }
    }
  }
}
