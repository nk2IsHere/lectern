import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter_scene/scene.dart';
import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_jobs/mcsm_jobs.dart' show lowerThreadQos, restoreThreadQos;
import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_look_scene/mcsm_look_scene.dart';
import 'package:mcsm_particles/mcsm_particles.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart';
import 'package:vector_math/vector_math.dart';

/// The slice's particle emitters ([RuntimeParticles]: values, worlds,
/// updates and simulations) drawn through flutter_scene: each one's bucket
/// filled toward the rendered camera ([apply]) into its [ParticleDraw].
class ParticleBinding {
  ParticleBinding._(this._particles, this._look, this._draws);

  static Future<ParticleBinding> create(
    GameView game,
    Scene scene, {
    required String slice,
    LookBinding? look,
    void Function(String message)? log,
    Iterable<SliceAgent>? agents,
  }) async {
    final particles = await RuntimeParticles.create(
      game.runtime,
      // A tagged entry (an episode scene's) is alive only as itself.
      (agent, entry) => entry.scene == null
          ? game.findAgent(agent) != null
          : game.isLive(entry),
      slice: slice,
      log: log,
      agents: agents,
      load: _onWorker,
    );
    final draws = <ParticleDraw>[];
    for (final e in particles.emitters) {
      final params = e.emitter.params;
      final texture = e.emitter.sprite?.texture;
      final draw = await ParticleDraw.create(
        name: 'particles:${e.name}',
        texture: texture == null ? null : '$slice/textures/$texture',
        blendMode: e.emitter.blendMode,
        filter: texture == null ? null : _filterOf(slice, texture),
        softDepth: params.softDepthTest,
      );
      // Cross-bucket order not traced [INF]: particles draw after the
      // scene's blended meshes, sprite buckets (the smoke) before streaks
      // (the flame), as the footage.
      draw.node.renderOrder = params.geometry == ParticleGeometry.streak
          ? 2
          : 1;
      scene.add(draw.node);
      // Not in the glow mask.
      look?.glow?.blended.add(draw.material);
      draws.add(draw);
    }
    return ParticleBinding._(particles, look, draws);
  }

  /// The atlas texture's sampling from its sidecar (`<stem>.json` beside the
  /// PNG), read once per file; null when the slice lacks it.
  static ParticleTextureFilter? _filterOf(String slice, String png) =>
      _filters.putIfAbsent('$slice/textures/$png', () {
        final dot = png.lastIndexOf('.');
        final info = sliceTextureInfo(
          slice,
          dot < 0 ? png : png.substring(0, dot),
        );
        return info == null ? null : ParticleTextureFilter.fromJson(info);
      });
  static final _filters = <String, ParticleTextureFilter?>{};

  // Each particle and sprite file is parsed on a worker isolate at utility
  // QoS: a host built during play parsed them on the UI isolate (the
  // recap's switches: ~100 ms at a time).
  static Future<T> _onWorker<T>(
    String path,
    T Function(Map<String, Object?> json) parse,
  ) => Isolate.run(() {
    final qos = lowerThreadQos();
    try {
      return parse(
        jsonDecode(File(path).readAsStringSync()) as Map<String, Object?>,
      );
    } finally {
      restoreThreadQos(qos);
    }
  }, debugName: 'particles');

  final RuntimeParticles _particles;
  final LookBinding? _look;
  final List<ParticleDraw> _draws;
  final _quads = ParticleQuads();

  set log(void Function(String message)? f) => _particles.log = f;

  /// The emitter updates and bucket simulations for [dt] seconds.
  void step(double dt) => _particles.step(dt);

  /// Fills and uploads every bucket toward [camera] (null: nothing drawn).
  /// With [viewProjection] (the camera's over the render size), a bucket
  /// whose bounds ([ParticleEmitter.bounds]) the view misses isn't filled:
  /// none of its quads would reach a pixel.
  void apply(PerspectiveCamera? camera, {Matrix4? viewProjection}) {
    final frustum = viewProjection == null
        ? null
        : Frustum.matrix(viewProjection);
    final look = _look;
    final exposure = look?.exposure ?? 1;
    final fog =
        look?.sceneFog ??
        (enabled: false, near: 0.0, far: 0.0, color: Vector4.zero());
    final cam = camera == null ? null : _telltaleCamera(camera);
    final far = camera?.fovFar ?? 600;
    for (final (i, e) in _particles.emitters.indexed) {
      final draw = _draws[i];
      final visible = cam != null && _particles.shown(e);
      if (!visible) {
        draw.apply(
          _quads..count = 0,
          visible: false,
          exposure: exposure,
          fog: fog,
        );
        continue;
      }
      if (frustum != null) {
        final b = e.emitter.bounds();
        // Telltale → flutter_scene: z mirrored.
        if (b == null ||
            !frustum.intersectsWithAabb3(
              _box
                ..min.setValues(b[0], b[1], -b[5])
                ..max.setValues(b[3], b[4], -b[2]),
            )) {
          draw.apply(
            _quads..count = 0,
            visible: false,
            exposure: exposure,
            fog: fog,
          );
          continue;
        }
      }
      draw.apply(
        e.emitter.fill(cam, _quads),
        visible: true,
        exposure: exposure,
        fog: fog,
        far: far,
      );
    }
  }

  static final _box = Aabb3();

  /// flutter_scene's camera in the Telltale frame (z mirrored).
  static ParticleCamera _telltaleCamera(PerspectiveCamera c) {
    Vector3 m(Vector3 v) => Vector3(v.x, v.y, -v.z);
    final forward = (c.target - c.position)..normalize();
    final right = forward.cross(c.up)..normalize();
    final up = right.cross(forward)..normalize();
    return ParticleCamera(
      position: m(c.position),
      forward: m(forward),
      right: m(right),
      up: m(up),
    );
  }
}
