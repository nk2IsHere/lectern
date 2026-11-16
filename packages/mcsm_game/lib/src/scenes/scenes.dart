// Scenes: the single pending open, the add and remove queues, activation and
// close (see formats/telltale/engine-api/scenes.md, "Scenes").
import 'dart:typed_data';

import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart' show ChoreHandle;
import 'package:mcsm_snap/mcsm_snap.dart';
import 'package:vector_math/vector_math.dart' show Quaternion, Vector3;

import '../api/selectable.dart' show PlacedBox;
import '../util/math3d.dart';

/// A live agent: created by its scene's activation, destroyed by its close.
class GameAgent {
  GameAgent(this.data, this.scene)
    : hidden = data.json['startVisible'] == false {
    position = _vec(data.json['translation'], const [0, 0, 0]);
    rotation = _vec(data.json['rotation'], const [0, 0, 0, 1]);
  }

  final SliceAgent data;
  final GameScene scene;

  /// Creation order across scenes: the AnimationManager the agent's setup
  /// creates joins the engine's global list at its tail, and the
  /// chore-value apply walks that list from the head (see formats/telltale/
  /// engine-api/properties.md, "Order of the agents").
  int serial = nextSerial++;

  /// The next agent's [serial] (process-wide; snapshots carry it).
  static int nextSerial = 0;

  /// A snapshot of the agent's state (its entry and scene are its
  /// identity; the selectable-box memos start fresh).
  void snapWrite(SnapWriter w) {
    w
      ..int_(serial)
      ..list(keyCallbacks, (e) {
        w.int_(e.$1);
        w.value(e.$2);
      })
      ..boolean(alive)
      ..boolean(hidden)
      ..doubles(position)
      ..doubles(rotation)
      ..ref(parent)
      ..int_(parentNode)
      ..list(children, w.ref)
      ..values(destroyCallbacks)
      ..map(additionalNodes, w.str, w.ref)
      ..map(baseLayers, w.str, w.ref)
      ..ref(textLine);
  }

  void snapRead(SnapReader r) {
    serial = r.int_();
    r.listInto(keyCallbacks, () => (r.int_(), r.value()!));
    alive = r.boolean();
    hidden = r.boolean();
    position = r.doubles();
    rotation = r.doubles();
    parent = r.ref<GameAgent?>();
    parentNode = r.int_();
    r.listInto(children, r.ref<GameAgent>);
    r.listInto(destroyCallbacks, r.ref<Object>);
    r.mapInto(additionalNodes, r.str, r.ref<Vec>);
    r.mapInto(baseLayers, r.str, r.ref<ChoreHandle>);
    textLine = r.ref<ResourceBinding?>();
    selectableSet = null;
    selectableBoxKept = null;
    placedBox = null;
  }

  /// The key callbacks the engine bound on this agent's props (WalkAnimator,
  /// visibility, Location Info, camera push, NavCam, Text2, Style): they go
  /// when the agent does, so a revisited scene's agent doesn't pile them up
  /// on its persistent sets.
  final keyCallbacks = <(int, Object)>[];

  /// The name as stored (original case).
  String get name => data.name;

  /// [name] lower-cased (made once: the scans that compare names case-
  /// insensitively run per agent of a scene, e.g. at each scene's setup).
  late final String nameLower = name.toLowerCase();
  bool alive = true;

  /// [selectableBox]'s last answer: the props set, its deep version then,
  /// and the box.
  Object? selectableSet;
  int selectableVersion = -1;
  (Vec, Vec)? selectableBoxKept;

  /// Its Selectable box placed in the world for the triggers' current
  /// stamp (boxesOverlap).
  PlacedBox? placedBox;

  /// The hidden flag (+0xb0): `AgentHide`, `Runtime: Visible`.
  bool hidden;

  /// The node's local translation and rotation (node +0x2c, +0x1c;
  /// `AgentGetPos`), kept in place: position x, y, z, then rotation x, y,
  /// z, w (perf: two lists of boxed numbers, a vector, a quaternion and an
  /// anchor value per moved agent a frame). [position] and [rotation] are
  /// views of them (read at once, or copied to keep).
  final _tr = Float64List(7);
  late final List<double> _posView = Float64List.sublistView(_tr, 0, 3);
  late final List<double> _rotView = Float64List.sublistView(_tr, 3, 7);

  List<double> get position => _posView;
  List<double> get rotation => _rotView;

  set position(List<double> v) {
    final t = _tr;
    t[0] = v[0];
    t[1] = v[1];
    t[2] = v[2];
    _pos = null;
    _anchor = null;
  }

