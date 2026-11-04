import 'dart:typed_data';

import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart';
import 'package:vector_math/vector_math.dart' show Quaternion, Vector3;

import '../util/math3d.dart';

/// S2's frame source over a [Runtime]: the headless session's (checks) and
/// the player's replica (the realtime player) read alike, so what the
/// player draws is what the checks compare with the oracle.
class S2RuntimeFrameSource implements S2FrameSource {
  S2RuntimeFrameSource(
    this.runtime, {
    required this.cameraView,
    this.scene,
    this.step = 1 / 30,
  });
  final Runtime runtime;

  /// The shown camera this frame (the draw answers' in the player).
  CameraView? Function() cameraView;

  /// The shown scene's file (`adv_….scene`), whose agents draw; null: the
  /// slice's first scene agent.
  String? scene;

  @override
  double step;

  SliceIndex get _slice => runtime.slice;

  String get _sceneAgent =>
      scene ??
      (_sceneName ??= _slice.allAgents
          .firstWhere((a) => a.name.endsWith('.scene'))
          .name);
  String? _sceneName;

  @override
  S2KeyValue get sceneKeys => _keys(_sceneAgent);

  S2KeyValue _keys(String agent) {
    final view = runtime.properties(agent);
    return (k) => view[k];
  }

  /// World position and rotation, composed as the session places an agent
  /// (GameAgent.world: the parent's frame, through the bone it hangs from,
  /// then the local placement, in the exe's float operation order), and
  /// the world matrix the draw buffers read (World.worldOf).
  (List<double>, List<double>, Float32List) _placement(String agent) {
    final (p, q) = _frame(agent, 0);
    return (
      [p.x, p.y, p.z],
      [q.x, q.y, q.z, q.w],
      Float32List.fromList(runtime.world.worldOf(agent).storage),
    );
  }

  (Vec, Quat) _frame(String agent, int depth) {
    final j = runtime.world.local(agent);
    final t = j.translation, r = j.rotation;
    final lp = Vec(t.x, t.y, t.z), lq = Quat(r.x, r.y, r.z, r.w);
    final li = runtime.world.parentOf(agent);
    if (li == null || !li.attached || depth >= 16) return (lp, lq);
    var (pp, pq) = _frame(li.agent, depth + 1);
    final bone =
        li.node == LocationInfo.rootNode || li.node == symbolOf(li.agent)
        ? null
        : li.node;
    if (bone != null) {
      if (runtime.world.jointLocal(li.agent, bone) case final m?) {
        final bt = Vector3.zero(), bs = Vector3.zero();
        final bq = Quaternion.identity();
        m.decompose(bt, bq, bs);
        (pp, pq) = (
          pp + pq.rotate(Vec(bt.x, bt.y, bt.z)),
          pq * Quat(bq.x, bq.y, bq.z, bq.w),
        );
      }
    }
    return (pp + pq.rotate(lp), pq * lq);
  }

  @override
  S2CameraState? get camera {
    final v = cameraView();
    if (v == null) return null;
    final (p, q, _) = _placement(v.agent);
    return S2CameraState(
      agent: v.agent,
      keys: _keys(v.agent),
      position: p,
      rotation: q,
      fovDegrees: v.fovDegrees,
      near: v.near,
      far: v.far,
    );
  }

  @override
  Iterable<S2SceneAgent> get agents sync* {
    final live = _slice.liveAgent;
    for (final a in _slice.allAgents) {
      if (live != null) {
        if (!identical(live(a.name.toLowerCase()), a)) continue;
      }
      final keys = _keys(a.name);
      final (p, q, world) = _placement(a.name);
      final meshes = <String>[
        for (final m in (a.json['meshes'] as List?) ?? const [])
          if (m is Map && m['mesh'] is String)
            (m['mesh'] as String).replaceFirst(RegExp(r'\.d3dmesh$'), ''),
      ];
      yield S2SceneAgent(
        name: a.name,
        keys: keys,
        position: p,
        rotation: q,
        world: world,
        visible: keys('Runtime: Visible') != false,
        meshes: meshes,
      );
    }
  }
}
