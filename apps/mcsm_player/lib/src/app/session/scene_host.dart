import 'package:flutter_scene/scene.dart';
import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart';
import 'package:mcsm_slice_scene/mcsm_slice_scene.dart';
import 'package:prismarine_kept/prismarine_kept.dart';
import 'package:prismarine_scene/prismarine_scene.dart' show loadPace;

import '../../binding/scene_binding.dart';
import '../launch/args.dart';

/// One 3D scene in the player: its agents' nodes (the `.fscene` root, no
/// meshes, textures or materials: the renderer draws the frame from the
/// game's state and the slice) and the binding that keeps them where the
/// game puts them, for the cameras and attachments. An episode slice has
/// one per 3D scene; a single-scene slice one for its main scene, built
/// from every agent.
class SceneHost {
  SceneHost._(
    this.sceneFile,
    this.scene,
    this.binding, {
    required void Function(String) log,
  }) : _log = log;

  final void Function(String) _log;

  /// The runtime-created agents realized so far (by entry), and the pass in
  /// flight.
  final _runtimeAgents = Set<SliceAgent>.identity();
  Future<void>? _realizing;

  /// Realizes every pending runtime agent now (capture frames). True when
  /// any was realized: the caller applies the binding again.
  Future<bool> settleRuntimeAgents(GameView game, String slice) async {
    final agents = _runtimeAgents.length;
    for (var i = 0; i < 64; i++) {
      await _realizing;
      syncRuntimeAgents(game, slice);
      if (_realizing == null) break;
    }
    return _runtimeAgents.length != agents;
  }

  /// Agents the game created in this host's scene at run time (S1's menus
  /// clone their list buttons from a template scene: `AgentDuplicate`, and
  /// `AgentCreate` their roots and headers): each one's node, bound like
  /// the scene's own. Runs asynchronously; a frame arriving meanwhile skips
  /// it.
  void syncRuntimeAgents(GameView game, String slice) {
    final scene = game.activeScene(sceneFile);
    _tearDownDead(game, scene);
    binding.missingMeshes.clear();
    if (_realizing != null) return;
    if (scene == null) return;
    final fresh = [
      for (final i in scene.runtimeAgents)
        if (!_runtimeAgents.contains(game.slice.agentAt(i)))
          ViewAgent(game.slice.agentAt(i), scene.name),
    ];
    if (fresh.isEmpty) return;
    _realizing = () async {
      try {
        // Realized first, added together: a menu's clones appear at once,
        // not one by one as each loads.
        final ready = <(ViewAgent, Node)>[];
        for (final a in fresh) {
          _runtimeAgents.add(a.data);
          final node = await loadRuntimeAgent(slice, a.name, {
            ...a.data.json,
            'outputs': const <String, Object?>{},
          });
          if (node == null) continue;
          ready.add((a, node));
          _log('runtime agent ${a.name} realized in $sceneFile');
        }
        for (final (a, node) in ready) {
          // Destroyed while the others loaded (a menu closed at once).
          if (!game.isLive(a.data)) {
            _runtimeAgents.remove(a.data);
            continue;
          }
          binding.root.add(node);
          _realized[a.data] = (a.name, node);
          final json = a.data.json;
          binding.addAgent(
            a.name,
            node,
            meshes: [
              for (final m in (json['meshes'] as List? ?? const []))
                if (m case {'mesh': final String f})
                  f.endsWith('.d3dmesh') ? f.substring(0, f.length - 8) : f,
            ],
          );
        }
      } finally {
        _realizing = null;
      }
    }();
  }

  /// Realized runtime agents: entry → (name, node).
  final _realized = Map<SliceAgent, (String, Node)>.identity();

