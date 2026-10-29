import 'dart:typed_data';

import 'package:flutter_scene/fscene.dart' show ForeignComponent;
import 'package:flutter_scene/scene.dart';
import 'package:mcsm_game/mcsm_game.dart' show PackedPose, PoseKeys;
import 'package:mcsm_look/mcsm_look.dart' show renderScale;
import 'package:mcsm_runtime/mcsm_runtime.dart';
import 'package:mcsm_slice_scene/mcsm_slice_scene.dart' show Log;
import 'package:vector_math/vector_math.dart';

/// A property read for the binding (the runtime's property overlay).
typedef PropertyLookup = Object? Function(String agent, String key);

class _AgentNodes {
  _AgentNodes(this.node);
  final Node node;
  final joints = <String, Node>{};
  final scales = <String, Vector3>{};

  /// [joints], [scales] and the write records by joint index of a packed
  /// pose's skeleton ([packedKeys]).
  PoseKeys? packedKeys;
  List<Node?> packedNodes = const [];
  List<Vector3?> packedScales = const [];
  List<_JointWrite?> packedWrites = const [];

  /// Mesh nodes with their visibility key: (node, name, hash).
  final meshKeys = <(Node, String, String)>[];

  /// The agent's mesh nodes by lower-cased mesh stem (`<agent>/<stem>`), and
  /// whether it has alternates its "D3D Mesh" switches between (SP4f).
  final meshByStem = <String, Node>{};
  bool hasAltMeshes = false;

  /// The "D3D Mesh" stem shown instead of the meshes as loaded ("" none).
  String? shownMesh;

  /// Each drawable's visibility as the .fscene loaded it.
  final loaded = <Node, bool>{};

  /// The agent's own drawables (mesh nodes and leaves of its subtree, not
  /// attached agents'): `Runtime: Visible` hides these, never the node (the
  /// exe's visibility is per agent; attached agents draw on).
  final drawables = <Node>[];
  bool visible = true;

  /// The render scale and the unscaled local transforms of the agent's own
  /// direct child nodes it applies to.
  Vector3 renderScale = Vector3(1, 1, 1);
  final base = <Node, Matrix4>{};

  /// The source agent this agent shares a skeleton with and their joint
  /// pairs by name (SceneBinding._copySharedPoses), kept per source.
  (_AgentNodes, List<_SharePair>)? sharePairs;

  /// The joint nodes [sharePairs]' copy writes (pairs without a mesh on
  /// either side): while the share holds, the copy overwrites whatever the
  /// agent's own pose wrote there.
  Set<Node> shareCovered = const {};

  /// Each joint node's local transform as the rig loaded it: the skeleton's
  /// rest pose (the GLB's node TRS), and the rest globals built from it in
  /// the agent's frame.
  final rest = <Node, Matrix4>{};
  final _restGlobal = <Node, Matrix4>{};

  /// [n]'s rest transform in the agent's frame: its rest local through its
  /// joint parents' (a root joint's parent is the agent node).
  Matrix4 restGlobal(Node n) {
    final cached = _restGlobal[n];
    if (cached != null) return cached;
    final local = rest[n] ?? n.localTransform;
    final p = n.parent;
    final g = p != null && !identical(p, node) && rest.containsKey(p)
        ? restGlobal(p) * local
        : local.clone();
    return _restGlobal[n] = g;
  }

  Matrix4 scaled(Matrix4 m) =>
      renderScale.x == 1 && renderScale.y == 1 && renderScale.z == 1
      ? m
      : Matrix4.diagonal3(renderScale) * m;
}

/// A sharer's joint and the source's of the same name, with the rest
/// correction between the two skeletons (SceneBinding._copySharedPoses):
/// [correction] = R_src⁻¹ · R_sharer (rest globals in each agent's frame)
/// and the inverse of the joint parent's, null where the rests are equal.
final class _SharePair {
  _SharePair(this.sharer, this.source, this.correction, this.parentInverse);
  final Node sharer, source;
  final Matrix4? correction, parentInverse;
}

/// A joint node's last write ([SceneBinding.apply]): the value (rotation
/// x, y, z, w, translation x, y, z) and a copy of the matrix written, plus
/// the matrix the binding put on the node, rewritten in place while the node
/// still holds it.
final class _JointWrite {
  final value = Float32List(7);
  bool valid = false;
  final written = Matrix4.zero();
  Matrix4? own;

  /// A root joint's unscaled matrix this binding put in the agent's `base`
  /// map, rewritten in place while the map still holds it.
  Matrix4? base;

  /// Whether [v] equals the value last written (as `==` on its components).
  bool holds(JointValue v) {
    if (!valid) return false;
    final q = v.rotation, t = v.translation;
    return value[4] == t.x &&
        value[5] == t.y &&
        value[6] == t.z &&
        value[0] == q.x &&
        value[1] == q.y &&
        value[2] == q.z &&
        value[3] == q.w;
  }