  set rotation(List<double> v) {
    final t = _tr;
    t[3] = v[0];
    t[4] = v[1];
    t[5] = v[2];
    t[6] = v[3];
    _rot = null;
    _anchor = null;
  }

  /// Sets both from numbers ([localPos] and [localQuat] are made when
  /// asked).
  void setLocal(
    double px,
    double py,
    double pz,
    double qx,
    double qy,
    double qz,
    double qw,
  ) {
    _tr
      ..[0] = px
      ..[1] = py
      ..[2] = pz
      ..[3] = qx
      ..[4] = qy
      ..[5] = qz
      ..[6] = qw;
    _pos = null;
    _rot = null;
    _anchor = null;
  }

  /// The node it is attached to: [parent]'s root, or its node [parentNode]
  /// (a Symbol; 0 = the root). Children are newest-first.
  GameAgent? parent;
  int parentNode = 0;
  final children = <GameAgent>[];

  /// The line a Text2 agent shows as a subtitle (Text +0xb0): the
  /// subtitle's resource controller, set by `SubtitleBindDisplayAgent`,
  /// cleared by the unbind (see formats/telltale/engine-api/dialog.md,
  /// "Subtitles"). Its time and
  /// length pace the text's playback ([textLineProgress]).
  ResourceBinding? textLine;

  /// `AgentAddOnDestroyCallback` functions (agent +0x24).
  final destroyCallbacks = <Object>[];

  /// Skeleton "additional nodes" (FindOrCreateAdditionalNode) by
  /// lower-cased name: positions local to the agent's root (LookHere).
  final additionalNodes = <String, Vec>{};

  /// [position] and [rotation] as values, made when asked after a change
  /// (a value set through [localPos] or [localQuat] is the one given): the
  /// world and the scripts ask many times a frame (perf).
  Vec get localPos => _pos ??= Vec(_tr[0], _tr[1], _tr[2]);
  Quat get localQuat => _rot ??= Quat(_tr[3], _tr[4], _tr[5], _tr[6]);

  Vec? _pos;
  Quat? _rot;

  /// [position] and [rotation] as the world's anchor value, made again
  /// only after a change (a new object: the world keeps one across frames
  /// as the Mover's last write): the world reads anchors many times a
  /// frame. Kept here, not in an Expando, whose weak entries cost every
  /// young collection (perf).
  JointValue get anchorValue => _anchor ??= JointValue(
    Quaternion(_tr[3], _tr[4], _tr[5], _tr[6]),
    Vector3(_tr[0], _tr[1], _tr[2]),
  );

  JointValue? _anchor;

  set localPos(Vec v) {
    _tr
      ..[0] = v.x
      ..[1] = v.y
      ..[2] = v.z;
    _pos = v;
    _anchor = null;
  }

  set localQuat(Quat q) {
    _tr
      ..[3] = q.x
      ..[4] = q.y
      ..[5] = q.z
      ..[6] = q.w;
    _rot = q;
    _anchor = null;
  }

  /// The world transform: `P.pos + rotate(P.quat, local)`, `P.quat ⊗ local`.
  /// Under a node of the parent (a bone) P is that node: the attachment
  /// re-parents the node under the bone (see formats/telltale/ scene.md, "One
  /// attach channel"), so it follows the bone's current pose (the scene's
  /// [GameScene.nodeOf]; the parent's root without one).
  ///
  /// Computed in kept doubles ([worldInto]) and given as the last record
  /// while the values hold: a record, a vector and a quaternion only when
  /// the agent moved (perf: every level of an attachment chain made its
  /// own per ask while a parent's bone moved).
  (Vec, Quat) get world {
    final p = parent;
    final had = _world;
    if (p == null || !p.alive) {
      final lp = localPos, lq = localQuat;
      if (had != null &&
          !_worldValued &&
          identical(had.$1, lp) &&
          identical(had.$2, lq)) {
        return had;
      }
      _worldValued = false;
      return _world = (lp, lq);
    }
    final w = _worldOut;
    worldInto(w, 0);
    final at = _worldAt ??= Float64List(7);
    if (had != null && _worldValued && _same7(at, w)) return had;
    at.setAll(0, w);
    _worldValued = true;
    return _world = (Vec(w[0], w[1], w[2]), Quat(w[3], w[4], w[5], w[6]));
  }

  (Vec, Quat)? _world;
  Float64List? _worldAt;
  bool _worldValued = false;
  static final _worldOut = Float64List(7);

