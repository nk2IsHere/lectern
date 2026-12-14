// Scenes: the single pending open, the add and remove queues, activation and
// close (see formats/telltale/engine-api/scenes.md, "Scenes").
import 'dart:typed_data';

import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart' show AnchorKey, ChoreHandle;
import 'package:prismarine_snap/prismarine_snap.dart';
import 'package:vector_math/vector_math.dart' show Quaternion, Vector3;

import '../api/selectable.dart' show PlacedBox;
import '../lua/objects.dart' show symbolOfLua;
import '../util/math3d.dart';
import '../walk/footsteps.dart' show Footsteps2;

part 'scene_agent.dart';

/// A scene the slice has (`<name>.scene`), active or not. The hidden flag
/// persists across close and activation (it lives on the cached Scene).
class GameScene extends SceneClock {
  GameScene(this.name, this.renderPriority, List<SliceAgent> agentData)
    : _agentData = agentData,
      index = -1;

  /// [agentData] made by [init] when first read (perf: the scene's manifest
  /// entries decode then; an episode's scenes are all made at the start).
  GameScene.deferred(
    this.name,
    this.renderPriority,
    List<SliceAgent> Function() init, {
    required this.index,
  }) : _init = init;

  final String name;

  /// The scene's place in the slice's scene list, which every isolate reads
  /// the same; −1 for a scene made apart from a scene manager.
  final int index;

  /// [name] lower-cased (made once).
  late final String nameLower = name.toLowerCase();

  /// A UI scene (`ui_*`).
  late final bool ui = nameLower.startsWith('ui_');