  void hold(JointValue v) {
    final q = v.rotation, t = v.translation;
    value
      ..[0] = q.x
      ..[1] = q.y
      ..[2] = q.z
      ..[3] = q.w
      ..[4] = t.x
      ..[5] = t.y
      ..[6] = t.z;
    valid = true;
  }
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
    JointValue Function(String agent)? localOf,
    JointValue? Function(String agent)? anchorOf,
    bool Function(String agent)? runtimeOnly,
    bool Function(String agent)? agentLive,
  }) : _sceneValues = sceneValues,
       _agentLive = agentLive,
       _localOf = localOf,
       _anchorOf = anchorOf,
       _runtimeOnly = runtimeOnly,
       _agentNames = {for (final a in agents) lowerName(a)},
       _meshes = {
         for (final MapEntry(:key, :value) in meshes.entries)
           lowerName(key): value,
       } {
    // An agent's node is the one the .fscene marks `telltale.agent`: a rig's
    // own nodes can share another agent's name (the mine carts' rig mesh
    // node "obj_mineCart" sits in obj_mineCartJesse, obj_mineCartAxel, …,
    // while obj_mineCart is an agent of its own). A name match without the
    // marker only stands in for an agent no marked node names.
    final unmarked = <String, Node>{};
    void walk(Node n) {
      final lower = lowerName(n.name);
      if (_agentNames.contains(lower) && !_nodes.containsKey(lower)) {
        if (_isAgentNode(n)) {
          _nodes[lower] = n;
        } else {
          unmarked.putIfAbsent(lower, () => n);
        }
      }
      for (final c in n.children) {
        walk(c);
      }
    }

    walk(root);
    for (final MapEntry(:key, :value) in unmarked.entries) {
      _nodes.putIfAbsent(key, () => value);
    }
  }

  static bool _isAgentNode(Node n) => n.getComponents<ForeignComponent>().any(
    (f) => f.spec.type == 'telltale.agent',
  );

  final Node root;
  final Log log;
  final Set<String> _agentNames;

  /// The scene's agent names (lower-cased): a host's first apply covers them
  /// all, so the game's start visibility (resolved through the prop chain)
  /// wins over the .fscene's.
  Iterable<String> get agentNames => _agentNames;
  final Map<String, List<String>> _meshes;
  final _nodes = <String, Node>{};
  final _agents = <String, _AgentNodes?>{};
  final _logged = <String>{};

  /// Each agent's local transform from the runtime's world model (the Mover
  /// anchor, 0x7daf10), in the Telltale frame.
  final JointValue Function(String agent)? _localOf;

  /// The placement the game holds for an agent (null: never placed, so the
  /// scene's grafted transform stands).
  final JointValue? Function(String agent)? _anchorOf;

  final PropertyLookup? _sceneValues;

  /// Agents the runtime created (look-at targets): no node, nothing to log.
  final bool Function(String agent)? _runtimeOnly;

  /// Whether the game has a live agent of that name (any scene); null: only
  /// this binding's agents count.
  final bool Function(String agent)? _agentLive;

  /// Each agent's `Scene: Location Info` as last applied (the scene's own to
  /// begin with: the `.fscene` grafted it).
  final _applied = <String, LocationInfo?>{};

  /// Each agent's placement as last written to its node.
  final _placed = <String, JointValue>{};

  void _once(String message) {
    if (_logged.add(message)) log(message);
  }

  _AgentNodes? _agent(String name) {
    // A hit without putIfAbsent's capturing closure (perf4: every binding,
    // the UI hosts' too, looks every agent of the game's states up each
    // frame).
    final key = lowerName(name);
    final hit = _agents[key];
    if (hit != null || _agents.containsKey(key)) return hit;
    return _agents[key] = _newAgent(name);
  }

  _AgentNodes? _newAgent(String name) {
    final node = _nodes[lowerName(name)];
    if (node == null) return null;
    final a = _AgentNodes(node);
    void walk(Node n) {
      for (final c in n.children) {
        // Another agent's node ends the walk; a mesh node that merely
        // shares its agent's name (a rigid mesh agent) is the agent's own.
        if (identical(_nodes[lowerName(c.name)], c)) continue;
        if (c.mesh != null || c.children.isEmpty) a.drawables.add(c);
        a.joints.putIfAbsent(c.name, () {
          final t = Vector3.zero(), s = Vector3.zero();
          c.localTransform.decompose(t, Quaternion.identity(), s);
          a.scales[c.name] = s;
          a.rest[c] = c.localTransform.clone();
          return c;
        });
        final prefix = '${node.name}/';
        if (c.name.startsWith(prefix)) {
          a.meshByStem[c.name.substring(prefix.length).toLowerCase()] = c;
          // As loaded: the prop's mesh shows, the alternates are hidden. A
          // mesh node from a prefab has children, so it isn't one of the
          // drawables below; without this, going back to the loaded meshes
          // showed every alternate at once (a struggle's A prompt after a
          // keyboard struggle drew all ten key and button meshes, 2026-10-24).
          a.loaded[c] = c.visible;
          if (c.getComponents<ForeignComponent>().any(
            (f) => f.spec.type == 'telltale.altMesh',
          )) {
            a.hasAltMeshes = true;
          }
        }
        walk(c);
      }
    }

    walk(node);
    // The .fscene's start visibility sits on the agent node: it moves to the
    // agent's own drawables, so attached agents draw on.
    for (final d in a.drawables) {
      _own[d] = d.visible;
      a.loaded[d] = d.visible;
    }
    if (!node.visible) {
      node.visible = true;
      a.visible = false;
      for (final d in a.drawables) {
        d.visible = false;
      }
    }
    for (final stem in _meshes[lowerName(name)] ?? const <String>[]) {
      final n = a.joints['${node.name}/$stem'] ?? a.joints[stem];
      if (n == null) continue;
      final key = 'Mesh $stem - Visible';
      a.meshKeys.add((n, key, symbolOf(key)));
    }
    return a;
  }

  /// An agent the game created at run time, realized as [node] under
  /// [root] (S1's menus clone their buttons): bound like the scene's own
  /// from now on. [meshes] are its mesh stems.
  void addAgent(String agent, Node node, {List<String> meshes = const []}) {
    final lower = lowerName(agent);
    _agentNames.add(lower);
    _nodes[lower] = node;
    _nodesVersion++;
    _meshes[lower] = meshes;
    _agents.remove(lower);
    _seenVersion.remove(lower);
    _applied.remove(lower);
    _placed.remove(lower);
    _added.add(agent);
  }

  /// Meshes "D3D Mesh" asked for that their agent didn't load: (agent,
  /// stem), drained by the host, which realizes each and calls [addMesh].
  final missingMeshes = <(String, String)>[];
  final _requestedMeshes = <String>{};

  /// [node] (realized from the slice's `meshes/<stem>.glb`, under [agent]'s
  /// node) joins the agent's meshes; the next apply shows it if "D3D Mesh"
  /// names it.
  void addMesh(String agent, String stem, Node node) {
    final a = _agent(agent);
    if (a == null) return;
    a.meshByStem[stem.toLowerCase()] = node;
    a.drawables.add(node);
    // The agent's render scale (applyRenderScales scaled its children when
    // it last changed).
    if (identical(node.parent, a.node)) {
      final m = a.base.putIfAbsent(node, () => node.localTransform.clone());
      node.localTransform = a.scaled(m);
    }
    a.loaded[node] = false;
    a.shownMesh = '\u0000';
    _seenVersion.remove(lowerName(agent));
    _added.add(agent);
  }

  /// A runtime agent destroyed: its name stops resolving to [node] (not to a
  /// newer agent of the name already added), so writes before a re-created
  /// one is realized can't land on the dead node.
  void removeAgent(String agent, Node node) {
    final lower = lowerName(agent);
    if (!identical(_nodes[lower], node)) return;
    _nodes.remove(lower);
    _nodesVersion++;
    _meshes.remove(lower);
    _agents.remove(lower);
    _seenVersion.remove(lower);
    _applied.remove(lower);
    _placed.remove(lower);
    _added.remove(agent);
  }

  /// Agents added since the last apply: read once whatever their versions.
  final _added = <String>[];

  /// [agent]'s node in the composed scene (case-insensitive).
  Node? agentNode(String agent) => _agent(agent)?.node;

  static Matrix4 _mirrored(JointValue v, Vector3 scale) => Matrix4.compose(
    Vector3(v.translation.x, v.translation.y, -v.translation.z),
    Quaternion(-v.rotation.x, -v.rotation.y, v.rotation.z, v.rotation.w),
    scale,
  );

  static final _t = Vector3.zero();
  static final _q = Quaternion.identity();

  // [apply]'s placement: the matrix this binding gave each agent node.
  final _placeOwn = Expando<Matrix4>('agent placement');

  /// Each agent node's own scale, read once from its transform as the scene
  /// loaded it: placements write the world model's rotation and
  /// translation with it. Read back from the node's matrix every frame, it
  /// grew with any rotation off unit length: compose scales the rotation
  /// part by |q|², decompose returns that as scale, and the next frame
  /// composed again on top. A QTE's in-world arrow, re-attached by
  /// QuickTimeEvent_UI.lua every frame with |q|² ≈ 1.00004, reached a
  /// scale of ~10⁹ and drew screen-sized flickering triangles (Ep105
  /// skylandThroneRoomNight, run 20261027-213511 dump 25).
  final _ownScale = Expando<Vector3>('agent node scale');
  Vector3 _scaleOf(Node n) => _ownScale[n] ??= () {
    final s = Vector3.zero();
    n.localTransform.decompose(Vector3.zero(), Quaternion.identity(), s);
    return s;
  }();

  /// [_mirrored] written into [m].
  static void _setMirrored(Matrix4 m, JointValue v, Vector3 scale) {
    final t = v.translation, q = v.rotation;
    _t.setValues(t.x, t.y, -t.z);
    _q.setValues(-q.x, -q.y, q.z, q.w);
    m.setFromTranslationRotationScale(_t, _q, scale);
  }

  /// Writes [states]; visibility comes from [props] for those agents
  /// and any in [propertyAgents].
  /// Each joint node's last write: the value and the matrix written, kept
  /// in place (no per-frame objects that outlive the frame).
  final _writes = Expando<_JointWrite>('joint write');

  /// Writes joint value [v] into [n] (its last write [w], if any).
  _JointWrite _writeJoint(
    _AgentNodes a,
    Node n,
    Vector3 scale,
    _JointWrite? w,
    JointValue v,
  ) {
    final slot = w ?? (_writes[n] = _JointWrite());
    if (identical(n.parent, a.node)) {
      // The unscaled matrix is written in place while the agent's base map
      // still holds it (perf: a new matrix per root joint each frame; most
      // rigs hang every joint off the agent node).
      var m = slot.base;
      if (m != null && identical(a.base[n], m)) {
        _setMirrored(m, v, scale);
      } else {
        m = slot.base = _mirrored(v, scale);
        a.base[n] = m;
      }
      n.localTransform = a.scaled(m);
    } else if (slot.own case final own? when identical(n.localTransform, own)) {
      // The node still holds the matrix this binding gave it: written in
      // place, then assigned again (the setter marks it stale).
      _setMirrored(own, v, scale);
      n.localTransform = own;
    } else {
      n.localTransform = slot.own = _mirrored(v, scale);
    }
    slot
      ..hold(v)
      ..written.setFrom(n.localTransform);
    jointWrites++;
    return slot;
  }

  /// A packed pose (from the sim isolate): the same joints in the same order
  /// as its map form, but each joint's node, scale and write record are
  /// looked up once per agent and skeleton, and an unchanged joint is
  /// compared straight from the packed floats; only a changed one builds a
  /// [JointValue] (perf: thousands of joints a frame).
  void _applyPacked(
    String agent,
    _AgentNodes a,
    PackedPose pose,
    PoseKeys keys, [
    Set<Node> skip = const {},
  ]) {
    if (!identical(a.packedKeys, keys)) {
      a
        ..packedKeys = keys
        ..packedNodes = [for (final j in keys.names) a.joints[j]]
        ..packedScales = [for (final j in keys.names) a.scales[j]]
        ..packedWrites = List.filled(keys.names.length, null);
    }
    final d = pose.data;
    final nodes = a.packedNodes, writes = a.packedWrites;
    final count = d.length ~/ 7;
    for (var i = 0, o = 0; i < count; i++, o += 7) {
      final n = nodes[i];
      if (n == null) {
        _once('$agent: no joint node ${keys.names[i]}');
        continue;
      }
      // A joint the shared skeleton's copy writes this frame anyway.
      if (skip.isNotEmpty && skip.contains(n)) continue;
      final w = writes[i] ??= _writes[n];
      if (w != null && w.valid) {
        final h = w.value;
        if (h[4] == d[o + 4] &&
            h[5] == d[o + 5] &&
            h[6] == d[o + 6] &&
            h[0] == d[o] &&
            h[1] == d[o + 1] &&
            h[2] == d[o + 2] &&
            h[3] == d[o + 3] &&
            n.localTransform == w.written) {
          continue;
        }
      }
      // One scratch value for every joint: _writeJoint reads it and keeps
      // copies (perf: two Float32Lists and three objects per changed joint).
      final v = _packedValue;
      v.rotation.setValues(d[o], d[o + 1], d[o + 2], d[o + 3]);
      v.translation.setValues(d[o + 4], d[o + 5], d[o + 6]);
      writes[i] = _writeJoint(a, n, a.packedScales[i]!, w, v);
    }
  }

  /// Joint transforms written so far (diagnostics, tests).
  int jointWrites = 0;

  static final _packedValue = JointValue(
    Quaternion(0, 0, 0, 1),
    Vector3.zero(),
  );

  final _seenVersion = <String, int>{};

  /// The joints of [agent] (node set [a]) that [_copySharedPoses] will
  /// overwrite at the end of this apply, or none when that isn't settled
  /// yet: the agent shares a skeleton (`Render Share Skeleton With Agent`)
  /// whose source has a node and pairs here, and its properties didn't
  /// change since the last apply (so its share can't change in this one).
  /// Its own pose isn't written there (perf4: ~60 % of TownFairHall's joint
  /// writes were crowd joints the copy then replaced, each with a new
  /// matrix); the copy leaves the same values either way.
  Set<Node> _settledShareCover(
    String agent,
    _AgentNodes a,
    int Function(String agent)? versionOf,
  ) {
    if (!_shareScanned || versionOf == null || a.shareCovered.isEmpty) {
      return const {};
    }
    final lower = lowerName(agent);
    final source = _shareSource[lower];
    if (source == null) return const {};
    if (versionOf(agent) != _seenVersion[lower]) return const {};
    final s = _agent(source), pairs = a.sharePairs;
    if (s == null || pairs == null || !identical(pairs.$1, s)) return const {};
    return a.shareCovered;
  }

  /// Whether [agent]'s property version moved since it was last applied.
  /// [key]: the agent's lowerName.
  bool _changed(
    String agent,
    String key,
    int Function(String agent) versionOf,
  ) {
    final v = versionOf(agent);
    if (_seenVersion[key] == v) return false;
    _seenVersion[key] = v;
    return true;
  }

  /// Bumped when [_nodes] changes after the walk (runtime agents).
  int _nodesVersion = 0;

  /// Of [apply]'s growing `viewAgents` list (the game's property agents,
  /// thousands in an episode, appended to and never dropped), the ones this
  /// binding has a node for, in the list's order, and how much of the list
  /// was read for it. Rebuilt when the list or [_nodes] changes.
  List<String>? _viewAgents;
  int _viewRead = 0, _viewNodesVersion = -1;
  final _viewHere = <String>[];

  Iterable<String> _viewAgentsHere(List<String> all) {
    if (!identical(all, _viewAgents) ||
        all.length < _viewRead ||
        _viewNodesVersion != _nodesVersion) {
      _viewAgents = all;
      _viewRead = 0;
      _viewNodesVersion = _nodesVersion;
      _viewHere.clear();
    }
    for (var i = _viewRead; i < all.length; i++) {
      final a = all[i];
      if (_nodes.containsKey(lowerName(a))) _viewHere.add(a);
    }
    _viewRead = all.length;
    return _viewHere;
  }

  void apply(
    Map<String, AgentState> states,
    PropertyLookup props, {
    List<String> viewAgents = const [],
    Iterable<String> propertyAgents = const [],
    int Function(String agent)? versionOf,
  }) {
    // forEach: no MapEntry per agent per binding (perf4).
    states.forEach((agent, state) {
      final a = _agent(agent);
      if (a == null) {
        // Only this scene's agents are this binding's to find.
        if (_agentNames.contains(lowerName(agent)) &&
            !(_runtimeOnly?.call(agent) ?? false)) {
          _once('no node for agent $agent');
        }
        return;
      }
      final pose = state.pose;
      if (pose is PackedPose && pose.poseKeys != null) {
        _applyPacked(
          agent,
          a,
          pose,
          pose.poseKeys!,
          _settledShareCover(agent, a, versionOf),
        );
        return;
      }
      pose.forEach((joint, v) {
        final n = a.joints[joint];
        if (n == null) {
          _once('$agent: no joint node $joint');
          return;
        }
        // An unchanged value on a node still holding the last write is
        // skipped (perf spec R3 A3).
        final w = _writes[n];
        if (w != null && w.holds(v) && n.localTransform == w.written) return;
        _writeJoint(a, n, a.scales[joint]!, w, v);
      });
    });
    // Every agent's node takes its placement from the world model each
    // frame (one node per agent: chore movers, AgentSetPos, the path mover,
    // NavCams all write it; 0x7daf10 for the Mover), scale kept; unchanged
    // placements are skipped.
    if (_localOf case final localOf?) {
      // The agents a chore moves, made only when an agent has no anchor
      // (perf4: the walks below without a MapEntry per node; the last
      // placement and the node's matrix written in place while the node
      // holds the one this binding gave it).
      Set<String>? moved;
      final anchorOf = _anchorOf;
      _nodes.forEach((name, node) {
        var v = anchorOf?.call(name);
        if (v == null) {
          final m = moved ??= {
            for (final MapEntry(key: agent, value: st) in states.entries)
              if (st.mover != null || st.moverAdditive != null)
                lowerName(agent),
          };
          if (m.contains(name)) v = localOf(name);
        }
        if (v == null) return;
        final last = _placed[name];
        if (last != null &&
            last.translation == v.translation &&
            last.rotation.x == v.rotation.x &&
            last.rotation.y == v.rotation.y &&
            last.rotation.z == v.rotation.z &&
            last.rotation.w == v.rotation.w) {
          return;
        }
        if (last == null) {
          _placed[name] = JointValue(
            Quaternion.copy(v.rotation),
            Vector3.copy(v.translation),
          );
        } else {
          last.rotation.setFrom(v.rotation);
          last.translation.setFrom(v.translation);
        }
        final scale = _scaleOf(node);
        final own = _placeOwn[node];
        if (own != null && identical(node.localTransform, own)) {
          _setMirrored(own, v, scale);
          node.localTransform = own;
        } else {
          node.localTransform = _placeOwn[node] = _mirrored(v, scale);
        }
      });
    }
    // With versions, only agents whose properties changed are re-read; only
    // this scene's agents have nodes to write (a UI host sees every agent
    // the game holds properties for).
    final touched = <String>{};
    void consider(String agent) {
      final lower = lowerName(agent);
      if (!_nodes.containsKey(lower)) return;
      if (versionOf == null || _changed(agent, lower, versionOf)) {
        touched.add(agent);
      }
    }

    states.keys.forEach(consider);
    // The view agents without a node here are what consider skips anyway.
    _viewAgentsHere(viewAgents).forEach(consider);
    propertyAgents.forEach(consider);
    _added
      ..forEach(consider)
      ..clear();
    applyRenderScales(touched, props);
    _readCameraFacing(touched, props);
    for (final agent in touched) {
      final li = LocationInfo.parse(props(agent, 'Scene: Location Info'));
      if (li == null) continue;
      final key = lowerName(agent);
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
      if (props(agent, 'Runtime: Visible') case final bool v
          when v != a.visible) {
        a.visible = v;
        for (final n in a.drawables) {
          n.visible = v && (_own[n] ?? true);
        }
      }
      // A chore key may lack its name (the hash); the scene's props have it.
      for (final (node, name, hash) in a.meshKeys) {
        if (props(agent, hash) ?? props(agent, name) case final bool v) {
          _setOwn(a, node, v);
        }
      }
      // "D3D Mesh" set at run time (a prompt icon's key mesh): the mesh node
      // it names shows, the agent's other mesh nodes hide.
      // "D3D Mesh" (the render object's mesh) against the scene's own
      // value: unchanged (or the key removed) → the meshes as loaded; a stem
      // the agent has → that mesh alone (a prompt icon's key mesh, SP4f);
      // empty → none of them (Reticle.lua's cursor mode blanks the
      // face-button icons with AgentSetProperty(agent, "D3D Mesh", "")).
      final cur = _meshStem(props(agent, 'D3D Mesh'));
      if (a.meshByStem.isNotEmpty || (cur != null && cur.isNotEmpty)) {
        final scene = _meshStem(_sceneValues?.call(agent, 'D3D Mesh'));
        final want = cur == null || cur == scene ? null : cur;
        // A mesh the agent didn't load (Crafting.lua's items, an
        // AgentCreate agent's prop mesh): the host realizes it (addMesh),
        // then this switches to it.
        if (want != null &&
            want.isNotEmpty &&
            !a.meshByStem.containsKey(want) &&
            _requestedMeshes.add('${lowerName(agent)}|$want')) {
          missingMeshes.add((agent, want));
        }
        if (want != a.shownMesh &&
            (want == null || want.isEmpty || a.meshByStem.containsKey(want))) {
          a.shownMesh = want;
          for (final MapEntry(:key, :value) in a.meshByStem.entries) {
            _setOwn(
              a,
              value,
              want == null ? a.loaded[value] ?? true : key == want,
            );
          }
        }
      }
      // The mouth meshes are not set here: S1's Mouth.lua (run by the game)
      // turns "Speaker - Mouth Shape" into the rig's "Mesh <skeleton>_mouth<X>
      // - Visible" keys, which the mesh keys above apply, so a chore's
      // transient key (adv_magnusCourtyard_locateMagnusWithAmulet hides
      // Jesse's head, face and mouths for the first-person amulet view)
      // wins over the shape while it plays, as in the exe. Until 2026-10-22
      // the binding re-derived the shape's mesh itself after the keys, and
      // the spoken shape's inner mouth box drew in front of that camera.
    }
    if (!_shareScanned) {
      _shareScanned = true;
      for (final lower in _agentNames) {
        if (_nodes[lower] case final n?) _readShare(n.name, props);
      }
    } else {
      for (final agent in touched) {
        _readShare(agent, props);
      }
    }
    _copySharedPoses();
  }

  /// `Render Share Skeleton With Agent` (callback 0x69bce0 keeps the name at
  /// render object +0x370): the render object draws with the named agent's
  /// SkeletonInstance instead of its own (0x6a84a0: the agent by name,
  /// 0x4ec9d0, then its SkeletonInstance component; none → its own), so the
  /// crowd (Ep101 fans, Ep103 endermen, the Ep104 spiders' children) shows
  /// that agent's pose at its own placement. Sharer (lower-cased) → source.
  final _shareSource = <String, String>{};
  bool _shareScanned = false;

  void _readShare(String agent, PropertyLookup props) {
    final lower = lowerName(agent);
    if (props(agent, 'Render Share Skeleton With Agent') case final String s
        when s.isNotEmpty && lowerName(s) != lower) {
      _shareSource[lower] = s;
    } else {
      _shareSource.remove(lower);
    }
  }

  /// The matrices this binding gave the sharers' joint nodes.
  final _shareOwn = Expando<Matrix4>('shared joint');
  static final _shareScratch = Matrix4.zero();

  /// Each sharer's mesh is skinned by the source's skeleton instance, as
  /// 0x6a8910 does: the mesh's bone palette (0x69ff30, entries of 0x38
  /// bytes: bone Symbol, box, sphere, vertex count; no bind matrix) finds
  /// each bone in the source's skeleton by Symbol (0x68d8d0), so a vertex
  /// moves by the source joint's world times the inverse of the source
  /// skeleton's rest, at the sharer's own placement. Our rigs skin with the
  /// sharer's own inverse binds (its skeleton's rest), so each sharer joint
  /// takes the source joint's transform times R_src⁻¹ · R_sharer (local:
  /// C_parent⁻¹ · L_src · C): the same skinning matrices. With equal rests
  /// that is the source's local itself. Ep104's crowd at the beacon shares
  /// generic skeletons with Gill (GenericMale01), Aiden (GenericMale03) and
  /// Maya (GenericFemale04), whose eye and lid joints sit 6 cm higher than
  /// the generics': copied as locals, their lids closed over the eyes and
  /// the pupils sank behind the face (run 20261025-082517 dumps 13, 14).
  /// The root joints keep the sharer's own render scale. A source without a
  /// node here (not in this scene) or without a skeleton leaves the sharer
  /// on its own pose, as 0x6a84a0 falls back.
  void _copySharedPoses() {
    for (final MapEntry(key: sharer, value: source) in _shareSource.entries) {
      final a = _agent(sharer), s = _agent(source);
      if (a == null || s == null) continue;
      // The joints both have by name (an agent's joint map never changes;
      // perf: a name test and a lookup per joint per frame).
      var pairs = a.sharePairs;
      if (pairs == null || !identical(pairs.$1, s)) {
        final corrections = <Node, Matrix4?>{};
        final list = <_SharePair>[];
        // Pre-order (the walk's): a joint's parent comes before it.
        for (final MapEntry(key: name, value: dn) in a.joints.entries) {
          if (name.contains('/')) continue;
          final sn = s.joints[name];
          if (sn == null) continue;
          final rs = s.restGlobal(sn), rd = a.restGlobal(dn);
          final Matrix4? c = _sameMatrix(rs, rd)
              ? null
              : (Matrix4.inverted(rs)..multiply(rd));
          corrections[dn] = c;
          final pc = identical(dn.parent, a.node)
              ? null
              : corrections[dn.parent];
          list.add(
            _SharePair(dn, sn, c, pc == null ? null : Matrix4.inverted(pc)),
          );
        }
        pairs = a.sharePairs = (s, list);
        a.shareCovered = {
          for (final p in list)
            if (p.sharer.mesh == null && p.source.mesh == null) p.sharer,
        };
      }
      for (final pair in pairs.$2) {
        final dn = pair.sharer, sn = pair.source;
        if (dn.mesh != null || sn.mesh != null) continue;
        final c = pair.correction, pi = pair.parentInverse;
        final Matrix4 want;
        if (identical(dn.parent, a.node) && identical(sn.parent, s.node)) {
          final src = s.base[sn] ?? sn.localTransform;
          final m = c == null ? src.clone() : src * c;
          a.base[dn] = m;
          want = a.scaled(m);
        } else if (c == null && pi == null) {
          want = sn.localTransform;
        } else {
          final m = _shareScratch..setFrom(pi ?? sn.localTransform);
          if (pi != null) m.multiply(sn.localTransform);
          if (c != null) m.multiply(c);
          want = m;
        }
        if (dn.localTransform == want) continue;
        final own = _shareOwn[dn] ??= Matrix4.zero();
        own.setFrom(want);
        dn.localTransform = own;
      }
    }
  }

  static bool _sameMatrix(Matrix4 a, Matrix4 b) {
    for (var i = 0; i < 16; i++) {
      if (a.storage[i] != b.storage[i]) return false;
    }
    return true;
  }

  /// A node's own visibility (a mesh key, the alt mesh, the mouth rule),
  /// combined with its agent's when the node is one of its drawables.
  final _own = Expando<bool>('own visibility');

  /// A "D3D Mesh" value's lower-cased stem: null without a value, "" for an
  /// empty handle.
  static String? _meshStem(Object? v) {
    final f = switch (v) {
      null => null,
      {'file': final String f} => f,
      Map() => '',
      final String f => f,
      _ => '',
    };
    if (f == null) return null;
    final dot = f.lastIndexOf('.');
    return (dot < 0 ? f : f.substring(0, dot)).toLowerCase();
  }

  void _setOwn(_AgentNodes a, Node n, bool v) {
    _own[n] = v;
    n.visible = v && (!a.drawables.contains(n) || a.visible);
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
        if (identical(_nodes[lowerName(c.name)], c)) continue;
        final m = a.base.putIfAbsent(c, () => c.localTransform.clone());
        c.localTransform = a.scaled(m);
      }
    }
  }

  /// Agents drawn camera facing (`Camera Facing`, RenderObject_Mesh +0x337,
  /// setter 0x69bb10) with their `Camera Facing Type` (+0x338, 0x69bb20).
  final _facing = <String, int>{};

  /// Agents drawn camera facing (lower-cased names; tests).
  Iterable<String> get cameraFacing => _facing.keys;

  void _readCameraFacing(Iterable<String> agents, PropertyLookup props) {
    for (final agent in agents) {
      final key = lowerName(agent);
      final on = props(agent, 'Camera Facing') == true;
      if (on) {
        final t = props(agent, 'Camera Facing Type');
        _facing[key] = switch (t) {
          {'mCameraFacingType': final num n} => n.toInt(),
          final num n => n.toInt(),
          _ => 0,
        };
      } else if (_facing.remove(key) != null) {
        // Back to the agent's own orientation (render scale kept).
        final a = _agent(agent);
        if (a == null) continue;
        for (final c in a.node.children) {
          if (_agentNames.contains(lowerName(c.name))) continue;
          if (a.base[c] case final m?) c.localTransform = a.scaled(m);
        }
      }
    }
  }

  /// `Camera Facing` (the mesh draw builder, 0x6ac6ca–0x6ac7d0): the render
  /// object's world matrix becomes Scale · R · T(node world position), the
  /// node's own rotation dropped. Type 0 (the only one Ep101 uses) is
  /// R = q_cam · q(180° about Y) (0x674b00; the constant at 0xdd4d78 is
  /// axis (0, 1, 0), angle π, built at 0xc00cc0), q_cam the view camera's
  /// world rotation (Camera +0x9c, 0x683e70). In flutter_scene's frame
  /// (F = diag(1, 1, −1), which commutes with diag(−1, 1, −1)) that is the
  /// camera's rotation times diag(−1, 1, −1): the mesh's local X and Z are
  /// the camera's −X and −Z. The agent node (and agents attached to it) keep
  /// their transform; the agent's own mesh nodes take the rotation.
  void faceCamera(PerspectiveCamera? camera) {
    if (_facing.isEmpty || camera == null) return;
    final f = (camera.target - camera.position)..normalize();
    final z = -f;
    final x = camera.up.cross(z)..normalize();
    final y = z.cross(x);
    // R_f = R_cam · diag(−1, 1, −1): columns −x, y, −z.
    final rf = Matrix3.columns(-x, y, f);
    for (final MapEntry(key: name, value: type) in _facing.entries) {
      final a = _agent(name);
      if (a == null) continue;
      if (type != 0) {
        _once('$name: Camera Facing Type $type is not modelled (type 0 used)');
      }
      // The agent node's world rotation, without its scale.
      final g = a.node.globalTransform.getRotation();
      for (var i = 0; i < 3; i++) {
        final col = g.getColumn(i);
        final l = col.length;
        if (l > 0) g.setColumn(i, col / l);
      }
      final local = g.transposed()..multiply(rf);
      final r = Matrix4.identity()..setRotation(local);
      for (final c in a.node.children) {
        if (_agentNames.contains(lowerName(c.name))) continue;
        final m = a.base.putIfAbsent(c, () => c.localTransform.clone());
        c.localTransform = r.multiplied(a.scaled(m));
      }
    }
  }

  /// `Scene: Location Info`'s handler (0x4ebfa0): the node moves under the
  /// target agent's root (node [LocationInfo.rootNode] or the agent's own
  /// Symbol) or the joint whose name or Symbol is the node, else under the
  /// scene root when unattached; its local transform becomes the info's
  /// (mirrored) and the Mover restarts there. A target agent that isn't
  /// there detaches the node to the scene root (0x6d8de0 returns no node,
  /// 0x4ebfa0 → 0x6b1fd0); one live in another scene host is left alone.
  bool _reparent(String agent, _AgentNodes a, LocationInfo li) {
    Node target;
    if (!li.attached) {
      target = root;
    } else if (_agent(li.agent) case final t?) {
      // 0x6d8de0: the agent's root node, replaced by the skeleton bone whose
      // Symbol is the node (0x68d8d0) when there is one; a node the skeleton
      // lacks keeps the root (the mine-cart riders: their carts' skeleton
      // has no bone of the authored seat Symbol).
      target = t.node;
      if (li.node != LocationInfo.rootNode && li.node != symbolOf(li.agent)) {
        for (final MapEntry(key: name, value: n) in t.joints.entries) {
          if (name == li.node || symbolOf(name) == li.node) {
            target = n;
            break;
          }
        }
      }
    } else if (_agentLive?.call(li.agent) ?? false) {
      // Live in another scene host: not this binding's to place.
      _once('$agent: attach target ${li.agent} not in this scene');
      return false;
    } else {
      _once('$agent: attach target ${li.agent} not found (detached)');
      target = root;
    }
    if (!identical(a.node.parent, target)) {
      a.node.parent?.remove(a.node);
      target.add(a.node);
    }
    final s = _scaleOf(a.node);
    // The world model restarted the anchor at the info's transform.
    final local =
        _localOf?.call(agent) ??
        JointValue(
          Quaternion(
            li.rotation[0],
            li.rotation[1],
            li.rotation[2],
            li.rotation[3],
          ),
          Vector3(li.translation[0], li.translation[1], li.translation[2]),
        );
    a.node.localTransform = _mirrored(local, s);
    return true;
  }
}