  /// The world transform of this agent's node [node] (a bone, posed; 0 for
  /// the agent's own root): the frame an agent attached there sits in.
  /// Kept by value as [world] is.
  (Vec, Quat) nodeFrame(int node) {
    if (node == 0) return world;
    final w = _nodeOut;
    if (!nodeFrameInto(node, w, 0)) return world;
    final at = _nodeAt ??= Float64List(7);
    if (_nodeFrame case final had? when node == _node && _same7(at, w)) {
      return had;
    }
    at.setAll(0, w);
    _node = node;
    return _nodeFrame = (Vec(w[0], w[1], w[2]), Quat(w[3], w[4], w[5], w[6]));
  }

  int _node = 0;
  Float64List? _nodeAt;
  (Vec, Quat)? _nodeFrame;
  static final _nodeScratch = Float64List(7), _nodeOut = Float64List(7);

  static bool _same7(Float64List a, Float64List b) {
    for (var i = 0; i < 7; i++) {
      if (a[i] != b[i] || a[i].isNegative != b[i].isNegative) return false;
    }
    return true;
  }

  /// The world frame this agent's local transform is in: its parent's node
  /// when attached to one, else the parent; null without a parent. Every
  /// world-to-local conversion goes through it (AgentSetWorldPos, keep-world
  /// attachments, FacePoint), as the exe's node graph re-parents the
  /// attached node under the bone.
  (Vec, Quat)? get parentFrame {
    final p = parent;
    return p == null || !p.alive ? null : p.nodeFrame(parentNode);
  }

  /// [world] into out[at..at + 6] (position x, y, z, rotation x, y, z, w):
  /// the same float32 steps through the parent chain without the vectors,
  /// quaternions and records (perf: an agent under an animated parent made
  /// them each ask, several asks a frame).
  void worldInto(Float64List out, int at) {
    final p = parent;
    final t = _tr;
    if (p == null || !p.alive) {
      for (var i = 0; i < 7; i++) {
        out[at + i] = t[i];
      }
      return;
    }
    final f = _frameStack, b = _frameDepth;
    if (b + 7 > f.length) throw StateError('attachment chain too deep');
    _frameDepth = b + 7;
    try {
      p.nodeFrameInto(parentNode, f, b);
      _composeInto(f, b, t[0], t[1], t[2], t[3], t[4], t[5], t[6], out, at);
    } finally {
      _frameDepth = b;
    }
  }

  /// [nodeFrame] into out[at..at + 6], as [worldInto]; false when it is
  /// the agent's own world (no such posed node).
  bool nodeFrameInto(int node, Float64List out, int at) {
    worldInto(out, at);
    if (node == 0) return false;
    final v = _nodeScratch;
    if (!(scene.nodeInto?.call(this, node, v) ?? false)) return false;
    _composeInto(out, at, v[0], v[1], v[2], v[3], v[4], v[5], v[6], out, at);
    return true;
  }

  /// Parent frame [f] (at [b]) composed with a local position and rotation:
  /// `P.pos + rotate(P.quat, local)`, `P.quat ⊗ local`, into [out] (which
  /// may be [f] at the same place: every input is read first).
  static void _composeInto(
    Float64List f,
    int b,
    double vx,
    double vy,
    double vz,
    double qx,
    double qy,
    double qz,
    double qw,
    Float64List out,
    int at,
  ) {
    final px = f[b], py = f[b + 1], pz = f[b + 2];
    final x = f[b + 3], y = f[b + 4], z = f[b + 5], w = f[b + 6];
    Quat.placeOf(x, y, z, w, px, py, pz, vx, vy, vz, out, at);
    Quat.productOf(x, y, z, w, qx, qy, qz, qw, out, at + 3);
  }

  /// The frames [worldInto] composes through, by depth.
  static final _frameStack = Float64List(7 * 64);
  static int _frameDepth = 0;

  /// `Node::AttachTo`: out of the old parent's list, at the head of the new
  /// one's.
  void attachTo(GameAgent? p, {int node = 0}) {
    parent?.children.remove(this);
    parent = p;
    parentNode = p == null ? 0 : node;
    p?.children.insert(0, this);
  }

  /// Has a Camera component.
  bool get isCamera => data.kind == 'camera';

  /// The WalkAnimator's base-layer chores (a character's), by key
  /// (`Walk Animation - Idle`, `- Idle Face`, `- Eyes`).
  final baseLayers = <String, ChoreHandle>{};

  /// The agent it is attached to in the scene data, if any.
  String? get attachedTo => data.json['attachAgent'] as String?;

