// Scenes: the single pending open, the add and remove queues, activation and
// close (REPORT-engine Q5; processor 0x4a3590, Scene_Activate 0x4a32a0,
// Scene_RemoveAll 0x49bf00).
import 'package:mcsm_chore/mcsm_chore.dart';

import 'math3d.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart' show ChoreHandle;

/// A live agent: created by its scene's activation, destroyed by its close.
class GameAgent {
  GameAgent(this.data, this.scene)
    : position = _vec(data.json['translation'], const [0, 0, 0]),
      rotation = _vec(data.json['rotation'], const [0, 0, 0, 1]),
      hidden = data.json['startVisible'] == false;

  final SliceAgent data;
  final GameScene scene;

  /// The name as stored (original case).
  String get name => data.name;
  bool alive = true;

  /// The hidden flag (+0xb0): `AgentHide`, `Runtime: Visible`.
  bool hidden;

  /// The node's local translation and rotation (node +0x2c, +0x1c;
  /// `AgentGetPos`).
  List<double> position;
  List<double> rotation;

  /// The node it is attached to: [parent]'s root, or its node [parentNode]
  /// (a Symbol; 0 = the root). Children are newest-first (0x6b23d9).
  GameAgent? parent;
  int parentNode = 0;
  final children = <GameAgent>[];

  /// `AgentAddOnDestroyCallback` functions (agent +0x24).
  final destroyCallbacks = <Object>[];

  Vec get localPos => Vec(position[0], position[1], position[2]);
  Quat get localQuat => Quat(rotation[0], rotation[1], rotation[2], rotation[3]);
  set localPos(Vec v) => position = [v.x, v.y, v.z];
  set localQuat(Quat q) => rotation = [q.x, q.y, q.z, q.w];

  /// The world transform: `P.pos + rotate(P.quat, local)`, `P.quat ⊗
  /// local` (0x4866c0); a node of the parent (a bone) counts as its root.
  (Vec, Quat) get world {
    final p = parent;
    if (p == null || !p.alive) return (localPos, localQuat);
    final (pp, pq) = p.world;
    return (pp + pq.rotate(localPos), pq * localQuat);
  }

  /// `Node::AttachTo` (0x6b1ff0): out of the old parent's list, at the head
  /// of the new one's.
  void attachTo(GameAgent? p, {int node = 0}) {
    parent?.children.remove(this);
    parent = p;
    parentNode = p == null ? 0 : node;
    p?.children.insert(0, this);
  }

  /// Has a Camera component.
  bool get isCamera => data.kind == 'camera';

  /// The WalkAnimator's base-layer chores (a character's).
  final baseLayers = <ChoreHandle>[];

  /// The agent it is attached to in the scene data, if any.
  String? get attachedTo => data.json['attachAgent'] as String?;

  static List<double> _vec(Object? v, List<double> d) =>
      v is List ? [for (final x in v) (x as num).toDouble()] : [...d];
}

/// A scene the slice has (`<name>.scene`), active or not. The hidden flag
/// persists across close and activation (it lives on the cached Scene).
class GameScene {
  GameScene(this.name, this.renderPriority, this.agentData);
  final String name;
  int renderPriority;

  /// The scene agent first, then the AgentInfos in file order.
  final List<SliceAgent> agentData;
  bool active = false;
  bool hidden = false;

  /// `dt × time scale` accumulated while active.
  double time = 0;
  double timeScale = 1;
  final agents = <GameAgent>[];

  /// Camera-change callback names (`SceneAddOnCameraChangeCallback`).
  final cameraCallbacks = <String>[];

  /// The Lua camera layer (scene +0xe0), front = top; may repeat a camera.
  final cameraLayer = <GameAgent>[];
  GameAgent? _camera;

  /// `Scene::GetCamera` (0x499cf0): the cached current camera while alive,
  /// else the first live layer top (dead fronts pruned), cached.
  GameAgent? get camera {
    final c = _camera;
    if (c != null && c.alive) return c;
    while (cameraLayer.isNotEmpty && !cameraLayer.first.alive) {
      cameraLayer.removeAt(0);
    }
    return _camera = cameraLayer.isEmpty ? null : cameraLayer.first;
  }

  /// Drops the cached camera (`Scene_OnCameraChanged` 0x49adb0).
  void clearCameraCache() => _camera = null;

  @override
  String toString() => 'GameScene($name)';
}

/// What the scene processor calls into (the session).
abstract interface class SceneHooks {
  /// `DlgExecutor_StopAll` (0x7c9d00): every dialog, no finish callbacks.
  void stopAllDialogs();

  /// Agent init (0x4ec500): the agent exists, before its scene activates.
  void initAgent(GameAgent a);