  /// The scene that [SceneManager.scene] finds by [name], set by the scene
  /// manager that made this scene.
  GameScene? byName;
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
    for (final (index, (name, prio)) in listed.indexed) {
      // The scene's entries are picked now (by their scene, no decode);
      // the transient filter, which reads each entry, waits for the first
      // read of the scene's agents.
      final candidates = _candidatesOf(name, main);
      _scenes[name.toLowerCase()] =
          GameScene.deferred(
              name,
              prio ?? 0,
              () => [for (final a in _agentsOf(name, candidates)) a],
              index: index,
            )
            ..choreCameraOf = hooks.choreCamera
            ..nodeInto = hooks.posedNodeInto;
    }
    for (final s in _scenes.values) {
      s.byName = scene(s.name);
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
  final _asyncRemoves = <String>[];

  /// Scenes an async remove took out of the active list whose agents live,
  /// findable by name, until the next processing destroys them.
  final _removing = <GameScene>[];
  final _agents = <String, List<GameAgent>>{};

  List<SliceAgent> _candidatesOf(String scene, String? main) {
    bool mine(SliceAgent a) =>
        (a.scene ?? main)?.toLowerCase() == scene.toLowerCase();
    return slice.allAgents.where(mine).toList();
  }

  Iterable<SliceAgent> _agentsOf(String scene, List<SliceAgent> list) {
    final lower = scene.toLowerCase();
    final self = list.where((a) => a.nameLower == lower);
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
  GameScene? sceneExact(String file) => _scenes[lowerName(file)];

  Iterable<GameScene> get scenes => _scenes.values;

  /// [_agents]' lists by agent key, for lookups only. The walks keep the
  /// map's order.
  final _byKey = <List<GameAgent>?>[];
  bool _byKeyStale = false;

  /// [a]'s list of live agents of its name, made when new.
  List<GameAgent> _named(GameAgent a) {
    final l = _agents.putIfAbsent(a.nameLower, () => []);
    if (_byKeyStale) _rekey();
    final k = a.data.key;
    if (k >= _byKey.length) _byKey.length = slice.agentKeyCount;
    _byKey[k] = l;
    return l;
  }

  List<GameAgent>? _listOf(int key) {
    if (_byKeyStale) _rekey();
    return key < _byKey.length ? _byKey[key] : null;
  }

  // alloc-cold: once after a snapshot read.
  void _rekey() {
    _byKeyStale = false;
    _byKey
      ..clear()
      ..length = slice.agentKeyCount;
    _agents.forEach((name, l) => _byKey[slice.agentKey(name)] = l);
  }

  /// The live agent whose manifest entry is [entry], else null.
  GameAgent? agentOf(SliceAgent entry) {
    // By index (perf: a closure, a filter and its iterators per ask; the
    // extractor asks per text agent a frame).
    final named = _listOf(entry.key);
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

  /// The [GameAgent.serial] of [entry]'s live agent, else null: a new
  /// serial is a new agent under the same entry (its scene closed and
  /// opened again).
  int? serialOf(SliceAgent entry) => agentOf(entry)?.serial;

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
    final k = slice.agentKey(name);
    return k < 0 ? null : findAgentByKey(k);
  }

  /// [findAgent] of a name whose agent key is [key].
  GameAgent? findAgentByKey(int key) {
    final l = _listOf(key);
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

  /// Whether an attachment's target is looked for in the attached agent's
  /// own scene first ([EngineRules.attachesInOwnScene]).
  bool attachInOwnScene = false;

  /// The agent [name] that [a]'s attachment names: its own scene's when
  /// [attachInOwnScene] and that scene has one, else [findAgent]'s.
  GameAgent? attachTarget(GameAgent a, String name) {
    if (attachInOwnScene) {
      final k = slice.agentKey(name);
      for (final b in (k < 0 ? null : _listOf(k)) ?? const <GameAgent>[]) {
        if (identical(b.scene, a.scene)) return b;
      }
    }
    return findAgent(name);
  }

  /// The live agent [name] of the scene [scene] (a chore that carries its
  /// scene binds there, ChoreInst.scene); null [scene]: [findAgent].
  GameAgent? findAgentIn(String name, String? scene) {
    if (scene == null) return findAgent(name);
    final s = lowerName(scene);
    final k = slice.agentKey(name);
    for (final a in (k < 0 ? null : _listOf(k)) ?? const <GameAgent>[]) {
      if (a.scene.nameLower == s) return a;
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
      ..strs(_asyncRemoves)
      ..list(_removing, w.ref)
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
    r.listInto(_asyncRemoves, r.str);
    r.listInto(_removing, r.ref<GameScene>);
    r.mapInto(_agents, r.str, () => r.list(r.ref<GameAgent>));
    _byKeyStale = true;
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

  /// `SceneRemoveAsync`: the processing takes the scene out of the active
  /// list (it is closed for Lua and the log), and its agents live on,
  /// findable by name with their props, until the next frame's processing
  /// destroys them (see formats/s2/bindings.md, "Scene swaps").
  void removeAsync(String name) => _asyncRemoves.add(name);

  /// Drops the queued opens, adds and removes (a boot's menu steps stand in
  /// for menu frames that would have processed them before its reset).
  void discardRequests() {
    _open = null;
    _adds.clear();
    _removes.clear();
    _asyncRemoves.clear();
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

  /// Whether an async remove took [s] out of the active list and its agents
  /// still live.
  bool isRemoving(GameScene s) => _removing.contains(s);

  /// A new agent from [data] in active [s] (`Scene::CreateAgentFromInfo`):
  /// findable at once, initialised; its setup is the caller's. In a scene
  /// an async remove is taking down it lives until the scene's agents go,
  /// and no name finds it, as the exe's name map leaves such agents out.
  GameAgent createAgent(GameScene s, SliceAgent data) {
    final a = GameAgent(data, s);
    s.agents.add(a);
    if (s.active) _named(a).add(a);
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
    final active = this.active;
    for (var i = 0; i < active.length; i++) {
      final s = active[i];
      s.time += dt * s.timeScale;
    }
    // Agents of the scenes an async remove took out last frame.
    if (_removing.isNotEmpty) {
      for (final s in _removing) {
        if (!s.active) _destroyAgents(s);
      }
      _removing.clear();
    }
    // Deferred agent deletions (`Scene_FlushDeferredAgentDeletes`), walked
    // over copies only when a scene has one.
    var deletes = false;
    for (var i = 0; i < active.length && !deletes; i++) {
      deletes = active[i].destroyQueue.isNotEmpty;
    }
    if (deletes) {
      for (final s in [...active]) {
        final queued = [...s.destroyQueue];
        s.destroyQueue.clear();
        for (final a in queued) {
          _destroy(a, removeInfo: true);
        }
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
    final asyncRemoves = [..._asyncRemoves];
    _asyncRemoves.clear();
    for (final name in asyncRemoves) {
      final s = scene(name);
      if (s == null || !s.active) continue;
      _deactivate(s);
      _removing.add(s);
      hooks.sceneClosed(s);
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
      _named(a).add(a);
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
            final p = attachTarget(a, to);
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
    _clearCameras(s);
    _destroyAgents(s);
    s.active = false;
    active.remove(s);
    hooks.sceneClosed(s);
  }

  void _deactivate(GameScene s) {
    _clearCameras(s);
    s.active = false;
    active.remove(s);
  }

  void _clearCameras(GameScene s) {
    s.cameraCallbacks.clear();
    s.cameraLayer.clear();
    s.clearCameraCache();
  }

  void _destroyAgents(GameScene s) {
    s.destroyQueue.clear();
    // The flag lives on the Scene, so it outlives the scene agent the loop
    // destroys first.
    final excluded = hooks.sceneExcluded(s);
    for (final a in [...s.agents]) {
      _destroy(a, removeInfo: false, excluded: excluded);
    }
    s.agentData.removeWhere((d) => d.json['transient'] == true);
    s.agents.clear();
  }
}