  /// The scene data's attachment node (a Symbol): 0 for the target's root
  /// (`mAttachmentNode` = the target's own Symbol, or none), else a bone.
  int get attachedNode {
    final to = attachedTo;
    final n = data.json['attachNode'];
    if (to == null || n is! String || n.length != 16) return 0;
    final v =
        (int.parse(n.substring(0, 8), radix: 16) << 32) |
        int.parse(n.substring(8), radix: 16);
    return v == symbolKey(to) ? 0 : v;
  }

  /// The local transform as the scene's data has it (`Scene::RestoreAgent`;
  /// read in place: a script restores an agent every frame, and a whole
  /// agent was made to read it; perf).
  void restoreLocal() {
    _readInto(data.json['translation'], 0, 3, 0);
    _readInto(data.json['rotation'], 3, 4, 1);
    _pos = null;
    _rot = null;
    _anchor = null;
  }

  // [n] numbers of [v] into [_tr] at [at]; without a list, zeros and [last]
  // (the constructor's defaults).
  void _readInto(Object? v, int at, int n, double last) {
    final t = _tr;
    if (v is List) {
      for (var i = 0; i < n; i++) {
        t[at + i] = (v[i] as num).toDouble();
      }
    } else {
      for (var i = 0; i < n; i++) {
        t[at + i] = i == n - 1 && n == 4 ? last : 0;
      }
    }
  }

  static List<double> _vec(Object? v, List<double> d) =>
      v is List ? [for (final x in v) (x as num).toDouble()] : [...d];
}

/// A scene the slice has (`<name>.scene`), active or not. The hidden flag
/// persists across close and activation (it lives on the cached Scene).
class GameScene extends SceneClock {
  GameScene(this.name, this.renderPriority, List<SliceAgent> agentData)
    : _agentData = agentData;

  /// [agentData] made by [init] when first read (perf: the scene's manifest
  /// entries decode then; an episode's scenes are all made at the start).
  GameScene.deferred(
    this.name,
    this.renderPriority,
    List<SliceAgent> Function() init,
  ) : _init = init;

  final String name;

  /// [name] lower-cased (made once).
  late final String nameLower = name.toLowerCase();
  int renderPriority;

  /// The scene agent first, then the AgentInfos in file order.
  List<SliceAgent> get agentData => _agentData ??= _init!();
  List<SliceAgent>? _agentData;
  List<SliceAgent> Function()? _init;
  bool active = false;
  bool hidden = false;

  /// `dt × time scale` accumulated while active.
  double time = 0;
  final agents = <GameAgent>[];

  /// Camera-change callback names (`SceneAddOnCameraChangeCallback`).
  final cameraCallbacks = <String>[];

  /// `AgentDestroy`s waiting for the next processor pass (scene +0xcc).
  final destroyQueue = <GameAgent>[];

  /// The Lua camera layer (scene +0xe0), front = top; may repeat a camera.
  final cameraLayer = <GameAgent>[];
  GameAgent? _camera;

  /// A snapshot of the scene's state (its name is its identity).
  void snapWrite(SnapWriter w) {
    final data = _agentData;
    w
      ..int_(renderPriority)
      ..boolean(data != null);
    if (data != null) w.list(data, w.ref);
    w
      ..boolean(active)
      ..boolean(hidden)
      ..f64(time)
      ..f64(timeScale)
      ..list(agents, w.ref)
      ..strs(cameraCallbacks)
      ..list(destroyQueue, w.ref)
      ..list(cameraLayer, w.ref)
      ..ref(_camera);
  }

  void snapRead(SnapReader r) {
    renderPriority = r.int_();
    if (r.boolean()) _agentData = r.list(r.ref<SliceAgent>);
    active = r.boolean();
    hidden = r.boolean();
    time = r.f64();
    timeScale = r.f64();
    r.listInto(agents, r.ref<GameAgent>);
    r.listInto(cameraCallbacks, r.str);
    r.listInto(destroyQueue, r.ref<GameAgent>);
    r.listInto(cameraLayer, r.ref<GameAgent>);
    _camera = r.ref<GameAgent?>();
  }

  /// `Scene::GetCamera`: the cached current camera while alive,
  /// else the first live layer top (dead fronts pruned), cached.
  /// The camera a chore's "Active Camera" names on this scene, if any: it
  /// outranks the Lua camera layer (the session resolves it).
  GameAgent? Function(GameScene)? choreCameraOf;

  /// Skeleton node [node] (a Symbol) of [agent] in its root space, as
  /// posed now, or null (no skeleton or no such node): the session's.
  /// Skeleton node [node] (a Symbol) of [agent] in its root space, as
  /// posed now, into [out] (translation x, y, z, rotation x, y, z, w);
  /// false (no skeleton or no such node): the session's.
  bool Function(GameAgent agent, int node, Float64List out)? nodeInto;

