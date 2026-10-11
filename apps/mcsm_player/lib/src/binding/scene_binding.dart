import 'dart:math' as math;

import 'package:flutter_scene/scene.dart';
import 'package:mcsm_look/mcsm_look.dart' show renderScale;
import 'package:mcsm_runtime/mcsm_runtime.dart';
import 'package:mcsm_slice_scene/mcsm_slice_scene.dart' show Log;
import 'package:vector_math/vector_math.dart';

import 'mouth.dart';

/// A property read for the binding (the runtime's property overlay).
typedef PropertyLookup = Object? Function(String agent, String key);

class _AgentNodes {
  _AgentNodes(this.node);
  final Node node;
  final joints = <String, Node>{};
  final scales = <String, Vector3>{};
  final mouths = <String, Node>{};

  /// Mesh nodes with their visibility key: (node, name, hash).
  final meshKeys = <(Node, String, String)>[];

  /// The render scale and the unscaled local transforms of the agent's own
  /// direct child nodes it applies to.
  Vector3 renderScale = Vector3(1, 1, 1);
  final base = <Node, Matrix4>{};

  Matrix4 scaled(Matrix4 m) =>
      renderScale == Vector3(1, 1, 1) ? m : Matrix4.diagonal3(renderScale) * m;
}

/// Applies chore output to the composed scene: joint local transforms, the
/// agent mover, `Runtime: Visible`, `Mesh <stem> - Visible` and the mouth
/// meshes. Values arrive in the
/// Telltale/glTF frame and are mirrored into flutter_scene's
/// (F = diag(1, 1, −1): t → (x, y, −z), q → (−x, −y, z, w);
/// research/2026-10-10/REPORT-flutter-scene-2f.md §5).
class SceneBinding {
  /// [agents] are all the scene's agent names: an agent's subtree ends where
  /// another agent (an attached camera or prop) begins.
  /// [meshes] are each agent's mesh stems (the manifest's `meshes`): their
  /// nodes are `<agent>/<stem>`, or `<stem>` inside a rig.
  /// [sceneValues] gives each agent's scene-level values; its `Scene:
  /// Location Info` is what the `.fscene` already grafted, so only a change
  /// from it re-parents.
  SceneBinding(
    this.root, {
    required Set<String> agents,
    required this.log,
    Map<String, List<String>> meshes = const {},
    PropertyLookup? sceneValues,
  }) : _sceneValues = sceneValues,
       _agentNames = {for (final a in agents) a.toLowerCase()},
       _meshes = {
         for (final MapEntry(:key, :value) in meshes.entries)
           key.toLowerCase(): value,
       } {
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
  final Map<String, List<String>> _meshes;
  final _nodes = <String, Node>{};
  final _agents = <String, _AgentNodes?>{};
  final _logged = <String>{};

  /// Each agent's Mover anchor, in the Telltale frame.
  final _anchors = <String, JointValue>{};

  final PropertyLookup? _sceneValues;

  /// Each agent's `Scene: Location Info` as last applied (the scene's own to
  /// begin with: the `.fscene` grafted it).
  final _applied = <String, LocationInfo?>{};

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
        for (final stem in _meshes[name.toLowerCase()] ?? const <String>[]) {
          final n = a.joints['${node.name}/$stem'] ?? a.joints[stem];
          if (n == null) continue;
          final key = 'Mesh $stem - Visible';
          a.meshKeys.add((n, key, symbolOf(key)));
        }
        return a;
      });

  /// [agent]'s node in the composed scene (case-insensitive).
  Node? agentNode(String agent) => _agent(agent)?.node;

  /// lerp translation, shortest-arc slerp rotation (0x675b10).
  static JointValue _blend(JointValue a, JointValue b, double w) {
    final qa = a.rotation, qb = b.rotation;
    var c = qa.x * qb.x + qa.y * qb.y + qa.z * qb.z + qa.w * qb.w;
    final sign = c < 0 ? -1.0 : 1.0;
    c = c.abs();
    double s0, s1;
    if (1 - c > 1e-6) {
      final o = math.acos(c.clamp(-1.0, 1.0));
      s0 = math.sin((1 - w) * o) / math.sin(o);
      s1 = math.sin(w * o) / math.sin(o);
    } else {
      s0 = 1 - w;
      s1 = w;
    }
    s1 *= sign;
    return JointValue(
      Quaternion(
        s0 * qa.x + s1 * qb.x,
        s0 * qa.y + s1 * qb.y,
        s0 * qa.z + s1 * qb.z,
        s0 * qa.w + s1 * qb.w,
      ),
      a.translation + (b.translation - a.translation) * w,
    );
  }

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
        final m = _mirrored(v, a.scales[joint]!);
        if (identical(n.parent, a.node)) {
          a.base[n] = m;
          n.localTransform = a.scaled(m);
        } else {
          n.localTransform = m;
        }
      }
      final add = state.moverAdditive;
      if (state.mover != null || add != null) {
        // The Mover (0x7daf10): the anchor moves toward the absolute mix by
        // its weight, then takes the additive part (anchor ∘ additive), and
        // is kept and written as the node's local transform.
        final t = Vector3.zero(), q = Quaternion.identity(), s = Vector3.zero();
        a.node.localTransform.decompose(t, q, s);
        final key = agent.toLowerCase();
        var next =
            _anchors[key] ??
            JointValue(
              Quaternion(-q.x, -q.y, q.z, q.w),
              Vector3(t.x, t.y, -t.z),
            );
        if (state.mover case final m?) {
          final w = state.moverWeight;
          next = w >= 0.99999 ? m : _blend(next, m, w);
        }
        if (add != null) next = const JointOps().applyAdditive(next, add);
        _anchors[key] = next;
        a.node.localTransform = _mirrored(next, s);
      }
    }
    final touched = {...states.keys, ...propertyAgents};
    applyRenderScales(touched, props);
    for (final agent in touched) {
      final li = LocationInfo.parse(props(agent, 'Scene: Location Info'));
      if (li == null) continue;
      final key = agent.toLowerCase();
      final was = _applied.putIfAbsent(
        key,
        () => LocationInfo.parse(
          _sceneValues?.call(agent, 'Scene: Location Info'),
        ),
      );
      if (li == was) continue;
      final a = _agent(agent);
      if (a != null && _reparent(agent, a, li)) _applied[key] = li;
    }
    for (final agent in touched) {
      final a = _agent(agent);
      if (a == null) continue;
      if (props(agent, 'Runtime: Visible') case final bool v) {
        a.node.visible = v;
      }
      // A chore key may lack its name (the hash); the scene's props have it.
      for (final (node, name, hash) in a.meshKeys) {
        if (props(agent, hash) ?? props(agent, name) case final bool v) {
          node.visible = v;
        }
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

  /// Render Axis × Global Scale (0x674320: world = T + R·(scale ⊙ c)): the
  /// agent's own direct child nodes (not attached agents) are scaled about
  /// its origin, from their unscaled transforms.
  void applyRenderScales(Iterable<String> agents, PropertyLookup props) {
    for (final agent in agents) {
      final a = _agent(agent);
      if (a == null) continue;
      final s = renderScale(props, agent);
      if (s == a.renderScale) continue;
      a.renderScale = s;
      for (final c in a.node.children) {
        if (_agentNames.contains(c.name.toLowerCase())) continue;
        final m = a.base.putIfAbsent(c, () => c.localTransform.clone());
        c.localTransform = a.scaled(m);
      }
    }
  }

  /// `Scene: Location Info`'s handler (0x4ebfa0): the node moves under the
  /// target agent's root (node [LocationInfo.rootNode] or the agent's own
  /// Symbol) or the joint whose name or Symbol is the node, else under the
  /// scene root when unattached; its local transform becomes the info's
  /// (mirrored) and the Mover restarts there. False (logged once) when the
  /// target isn't found: the node stays where it is.
  bool _reparent(String agent, _AgentNodes a, LocationInfo li) {
    Node? target;
    if (!li.attached) {
      target = root;
    } else if (_agent(li.agent) case final t?) {
      if (li.node == LocationInfo.rootNode || li.node == symbolOf(li.agent)) {
        target = t.node;
      } else {
        for (final MapEntry(key: name, value: n) in t.joints.entries) {
          if (name == li.node || symbolOf(name) == li.node) {
            target = n;
            break;
          }
        }
      }
    }
    if (target == null) {
      _once('$agent: attach target ${li.agent}/${li.node} not found');
      return false;
    }
    if (!identical(a.node.parent, target)) {
      a.node.parent?.remove(a.node);
      target.add(a.node);
    }
    final t = Vector3.zero(), q = Quaternion.identity(), s = Vector3.zero();
    a.node.localTransform.decompose(t, q, s);
    final local = JointValue(
      Quaternion(
        li.rotation[0],
        li.rotation[1],
        li.rotation[2],
        li.rotation[3],
      ),
      Vector3(li.translation[0], li.translation[1], li.translation[2]),
    );
    a.node.localTransform = _mirrored(local, s);
    _anchors[agent.toLowerCase()] = local;
    return true;
  }
}