  /// Runtime agents the game destroyed (a closed menu's clones, its scene
  /// closed): their nodes leave the scene and the binding, so nothing
  /// leaks and no write lands on them.
  void _tearDownDead(GameView game, SceneFrame? scene) {
    if (_realized.isEmpty) return;
    // The live set kept, the dead found before any copy (perf: a set and a
    // copy of every realized entry each frame).
    final live = _live..clear();
    if (scene != null) {
      final agents = scene.runtimeAgents;
      for (var k = 0; k < agents.length; k++) {
        live.add(game.slice.agentAt(agents[k]));
      }
    }
    List<SliceAgent>? dead;
    for (final a in _realized.keys) {
      if (!live.contains(a)) (dead ??= []).add(a);
    }
    if (dead == null) return;
    for (final a in dead) {
      final (name, node) = _realized.remove(a)!;
      node.parent?.remove(node);
      binding.removeAgent(name, node);
      _runtimeAgents.remove(a);
    }
  }

  final _live = KeptSet<SliceAgent>.identity();

  /// The scene's file (`adv_forestStage.scene`).
  final String sceneFile;

  /// The nodes' scene (nothing in it draws).
  final Scene scene;
  final SceneBinding binding;

  /// Whether the host has been applied once (a host is shown only then:
  /// no frame of a half-mounted scene).
  bool applied = false;

  /// [sceneFile]'s host. [episode]: the slice tags every 3D agent with its
  /// scene, and the host takes that scene's entries; otherwise every agent
  /// and the main `.fscene` ([PlayerArgs.scenePath]).
  static Future<SceneHost> load(
    GameView game,
    PlayerArgs a,
    String sceneFile, {
    required bool episode,
    required void Function(String) log,
  }) async {
    final runtime = game.runtime;
    final slice = runtime.slice;
    final scene = Scene();
    final stem = sceneFile.toLowerCase().endsWith('.scene')
        ? sceneFile.substring(0, sceneFile.length - 6)
        : sceneFile;
    // The manifest's file, in its case (a predicted scene comes lower-cased).
    final listed = episode ? slice.sceneEntry(sceneFile)?.fscene : null;
    final path = episode
        ? '${a.slice}/${listed ?? 'scenes/$stem.fscene'}'
        : a.scenePath;
    final root = await loadSlice(path, nearest: true, log: log, prefabs: false);
    if (loadPace() case final p?) await p;
    final lower = sceneFile.toLowerCase();
    final entries = episode
        ? [
            for (final e in slice.allAgents)
              if ((e.scene ?? slice.sceneName ?? '').toLowerCase() == lower) e,
          ]
        : slice.agents.toList();
    // Their manifest entries decoded on a worker (they stay bytes until
    // read), not in this frame.
    await slice.prefetchAgentJson(entries, spawn: true);
    SliceAgent? entryOf(String agent) =>
        episode ? slice.agent(agent, scene: sceneFile) : null;
    Object? sceneValue(String agent, String key) => episode
        ? switch (entryOf(agent)) {
            final e? => slice.agentValueOf(e, key),
            null => null,
          }
        : slice.agentValue(agent, key);
    scene.add(root);
    final binding = SceneBinding(
      root,
      agents: {for (final ag in entries) ag.name},
      meshes: {
        for (final ag in entries)
          ag.name: [
            for (final m in (ag.json['meshes'] as List?) ?? const [])
              if (m case {'mesh': final String f})
                f.endsWith('.d3dmesh') ? f.substring(0, f.length - 8) : f,
          ],
      },
      log: (m) => runtime.log.add(runtime.time, 'warning', {'what': m}),
      sceneValues: sceneValue,
      localOf: runtime.world.local,
      anchorOf: runtime.world.anchor,
      runtimeOnly: slice.isRuntimeAgent,
      agentLive: (a) => game.findAgent(a) != null,
      poses: false,
    )..applyRenderScales(entries.map((ag) => ag.name), sceneValue);
    if (loadPace() case final p?) await p;
    return SceneHost._(sceneFile, scene, binding, log: log);
  }

  /// Drops the host: its scene goes with it.
  void dispose() {
    scene.removeAll();
  }
}

/// An agent's property version: the latest change in its property sets and
/// their parents (the props X, whose parents hold the transient props E and
/// everything below, as `Runtime.properties` reads them). The binding
/// re-reads an agent only when it moved. [entry]: the agent's own
/// (episode).
int propertyVersion(Runtime rt, String agent, [SliceAgent? entry]) =>
    rt.agentSet(agent, entry: entry).deepVersion;