  GameAgent? get camera {
    final chore = choreCameraOf?.call(this);
    if (chore != null) return chore;
    final c = _camera;
    if (c != null && c.alive) return c;
    while (cameraLayer.isNotEmpty && !cameraLayer.first.alive) {
      cameraLayer.removeAt(0);
    }
    return _camera = cameraLayer.isEmpty ? null : cameraLayer.first;
  }

  /// Drops the cached camera (`Scene_OnCameraChanged`).
  void clearCameraCache() => _camera = null;

  @override
  String toString() => 'GameScene($name)';
}

/// What the scene processor calls into (the session).
abstract interface class SceneHooks {
  /// A SceneOpen ([open]) or SceneAdd of a scene the slice doesn't have.
  void sceneMissing(String name, {required bool open});

  /// `DlgExecutor_StopAll`: every dialog, no finish callbacks.
  void stopAllDialogs();

  /// Agent init: the agent exists, before its scene activates.
  void initAgent(GameAgent a);

  /// Agent setup: the agent-setup callbacks, main pcalls.
  void setUpAgent(GameAgent a);

  /// The live camera agent [s]'s runtime "Active Camera" names, or null.
  GameAgent? choreCamera(GameScene s);

  /// [a]'s skeleton node [node] (a Symbol) in its root space as posed now
  /// (the chore engine's last pose), or null.
  bool posedNodeInto(GameAgent a, int node, Float64List out);

  /// The full property flush that ends agent setup.
  void setupFlush();

  /// `Agent::Destroy`: the destroy callbacks with the live table, then the
  /// table loses `__ScriptObject` and `mProps`.
  void destroyAgent(GameAgent a);

  /// Whether [s]'s scene agent has "Exclude From Save Games" (Scene +0x94
  /// bit 0), read before its close destroys the scene agent.
  bool sceneExcluded(GameScene s);

  /// After [a]'s destroy: its runtime props cleared when it is transient or
  /// its scene [excluded].
  void releaseRuntimeProps(GameAgent a, {required bool excluded});

  /// A scene closed (its agents destroyed): the property flush that follows.
  void sceneClosed(GameScene s);

  /// `DoString(code)` as a ScriptThread (empty: nothing).
  void runSceneCode(String code);

  /// `EngineOnSceneOpenFinished(sceneHandle)` as a ScriptThread.
  void sceneOpenFinished(GameScene s);

  /// `EngineOnSceneAddFinished(sceneHandle)` as a ScriptThread.
  void sceneAddFinished(GameScene s);
}

/// `name` with its extension set to `.scene` by the last '.'
/// (`SceneOpen`'s name rule).
String sceneFileName(String name) {
  final dot = name.lastIndexOf('.');
  return '${dot < 0 ? name : name.substring(0, dot)}.scene';
}

/// The code string of `SceneOpen`/`SceneAdd`: [nargs] is the
/// call's argument count, [fn] and [arg] its 2nd and 3rd arguments (a
/// string-convertible [arg] as its string, else null). With ≤ 1 argument
/// the open calls `<name>()` and the add runs nothing.
String sceneCode(
  String name,
  int nargs,
  Object? fn,
  String? arg, {
  required bool open,
}) {
  if (nargs <= 1) {
    if (!open) return '';
    final f = sceneFileName(name);
    return '${f.substring(0, f.length - 6)}()';
  }
  if (fn is! String) return '';
  if (arg != null) return '$fn("$arg")';
  return fn.contains('(') ? fn : '$fn()';
}

/// The scenes, the active list and the queues.
class SceneManager {
  SceneManager(this.slice, this.hooks) {
    final main = slice.sceneName;
    final listed = [
      ...slice.scenes,
      if (slice.scenes.isEmpty && main != null) (main, null),
    ];
    for (final (name, prio) in listed) {
      // The scene's entries are picked now (by their scene, no decode);
      // the transient filter, which reads each entry, waits for the first
      // read of the scene's agents.
      final candidates = _candidatesOf(name, main);
      _scenes[name.toLowerCase()] =
          GameScene.deferred(
              name,
              prio ?? 0,
              () => [for (final a in _agentsOf(name, candidates)) a],
            )
            ..choreCameraOf = hooks.choreCamera
            ..nodeInto = hooks.posedNodeInto;
    }
  }

  final SliceIndex slice;
  final SceneHooks hooks;
  final _scenes = <String, GameScene>{};

