import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter_scene/scene.dart';
import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_jobs/mcsm_jobs.dart' show lowerThreadQos, restoreThreadQos;
import 'package:mcsm_look_scene/mcsm_look_scene.dart';
import 'package:mcsm_particles/mcsm_particles.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart';
import 'package:vector_math/vector_math.dart';

/// The slice's particle emitters (agents with `module_particleemitter.prop`)
/// driven from the game: each frame's values (runtime, scene keys, props),
/// the agent's world transform, the emitter update and bucket simulation on
/// the raw frame dt ([step], REPORT-particles §4), then the fill toward the
/// rendered camera ([apply]). An emitter whose agent isn't alive (its scene
/// closed) neither spawns nor draws.
class ParticleBinding {
  ParticleBinding._(this._game, this._look, this._emitters);

  static Future<ParticleBinding> create(
    GameView game,
    Scene scene, {
    required String slice,
    LookBinding? look,
    void Function(String message)? log,
    Iterable<SliceAgent>? agents,
  }) async {
    final rt = game.runtime;
    final emitters = <_Emitter>[];
    var vfx = 0;
    // [agents]: one scene's entries (a scene host); default every agent.
    for (final a in agents ?? rt.slice.agents) {
      final props = [
        for (final p in (a.json['props'] as List? ?? const []))
          '$p'.toLowerCase(),
      ];
      if (props.contains('module_particleemitter.prop')) {
        final values = _Values(rt, a.name, a);
        final params = EmitterParams.read(values.record());
        emitters.add(
          await _build(
            scene,
            look,
            log,
            slice: slice,
            agent: a,
            values: values,
            params: params,
            name: a.name,
            // Stable across runs (captures stay deterministic).
            seed: int.parse(symbolOf(a.name).substring(8), radix: 16),
          ),
        );
      }
      if (props.contains('module_vfx_group.prop')) {
        // The agent's VFX group (component 0x817cb0, set up by 0x8181b0):
        // one emitter per `VFX Properties` entry, each reading that prop
        // file's own keys (0x7f3f10 is given the file's handle, not the
        // agent's set) and placed by the agent's node; the group's
        // `Emitters - Enabled` and `Emitters - Effect Scale` are pushed
        // into every emitter (0x817c30 → 0x7f12d0, 0x817c70 → 0x7efab0).
        final list = _Values(rt, a.name, a)('VFX Properties');
        var i = 0;
        for (final h in list is List ? list : const <Object?>[]) {
          final file = switch (h) {
            {'file': final String f} when f.isNotEmpty => f,
            final String f when f.isNotEmpty => f,
            _ => null,
          };
          if (file == null) continue;
          final fx = rt.slice.prop(file);
          if (fx == null) {
            log?.call('particles: ${a.name}: no $file in the slice');
            continue;
          }
          final name = '${a.name}/$file';
          // Its own record of the two group keys it reads ([_Values.moved]).
          final group = _Values(rt, a.name, a);
          emitters.add(
            await _build(
              scene,
              look,
              log,
              slice: slice,
              agent: a,
              values: group,
              params: _vfxParams(fx, group.record()),
              name: name,
              seed: int.parse(symbolOf(name).substring(8), radix: 16) ^ i++,
              fx: fx,
            ),
          );
          vfx++;
        }
      }
    }
    log?.call(
      'particles: ${emitters.length} emitters'
      '${vfx > 0 ? ' ($vfx from VFX groups)' : ''}',
    );
    return ParticleBinding._(game, look, emitters)..log = log;
  }

  static Future<_Emitter> _build(
    Scene scene,
    LookBinding? look,
    void Function(String message)? log, {
    required String slice,
    required SliceAgent agent,
    required _Values values,
    required EmitterParams params,
    required String name,
    required int seed,
    Map<String, Object?>? fx,
  }) async {
    ParticleCurves? curves;
    if (params.properties case final f?) {
      final path = '$slice/particles/$f.json';
      if (File(path).existsSync()) {
        curves = await (_curves[path] ??= _onWorker(
          path,
          ParticleCurves.fromJson,
        ));
      } else {
        log?.call('particles: $name: no $f in the slice');
      }
    }
    SpriteDef? sprite;
    if (params.sprite case final f?) {
      final path = '$slice/json/sprite/$f.json';
      if (File(path).existsSync()) {
        sprite = await (_sprites[path] ??= _onWorker(path, SpriteDef.fromJson));
      } else {
        log?.call('particles: $name: no $f in the slice');
      }
    }
    final emitter = ParticleEmitter(params, curves, sprite, seed: seed);
    final texture = sprite?.texture;
    final draw = await ParticleDraw.create(
      name: 'particles:$name',
      texture: texture == null ? null : '$slice/textures/$texture',
      blendMode: emitter.blendMode,
      filter: texture == null ? null : _filterOf(slice, texture),
      softDepth: params.softDepthTest,
    );
    // Ruling (REPORT-particles §5 target 8, cross-bucket order not
    // traced): particles draw after the scene's blended meshes, sprite
    // buckets (the smoke) before streaks (the flame), as the footage.
    draw.node.renderOrder = params.geometry == ParticleGeometry.streak ? 2 : 1;
    scene.add(draw.node);
    // Not in the glow mask (REPORT-particles §3.1).
    look?.glow?.blended.add(draw.material);
    return _Emitter(agent.name, agent, values, emitter, draw, fx: fx);
  }

