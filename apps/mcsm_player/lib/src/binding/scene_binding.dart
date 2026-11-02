import 'dart:typed_data';

import 'package:flutter_scene/fscene.dart' show ForeignComponent;
import 'package:flutter_scene/scene.dart';
import 'package:mcsm_game/mcsm_game.dart' show PackedPose, PoseKeys;
import 'package:mcsm_look/mcsm_look.dart' show renderScale;
import 'package:mcsm_runtime/mcsm_runtime.dart';
import 'package:mcsm_slice_scene/mcsm_slice_scene.dart' show Log;
import 'package:vector_math/vector_math.dart';

part 'binding_agents.dart';
part 'binding_apply.dart';
part 'binding_facing.dart';
part 'binding_joints.dart';
part 'binding_shared_poses.dart';
part 'scene_binding_types.dart';

/// A property read for the binding (the runtime's property overlay).
typedef PropertyLookup = Object? Function(String agent, String key);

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

  /// Joint transforms written so far (diagnostics, tests).
  int jointWrites = 0;

  final _seenVersion = <String, int>{};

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
    _applyPoses(states, versionOf);
    _applyPlacements(states);
    final touched = _touchedAgents(
      states,
      viewAgents,
      propertyAgents,
      versionOf,
    );
    applyRenderScales(touched, props);
    _readCameraFacing(touched, props);
    _applyLocations(touched, props);
    _applyVisibility(touched, props);
    _applyShares(touched, props);
  }

  /// `Render Share Skeleton With Agent` (callback 0x69bce0 keeps the name at
  /// render object +0x370): the render object draws with the named agent's
  /// SkeletonInstance instead of its own (0x6a84a0: the agent by name,
  /// 0x4ec9d0, then its SkeletonInstance component; none → its own), so the
  /// crowd (Ep101 fans, Ep103 endermen, the Ep104 spiders' children) shows
  /// that agent's pose at its own placement. Sharer (lower-cased) → source.
  final _shareSource = <String, String>{};
  bool _shareScanned = false;

  /// The matrices this binding gave the sharers' joint nodes.
  final _shareOwn = Expando<Matrix4>('shared joint');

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
}