  /// Active scenes by `Scene Render Priority` ascending, ties in activation
  /// order.
  final active = <GameScene>[];
  (String, String)? _open;
  final _adds = <(String, String)>[];
  final _removes = <String>[];
  final _agents = <String, List<GameAgent>>{};

  List<SliceAgent> _candidatesOf(String scene, String? main) {
    bool mine(SliceAgent a) =>
        (a.scene ?? main)?.toLowerCase() == scene.toLowerCase();
    return slice.allAgents.where(mine).toList();
  }

  Iterable<SliceAgent> _agentsOf(String scene, List<SliceAgent> list) {
    final lower = scene.toLowerCase();
    final self = list.where((a) => lowerName(a.name) == lower);
    return [
      ...self,
      for (final a in list)
        // This scene's own entry, never another scene's of the same name.
        if (!self.contains(a) &&
            slice.agentValueOf(a, 'Scene: Transient') != true)
          a,
    ];
  }

  /// The scene [name] (`.scene` added if missing), active or not; null when
  /// the slice doesn't have it.
  GameScene? scene(String name) =>
      _scenes[_sceneKeys[name] ??= sceneFileName(name).toLowerCase()];

  /// Each name's scene key (its file name, lower-cased), made once (perf:
  /// two strings and an interpolation list per lookup; scripts look scenes
  /// up by name many times a frame).
  final _sceneKeys = <String, String>{};

  /// The scene whose file is exactly [file] (case-insensitive).
  GameScene? sceneExact(String file) => _scenes[file.toLowerCase()];

  Iterable<GameScene> get scenes => _scenes.values;

  /// The live agent whose manifest entry is [entry], else null.
  GameAgent? agentOf(SliceAgent entry) {
    // By index (perf: a closure, a filter and its iterators per ask; the
    // extractor asks per text agent a frame).
    final named = _agents[lowerName(entry.name)];
    if (named == null) return null;
    for (var i = 0; i < named.length; i++) {
      final a = named[i];
      if (a.alive && identical(a.data, entry)) return a;
    }
    return null;
  }

  /// Whether [entry] is a live agent's own manifest entry (its scene open):
  /// same-named entries of other scenes are not.
  bool isLive(SliceAgent entry) => agentOf(entry) != null;

  /// Scene opens processed so far (the snapshot schedule takes one after
  /// each).
  int opens = 0;

  /// Bumped whenever an agent is created or destroyed (a replica re-reads
  /// [liveAgents] then).
  int liveVersion = 0;

  /// Called after each change of the live agents by name (an agent created,
  /// activated or destroyed): [findAgent]'s answers may differ from here.
  void Function()? onLiveChanged;

  /// Every live agent, by name in [findAgent]'s order (the first of a name
  /// wins).
  Iterable<GameAgent> get liveAgents => _agents.values.expand((l) => l);

  /// [liveAgents] by name, a list each: a per-frame walk indexes them
  /// (expand made an iterator per name; perf).
  Iterable<List<GameAgent>> get liveAgentsByName => _agents.values;

  GameAgent? findAgent(String name) {
    final l = _agents[lowerName(name)];
    if (l == null || l.isEmpty) return null;
    final prio = agentPriorityOf;
    if (prio == null || l.length == 1) return l.first;
    var best = l.first;
    var top = prio(best.scene);
    for (var i = 1; i < l.length; i++) {
      final p = prio(l[i].scene);
      if (p > top) {
        best = l[i];
        top = p;
      }
    }
    return best;
  }

  /// The live agent [name] of the scene [scene] (a chore that carries its
  /// scene binds there, ChoreInst.scene); null [scene]: [findAgent].
  GameAgent? findAgentIn(String name, String? scene) {
    if (scene == null) return findAgent(name);
    final s = scene.toLowerCase();
    for (final a in _agents[lowerName(name)] ?? const <GameAgent>[]) {
      if (a.scene.name.toLowerCase() == s) return a;
    }
    return null;
  }

  /// S2's agent priority of a scene (SceneAddWithOptions,
  /// SceneSetAgentPriorities): the engine's name map holds, for each name,
  /// the agent of the scene with the highest, a tie keeping the agent that
  /// came first (formats/s2/bindings.md "Scene swaps"); null in S1 sessions,
  /// where the first created always answers.
  int Function(GameScene s)? agentPriorityOf;

  /// A change of [agentPriorityOf]'s answers: names may resolve to other
  /// agents.
  void agentPrioritiesChanged() {
    liveVersion++;
    onLiveChanged?.call();
  }