  /// A VFX group emitter's params: the prop file's keys (its parents
  /// merged), with Enabled and Effect Scale the group's. The emitter's own
  /// callbacks set both from the file when it is made (0x7f5445's
  /// 0x42c6a0), then the group's callbacks, registered on the agent after
  /// the `VFX Properties` one that made the emitters, set them again
  /// (0x8181b0's 0x42c6a0); nothing writes the file's keys later, so the
  /// group's values are the ones in force.
  static EmitterParams _vfxParams(
    Map<String, Object?> fx,
    Object? Function(String key) group,
  ) => EmitterParams.read(
    (key) => switch (key) {
      'Emitter - Enabled' => group('Emitters - Enabled') ?? true,
      'Emitter - Effect Scale' => group('Emitters - Effect Scale') ?? 1.0,
      _ => fx[symbolOf(key)],
    },
  );

  // Each particle and sprite file parsed once per process (they're
  // immutable; the recap's Ep101 copies and the UI scenes share them), on a
  // worker isolate at utility QoS: a host built during play parsed them on
  // the UI isolate (the recap's switches: ~100 ms at a time).
  static final _curves = <String, Future<ParticleCurves>>{};

  /// The atlas texture's sampling from its sidecar (`<stem>.json` beside the
  /// PNG), read once per file; null when the slice lacks it.
  static ParticleTextureFilter? _filterOf(String slice, String png) =>
      _filters.putIfAbsent('$slice/textures/$png', () {
        final dot = png.lastIndexOf('.');
        final f = File(
          '$slice/textures/${dot < 0 ? png : png.substring(0, dot)}.json',
        );
        if (!f.existsSync()) return null;
        return ParticleTextureFilter.fromJson(
          jsonDecode(f.readAsStringSync()) as Map<String, Object?>,
        );
      });
  static final _filters = <String, ParticleTextureFilter?>{};
  static final _sprites = <String, Future<SpriteDef>>{};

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

  final GameView _game;
  final LookBinding? _look;
  final List<_Emitter> _emitters;
  void Function(String message)? log;
  final _reported = <String>{};
  final _quads = ParticleQuads();

  /// A tagged entry (an episode scene's) is alive only as itself.
  bool _alive(_Emitter e) => e.entry.scene == null
      ? _game.findAgent(e.agent) != null
      : _game.isLive(e.entry);

  /// The emitter updates and bucket simulations for [dt] seconds.
  void step(double dt) {
    final world = _game.runtime.world;
    for (final e in _emitters) {
      if (!_alive(e)) continue;
      // The params are re-read only when the agent's properties moved (the
      // slice's answers never change).
      final v = _game.runtime.agentSet(e.agent, entry: e.entry).deepVersion;
      if (v != e.paramsVersion) {
        e.paramsVersion = v;
        // ...and only when a key they read can have changed (perf: chores
        // key other properties of an emitter agent every frame, the fire
        // blocks' flipbook `Move V`, and a re-read was ~60 lookups).
        if (e.values.moved()) {
          final fx = e.fx;
          e.emitter.params = fx == null
              ? EmitterParams.read(e.values.record())
              : _vfxParams(fx, e.values.record());
        }
      }
      e.emitter
        ..update(dt, _emitterWorld(e, world))
        ..simulate(dt);
      for (final u in e.emitter.unsupported) {
        if (_reported.add('${e.agent}: $u')) {
          log?.call('particles: ${e.agent}: $u not modelled');
        }
      }
    }
  }