  /// Agent setup (0x4ee940): the agent-setup callbacks, main pcalls.
  void setUpAgent(GameAgent a);

  /// The agent died: its Lua table loses `__ScriptObject` and `mProps`.
  void destroyAgent(GameAgent a);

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

/// The code string of `SceneOpen`/`SceneAdd` (0x73ccc0): [nargs] is the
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
      _scenes[name.toLowerCase()] = GameScene(name, prio ?? 0, [
        for (final a in _agentsOf(name, main)) a,
      ]);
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

  Iterable<SliceAgent> _agentsOf(String scene, String? main) {
    bool mine(SliceAgent a) =>
        ((a.json['scene'] as String?) ?? main)?.toLowerCase() ==
        scene.toLowerCase();
    final list = slice.agents.where(mine).toList();
    final self = list.where((a) => a.name.toLowerCase() == scene.toLowerCase());
    return [
      ...self,
      for (final a in list)
        if (!self.contains(a) &&
            slice.agentValue(a.name, 'Scene: Transient') != true)
          a,
    ];
  }

  /// The scene [name] (`.scene` added if missing), active or not; null when
  /// the slice doesn't have it.
  GameScene? scene(String name) => _scenes[sceneFileName(name).toLowerCase()];

  /// The scene whose file is exactly [file] (case-insensitive).
  GameScene? sceneExact(String file) => _scenes[file.toLowerCase()];

  Iterable<GameScene> get scenes => _scenes.values;

  /// `Agent::Find` (0x4ec9d0): every live agent of every scene; the first
  /// created wins a name clash.
  /// The live agents attached to [a] in the scene data.
  Iterable<GameAgent> attachedTo(GameAgent a) => [
    for (final s in active)
      for (final x in s.agents)
        if (x.attachedTo?.toLowerCase() == a.name.toLowerCase()) x,
  ];

  GameAgent? findAgent(String name) {
    final l = _agents[name.toLowerCase()];
    return l == null || l.isEmpty ? null : l.first;
  }

  /// `SceneOpen`: the single slot, last wins.
  void open(String name, String code) => _open = (name, code);

  /// `SceneAdd`: one entry per scene, the first code wins.
  void add(String name, String code) {
    final key = sceneFileName(name).toLowerCase();
    if (_adds.any((e) => sceneFileName(e.$1).toLowerCase() == key)) return;
    _adds.add((name, code));
  }

  void remove(String name) => _removes.add(name);

  /// The first active scene that isn't hidden.
  GameScene? get bottomScene {
    for (final s in active) {
      if (!s.hidden) return s;
    }
    return null;
  }

  /// Frame step 8 (0x4a3590).
  void process(double dt) {
    for (final s in active) {
      s.time += dt * s.timeScale;
    }
    final open = _open;
    if (open != null) {
      removeAll();
      final s = scene(open.$1);
      if (s != null) {
        _activate(s);
        hooks.runSceneCode(open.$2);
        hooks.sceneOpenFinished(s);
      }
      _open = null;
    }
    for (var i = 0; i < _adds.length; i++) {
      final (name, code) = _adds[i];
      final s = scene(name);
      if (s == null) continue;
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
  /// order of the two is INFERRED).
  void removeAll() {
    hooks.stopAllDialogs();
    for (final s in [...active]) {
      _close(s);
    }
  }

  void _activate(GameScene s) {
    final created = [for (final d in s.agentData) GameAgent(d, s)];
    for (final a in created) {
      s.agents.add(a);
      _agents.putIfAbsent(a.name.toLowerCase(), () => []).add(a);
      hooks.initAgent(a);
    }
    // Set-up agents attach to the agent named in their Location Info
    // (0x4ee940 step 3); scene data names it by `attachAgent`.
    for (final a in created) {
      final to = a.attachedTo;
      if (to != null && to.isNotEmpty) {
        final p = findAgent(to);
        if (p != null && !identical(p, a)) a.attachTo(p);
      }
    }
    s.active = true;
    var at = active.length;
    while (at > 0 && active[at - 1].renderPriority > s.renderPriority) {
      at--;
    }
    active.insert(at, s);
    for (final a in created) {
      hooks.setUpAgent(a);
    }
  }

  void _close(GameScene s) {
    s.cameraCallbacks.clear();
    s.cameraLayer.clear();
    s.clearCameraCache();
    for (final a in s.agents) {
      hooks.destroyAgent(a);
      a.alive = false;
      _agents[a.name.toLowerCase()]?.remove(a);
      a.attachTo(null);
      for (final c in [...a.children]) {
        c.attachTo(null);
      }
    }
    s.agents.clear();
    s.active = false;
    active.remove(s);
  }
}