  /// The last agent of [sc] named as the scene (case-insensitive), in the
  /// scene's agent order: the name index holds a scene's live agents in
  /// that order (both lists gain and lose them together; perf: was a scan
  /// of the scene per call, and S1's agent-setup callbacks ask it for every
  /// agent a scene sets up).
  GameAgent? lastSceneAgent(GameScene sc) {
    final l = _agents[sc.nameLower];
    if (l == null) return null;
    for (var i = l.length - 1; i >= 0; i--) {
      if (identical(l[i].scene, sc)) return l[i];
    }
    return null;
  }

  /// A snapshot of the scene manager: the active scenes, the queued opens,
  /// adds and removes, the live agents by name and the version.
  void snapWrite(SnapWriter w) {
    final open = _open;
    w
      ..list(active, w.ref)
      ..boolean(open != null);
    if (open != null) {
      w
        ..str(open.$1)
        ..str(open.$2);
    }
    w
      ..list(_adds, (a) {
        w.str(a.$1);
        w.str(a.$2);
      })
      ..strs(_removes)
      ..map(_agents, w.str, (l) => w.list(l, w.ref))
      ..list(_setupQueue, w.ref)
      ..int_(liveVersion)
      ..int_(opens);
  }

  void snapRead(SnapReader r) {
    r.listInto(active, r.ref<GameScene>);
    _open = r.boolean() ? (r.str(), r.str()) : null;
    r.listInto(_adds, () => (r.str(), r.str()));
    r.listInto(_removes, r.str);
    r.mapInto(_agents, r.str, () => r.list(r.ref<GameAgent>));
    r.listInto(_setupQueue, r.ref<GameAgent>);
    liveVersion = r.int_();
    opens = r.int_();
  }

  /// `SceneOpen`: the single slot, last wins.
  void open(String name, String code) => _open = (name, code);

  /// `SceneAdd`: one entry per scene, the first code wins.
  void add(String name, String code) {
    final key = sceneFileName(name).toLowerCase();
    if (_adds.any((e) => sceneFileName(e.$1).toLowerCase() == key)) return;
    _adds.add((name, code));
  }

  /// Whether a scene add waits for the next frame's processing.
  bool get addsQueued => _adds.isNotEmpty;

  void remove(String name) => _removes.add(name);

  /// Drops the queued opens, adds and removes (a boot's menu steps stand in
  /// for menu frames that would have processed them before its reset).
  void discardRequests() {
    _open = null;
    _adds.clear();
    _removes.clear();
  }

  /// The first active scene that isn't hidden.
  GameScene? get bottomScene {
    for (final s in active) {
      if (!s.hidden) return s;
    }
    return null;
  }

  /// `AgentDestroy`: queued unless already queued.
  void queueDestroy(GameAgent a) {
    if (!a.alive || a.scene.destroyQueue.contains(a)) return;
    a.scene.destroyQueue.add(a);
  }

  /// A new agent from [data] in active [s] (`Scene::CreateAgentFromInfo`):
  /// findable at once, initialised; its setup is the caller's.
  GameAgent createAgent(GameScene s, SliceAgent data) {
    final a = GameAgent(data, s);
    s.agents.add(a);
    _agents.putIfAbsent(a.nameLower, () => []).add(a);
    liveVersion++;
    onLiveChanged?.call();
    hooks.initAgent(a);
    return a;
  }

  /// `SceneDeleteAgent`: the deferred-delete flush's steps at once — [info]'s
  /// live agent destroyed, the info removed from [s].
  void deleteNow(GameScene s, SliceAgent info) {
    final live = s.agents.where((a) => identical(a.data, info)).firstOrNull;
    if (live == null) {
      s.agentData.remove(info);
      return;
    }
    s.destroyQueue.remove(live);
    _destroy(live, removeInfo: true);
  }

  void _destroy(GameAgent a, {required bool removeInfo, bool? excluded}) {
    if (!a.alive) return;
    final ex = excluded ?? hooks.sceneExcluded(a.scene);
    hooks.destroyAgent(a);
    hooks.releaseRuntimeProps(a, excluded: ex);
    a.alive = false;
    liveVersion++;
    _agents[a.nameLower]?.remove(a);
    onLiveChanged?.call();
    a.scene.agents.remove(a);
    for (final c in [...a.children]) {
      c.attachTo(null);
    }
    a.attachTo(null);
    if (removeInfo) a.scene.agentData.remove(a.data);
  }