  /// The emitter's world for this frame's update: an agent attached to a
  /// bone of another one sits where its parent's root is now, but at last
  /// frame's place relative to that root. The emitter update (0x7f1bd0) reads the
  /// agent node's world before the frame's skeleton poses reach the bone
  /// nodes, while the roots have moved already [ORACLE 2026-10-31, Wine
  /// oracle + gdb on 0x7f1bd0, Ep106 swamp tilingStageFour 4.91–5.41 s:
  /// obj_swordDiamondJesse's emitter world has the hand's height of the
  /// frame before and Jesse's run of this frame; its streaks hang where the
  /// blade was during the fast swing]. Particles draw with this world too.
  static Matrix4 _emitterWorld(_Emitter e, AgentWorld world) {
    final now = world.worldOf(e.agent);
    final li = world.parentOf(e.agent);
    // Only a bone moves with the pose; a root attachment's place is the
    // same either way (and stays bit-identical).
    if (li == null ||
        !li.attached ||
        li.node == LocationInfo.rootNode ||
        li.node == symbolOf(li.agent)) {
      e.relative = null;
      return now;
    }
    final parent = world.worldOf(li.agent);
    final relative = Matrix4.inverted(parent)..multiply(now);
    final last = e.relative;
    e.relative = relative;
    return last == null ? now : (parent..multiply(last));
  }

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
    for (final e in _emitters) {
      // A VFX group's emitters draw only while their agent is shown: an
      // AgentHide of the agent takes its particles off the screen [ORACLE
      // 2026-10-31, Wine oracle, Ep106 swamp: obj_swordDiamondJesse
      // detached with Emitters - Enabled true, its streaks on the blade
      // until AgentHide(true), none in the frames after]. For an emitter
      // agent [values] are its own keys, as before.
      final visible =
          cam != null && _alive(e) && e.values('Runtime: Visible') != false;
      if (!visible) {
        e.draw.apply(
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
          e.draw.apply(
            _quads..count = 0,
            visible: false,
            exposure: exposure,
            fog: fog,
          );
          continue;
        }
      }
      e.draw.apply(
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

class _Emitter {
  _Emitter(
    this.agent,
    this.entry,
    this.values,
    this.emitter,
    this.draw, {
    this.fx,
  });
  final String agent;

  /// A VFX group emitter's prop file values (by Symbol, parents merged);
  /// null for an emitter agent ([values] are then its own keys).
  final Map<String, Object?>? fx;
  final SliceAgent entry;
  final _Values values;
  final ParticleEmitter emitter;
  final ParticleDraw draw;

  /// The agent relative to its attachment parent's root last frame
  /// ([ParticleBinding._emitterWorld]); null unless attached to a bone.
  Matrix4? relative;

  /// The agent's property version its [emitter]'s params were read at.
  int? paramsVersion;
}

/// An agent's property: a chore or direct write, else the scene's value,
/// else its props' (by name or Symbol). Slice answers never change and are
/// memoized.
class _Values {
  _Values(this._rt, this._agent, this._entry);
  final Runtime _rt;
  final String _agent;
  final SliceAgent _entry;
  static final _symbols = <String, String>{};
  final _slice = <String, Object?>{};

  Object? call(String key) {
    final v = _rt.properties(_agent, entry: _entry);
    if (v.has(key)) return v[key];
    final sym = _symbols[key] ??= symbolOf(key);
    if (v.has(sym)) return v[sym];
    if (_slice.containsKey(key)) return _slice[key];
    return _slice[key] = _rt.slice.agentValueOf(_entry, key);
  }

  // What the last [recorded] reads saw: the agent's set, the store's
  // structClock and, per key read, both forms' keyClocks. While all of them
  // stand, every key resolves as it did (no write or removal of it in any
  // set, no parent list changed), as the look's valueOf memo reasons.
  PropSet? _set;
  int _struct = -1;
  final _keys = <KeyClock>[];
  final _clocks = <int>[];

  /// Starts a new record for [moved]: [call] that records each key read.
  Object? Function(String key) record() {
    final set = _rt.properties(_agent, entry: _entry).set;
    _keys.clear();
    _clocks.clear();
    _set = set;
    _struct = set.store.structClock;
    return _recorded;
  }

  Object? _recorded(String key) {
    final store = _set!.store;
    for (final k in [keyOf(key), keyOf(_symbols[key] ??= symbolOf(key))]) {
      final c = store.keyClockOf(k);
      _keys.add(c);
      _clocks.add(c.count);
    }
    return call(key);
  }

  /// Whether a key the last params read can resolve differently now.
  bool moved() {
    final set = _rt.properties(_agent, entry: _entry).set;
    final store = set.store;
    if (!identical(set, _set) || store.structClock != _struct) return true;
    for (var i = 0; i < _keys.length; i++) {
      if (_keys[i].count != _clocks[i]) return true;
    }
    return false;
  }
}