  /// The scene processor's frame step.
  void process(double dt) {
    for (final s in active) {
      s.time += dt * s.timeScale;
    }
    // Deferred agent deletions (`Scene_FlushDeferredAgentDeletes`).
    for (final s in [...active]) {
      final queued = [...s.destroyQueue];
      s.destroyQueue.clear();
      for (final a in queued) {
        _destroy(a, removeInfo: true);
      }
    }
    final open = _open;
    if (open != null) {
      opens++;
      removeAll();
      final s = scene(open.$1);
      if (s != null) {
        _activate(s);
        hooks.runSceneCode(open.$2);
        hooks.sceneOpenFinished(s);
      } else {
        hooks.sceneMissing(open.$1, open: true);
      }
      _open = null;
    }
    for (var i = 0; i < _adds.length; i++) {
      final (name, code) = _adds[i];
      final s = scene(name);
      if (s == null) {
        hooks.sceneMissing(name, open: false);
        continue;
      }
      if (!s.active) _activate(s);
      hooks.runSceneCode(code);
      hooks.sceneAddFinished(s);
    }
    _adds.clear();
    final removes = [..._removes];
    _removes.clear();
    for (final name in removes) {
      final s = scene(name);
      if (s != null && s.active) _close(s);
    }
  }

  /// `Scene_RemoveAll`: every dialog stopped, every scene closed (the
  /// order of the two is [INF]).
  void removeAll() {
    hooks.stopAllDialogs();
    for (final s in [...active]) {
      _close(s);
    }
  }

  /// `Scene_Activate`: the agents created (and initialised), the scene
  /// inserted by render priority, then agent setup.
  void _activate(GameScene s) {
    final created = [for (final d in s.agentData) GameAgent(d, s)];
    liveVersion++;
    for (final a in created) {
      s.agents.add(a);
      _agents.putIfAbsent(a.nameLower, () => []).add(a);
      onLiveChanged?.call();
      hooks.initAgent(a);
    }
    s.active = true;
    var at = active.length;
    while (at > 0 && active[at - 1].renderPriority > s.renderPriority) {
      at--;
    }
    active.insert(at, s);
    setUp(created);
  }

  /// Agent setup for [agents]: queued behind any agents still waiting (one
  /// queue, appended by the agent constructor), then the pass runs
  /// ([runSetup]) unless one is running: a nested call (Lua `AgentCreate`
  /// inside a setup callback, e.g. GenerateLookAtTargets making
  /// `obj_lookAt<Name>`) returns at once on the busy flag, and the running
  /// pass sets the new agent up after the agents queued before it (see
  /// formats/telltale/engine-api/scenes.md, "Agent setup order") [ORACLE
  /// ep107 TownExcavatedDawn].
  void setUp(List<GameAgent> agents) {
    if (agents.isEmpty) return;
    _setupQueue.addAll(agents);
    if (_settingUp) return;
    runSetup();
  }

  /// Agents created but not set up yet, in creation order.
  final _setupQueue = <GameAgent>[];
  bool _settingUp = false;

  /// The setup pass over the queue: per agent the setup callbacks, then the
  /// attach to the agent its Location Info names (scene data's
  /// `attachAgent`); then a full property flush. The loop reads an agent's
  /// successor before setting it up, so agents created while the last
  /// queued one is set up stay queued for the next pass: the frame's own
  /// call (the session's `agentSetup` step) or the next activation's. Empty
  /// queue: nothing, no flush.
  void runSetup() {
    if (_setupQueue.isEmpty || _settingUp) return;
    _settingUp = true;
    try {
      while (_setupQueue.isNotEmpty) {
        final a = _setupQueue.removeAt(0);
        final hasNext = _setupQueue.isNotEmpty;
        if (a.alive) {
          hooks.setUpAgent(a);
          final to = a.attachedTo;
          if (a.alive && to != null && to.isNotEmpty) {
            final p = findAgent(to);
            if (p != null && !identical(p, a)) {
              a.attachTo(p, node: a.attachedNode);
            }
          }
        }
        if (!hasNext) break;
      }
    } finally {
      _settingUp = false;
    }
    hooks.setupFlush();
  }

  /// `Scene_Close`: every agent destroyed (transient AgentInfos dropped),
  /// then the property flush.
  void _close(GameScene s) {
    s.cameraCallbacks.clear();
    s.cameraLayer.clear();
    s.clearCameraCache();
    s.destroyQueue.clear();
    // The flag lives on the Scene, so it outlives the scene agent the loop
    // destroys first.
    final excluded = hooks.sceneExcluded(s);
    for (final a in [...s.agents]) {
      _destroy(a, removeInfo: false, excluded: excluded);
    }
    s.agentData.removeWhere((d) => d.json['transient'] == true);
    s.agents.clear();
    s.active = false;
    active.remove(s);
    hooks.sceneClosed(s);
  }
}
