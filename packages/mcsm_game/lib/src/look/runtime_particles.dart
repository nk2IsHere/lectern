import 'dart:convert';
import 'dart:typed_data';

import 'package:mcsm_look/mcsm_look.dart' show ParticleBucket;
import 'package:mcsm_particles/gameapp.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart';
import 'package:vector_math/vector_math.dart';

import '../ecs/sim_store_reader.dart';
import 'bone_trail.dart';

/// The slice's particle emitters (agents with `module_particleemitter.prop`
/// and VFX groups) driven from the game: each frame's values (runtime, scene
/// keys, props), the agent's world transform, the emitter update and bucket
/// simulation on the raw frame dt ([step]). An emitter whose agent isn't
/// alive (its scene closed) neither spawns nor draws. The player's look
/// draws them through flutter_scene; the renderer's frame source fills them
/// toward its camera.
class RuntimeParticles {
  RuntimeParticles._(
    this._runtime,
    this._live,
    this.emitters,
    this.store,
    this.sim,
  );

  /// Reads every emitter of [agents] (default: the slice's), its curves and
  /// sprite through [load] (a parse of a slice JSON file; default: read and
  /// parse here).
  /// [live]: whether an agent (with its manifest entry) is alive now.
  /// With [sim] the emitters' worlds are those of their agents' entities in
  /// the sim's store.
  static Future<RuntimeParticles> create(
    Runtime rt,
    bool Function(String agent, SliceAgent entry) live, {
    required String slice,
    SimStoreReader? sim,
    void Function(String message)? log,
    Iterable<SliceAgent>? agents,
    Future<T> Function<T>(GameFile f, T Function(Map<String, Object?>) parse)?
    load,
  }) async {
    final read = load ?? _read;
    final emitters = <RuntimeEmitter>[];
    final store = EmitterStore();
    var vfx = 0;
    Future<RuntimeEmitter> build(
      SliceAgent agent,
      ParticleValues values,
      EmitterParams params,
      String name,
      int seed, [
      Map<String, Object?>? fx,
    ]) async {
      ParticleCurves? curves;
      if (params.properties case final f?) {
        final file = sliceGameFile(slice, 'particles/$f.json');
        if (file != null) {
          curves = await (_curves['$file'] ??= read(
            file,
            ParticleCurves.fromJson,
          ));
        } else {
          log?.call('particles: $name: no $f in the slice');
        }
      }
      SpriteDef? sprite;
      if (params.sprite case final f?) {
        final file = sliceGameFile(slice, 'json/sprite/$f.json');
        if (file != null) {
          sprite = await (_sprites['$file'] ??= read(file, SpriteDef.fromJson));
        } else {
          log?.call('particles: $name: no $f in the slice');
        }
      }
      final emitter = ParticleEmitter(
        params,
        curves,
        sprite,
        seed: seed,
        store: store,
      );
      return RuntimeEmitter._(agent.name, name, agent, values, emitter, fx);
    }

    // [agents]: one scene's entries (a scene host); default every agent.
    for (final a in agents ?? rt.slice.agents) {
      final props = [
        for (final p in (a.json['props'] as List? ?? const []))
          '$p'.toLowerCase(),
      ];
      if (props.contains('module_particleemitter.prop')) {
        final values = ParticleValues(rt, a.name, a);
        emitters.add(
          await build(
            a,
            values,
            EmitterParams.read(values.record()),
            a.name,
            // Stable across runs (captures stay deterministic).
            int.parse(symbolOf(a.name).substring(8), radix: 16),
          ),
        );
      }
      if (props.contains('module_vfx_group.prop')) {
        // The agent's VFX group: one emitter per `VFX Properties` entry,
        // each reading that prop file's own keys (not the agent's set) and
        // placed by the agent's node; the group's `Emitters - Enabled` and
        // `Emitters - Effect Scale` are pushed into every emitter
        // (formats/telltale/visual/particles.md "VFX groups").
        final list = ParticleValues(rt, a.name, a)('VFX Properties');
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
          // Its own record of the two group keys it reads ([moved]).
          final group = ParticleValues(rt, a.name, a);
          emitters.add(
            await build(
              a,
              group,
              vfxParams(fx, group.record()),
              name,
              int.parse(symbolOf(name).substring(8), radix: 16) ^ i++,
              fx,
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
    return RuntimeParticles._(rt, live, emitters, store, sim)..log = log;
  }

  static Future<T> _read<T>(
    GameFile f,
    T Function(Map<String, Object?>) parse,
  ) async => parse(jsonDecode(f.readAsString()) as Map<String, Object?>);

  // Each particle and sprite file parsed once per process (they're
  // immutable; the recap's Ep101 copies and the UI scenes share them).
  static final _curves = <String, Future<ParticleCurves>>{};
  static final _sprites = <String, Future<SpriteDef>>{};

  /// A VFX group emitter's params: the prop file's keys (its parents
  /// merged), with Enabled and Effect Scale the group's. The emitter's own
  /// callbacks set both from the file when it is made, then the group's,
  /// registered on the agent after the `VFX Properties` one that made the
  /// emitters, set them again; nothing writes the file's keys later, so the
  /// group's values are the ones in force.
  static EmitterParams vfxParams(
    Map<String, Object?> fx,
    Object? Function(String key) group,
  ) => EmitterParams.read(
    (key) => switch (key) {
      'Emitter - Enabled' => group('Emitters - Enabled') ?? true,
      'Emitter - Effect Scale' => group('Emitters - Effect Scale') ?? 1.0,
      _ => fx[symbolOf(key)],
    },
  );

  final Runtime _runtime;
  final bool Function(String agent, SliceAgent entry) _live;
  final List<RuntimeEmitter> emitters;

  /// The live particles of [emitters].
  final EmitterStore store;

  /// The blocks that this build's fills reserve from, null for none. A
  /// build that begins with [beginBuild] takes [vertexBlocks].
  VertexBlocks? get blocks => _blocks;
  VertexBlocks? _blocks;

  /// The blocks that this build's fills reserved. The next build lets go of
  /// those that its plan did not take.
  // alloc: once per session's particles
  final reserved = <Uint8List>[];

  /// The emitters that wait for this view's fill stage.
  // alloc: once per session's particles
  final pending = <RuntimeEmitter>[];

  /// This view's buckets filled toward [camera], in emitter order, of the
  /// emitters that show in the scene [scene] (lower-cased). With [blocks]
  /// the fills run as one stage of the store into reserved blocks.
  List<ParticleBucket> buckets(ParticleCamera camera, String? scene) {
    final out = <ParticleBucket>[];
    final blocks = _blocks, pending = this.pending..clear();
    for (final e in emitters) {
      // An episode's emitter draws in its own scene's frame only.
      final own = e.sceneLower;
      if (scene != null && own != null && own != scene) continue;
      if (!shown(e)) continue;
      if (blocks == null) {
        final q = e.emitter.fill(camera, e.quads);
        if (q.count == 0) continue;
        // The emitter's own quads, which hold until its next fill.
        out.add(
          _bucket(
            e,
            q.count,
            Uint8List.sublistView(q.vertices, 0, q.count * 108),
          ),
        );
        continue;
      }
      // The fill stage writes into a block of the plan's store with room
      // for all the emitter's particles.
      final live = e.emitter.particleCount;
      if (live == 0) continue;
      final block = e.block = blocks.reserve(live * 432);
      store.wantFill(e.emitter, camera, blocks.addressOf(block));
      pending.add(e);
    }
    if (blocks == null) return out;
    store.fill();
    for (var i = 0; i < pending.length; i++) {
      final e = pending[i], block = e.block!;
      e.block = null;
      final n = store.drawn(e.emitter.id);
      if (n == 0) {
        blocks.unreserve(block);
        continue;
      }
      final bytes = blocks.trim(block, n * 432);
      reserved.add(bytes);
      out.add(_bucket(e, n, bytes, owned: true));
    }
    return out;
  }

  /// The bucket of [e] with the [count] quads of [vertices].
  static ParticleBucket _bucket(
    RuntimeEmitter e,
    int count,
    Uint8List vertices, {
    bool owned = false,
  }) {
    final params = e.emitter.params;
    return ParticleBucket(
      key: e,
      texture: e.emitter.sprite?.texture,
      additive: e.emitter.blendMode == 5 || e.emitter.blendMode == 8,
      softDepth: params.softDepthTest,
      streak: params.geometry == ParticleGeometry.streak,
      count: count,
      vertices: vertices,
      owned: owned,
    );
  }

  /// Starts a build. The blocks of the last build that its plan did not
  /// take go.
  void beginBuild() {
    final b = _blocks;
    if (b != null) {
      for (var i = 0; i < reserved.length; i++) {
        b.unreserve(reserved[i]);
      }
    }
    reserved.clear();
    _blocks = vertexBlocks;
  }

  /// The sim's store that holds the emitters' worlds, null for a replica
  /// that applies every record.
  final SimStoreReader? sim;
  void Function(String message)? log;
  final _reported = <String>{};

  /// Returns true when [e]'s agent is alive. After [frameApplied] and [step]
  /// it is the answer that the step took.
  bool alive(RuntimeEmitter e) => _stepped ? e._alive : _live(e.agent, e.entry);

  /// Whether [e] draws this frame: alive and its agent shown (an AgentHide
  /// takes a VFX group's particles off the screen [ORACLE ep106 swamp
  /// obj_swordDiamondJesse]).
  bool shown(RuntimeEmitter e) {
    if (!alive(e)) return false;
    // The step of this frame read the property version of the agent's set,
    // whose keys are all that the visibility reads.
    if (_stepped && e._visibleAt == e._paramsVersion) return e._visible;
    final visible = e.values('Runtime: Visible') != false;
    if (_stepped) {
      e
        .._visible = visible
        .._visibleAt = e._paramsVersion!;
    }
    return visible;
  }

  /// True when [step] ran since the host's last [frameApplied].
  bool _stepped = false;

  /// Tells the emitters that the host applied a frame of the game. The
  /// [step] after it keeps each emitter's answer of [alive] for the frame.
  void frameApplied() {
    _stepped = false;
    _tracked = true;
  }

  /// True once the host tells the emitters of its frames ([frameApplied]).
  bool _tracked = false;

  /// The emitter updates, then the bucket simulations of the updated
  /// emitters, for [dt] seconds.
  void step(double dt) {
    final world = _runtime.world;
    final fixes = _runtime.slice.fixes;
    _stepped = false;
    for (final e in emitters) {
      final alive = e._alive = _live(e.agent, e.entry);
      if (!alive) continue;
      // The params are re-read only when the agent's properties moved (the
      // slice's answers never change), and only when a key they read can
      // have changed (perf: chores key other properties of an emitter agent
      // every frame).
      final v = _runtime.agentSet(e.agent, entry: e.entry).deepVersion;
      if (v != e._paramsVersion) {
        e._paramsVersion = v;
        if (e.values.moved()) {
          final fx = e.fx;
          e.emitter.params = fx == null
              ? EmitterParams.read(e.values.record())
              : vfxParams(fx, e.values.record());
        }
      }
      e.emitter.update(dt, _emitterWorld(e, world, sim, dt, fixes));
      // The set of what the emitter does not model only grows.
      final unsupported = e.emitter.unsupported;
      if (unsupported.length != e._unsupported) {
        e._unsupported = unsupported.length;
        for (final u in unsupported) {
          if (_reported.add('${e.agent}: $u')) {
            log?.call('particles: ${e.agent}: $u not modelled');
          }
        }
      }
    }
    store.simulate(dt);
    _stepped = _tracked;
  }

  static final _now = Matrix4.zero(), _parent = Matrix4.zero();
  static final _past = Matrix4.zero();

  /// The emitter's world for this frame's update: an agent attached to a
  /// bone of another one sits where its parent's root is now, but at last
  /// frame's place relative to that root: the emitter update reads the
  /// agent node's world before the frame's skeleton poses reach the bone
  /// nodes (formats/telltale/visual/particles.md "The emitter's world lags
  /// the bones by one frame"). Particles draw with this world too. With
  /// [fixes] that place is [BoneTrail.lag] old at every frame rate.
  static Matrix4 _emitterWorld(
    RuntimeEmitter e,
    AgentWorld world,
    SimStoreReader? sim,
    double dt,
    bool fixes,
  ) {
    if (sim != null) {
      if (_storeWorld(e, sim, dt, fixes) case final w?) return w;
    }
    // The update copies the world it is given: one scratch serves every
    // emitter.
    final now = world.worldInto(e.agent, _now);
    final li = world.parentOf(e.agent);
    // Only a bone moves with the pose; a root attachment's place is the
    // same either way (and stays bit-identical).
    if (li == null ||
        !li.attached ||
        li.node == LocationInfo.rootNode ||
        li.node == symbolOf(li.agent)) {
      e._leftBone();
      return now;
    }
    return _relative(e, now, world.worldInto(li.agent, _parent), dt, fixes);
  }

  /// [_emitterWorld] from the `Placement` of the agent's entity in the bound
  /// slot of [s], as the sim made it with [AgentWorld.worldInto]. Returns
  /// null when the agent or the parent that it hangs from by a bone has no
  /// live entity there.
  static Matrix4? _storeWorld(
    RuntimeEmitter e,
    SimStoreReader s,
    double dt,
    bool fixes,
  ) {
    final r = s.reader;
    if (r == null || r.slot < 0) return null;
    if (e._entityAt != s.serial) {
      e
        .._entity = s.idOfKey(e.entry.key)
        .._entityAt = s.serial;
    }
    final id = e._entity;
    if (id < 0 || !r.isAlive(id)) return null;
    final p = s.tables!.placement;
    final hi = p.nodeHi(id), lo = p.nodeLo(id), pid = p.parent(id);
    // Only a bone moves with the pose. The root node is 0 and the parent's
    // own node is its symbol.
    var bone = p.attached(id) && (hi != 0 || lo != 0);
    if (bone) {
      final name = pid < 0 || !r.isAlive(pid) ? null : s.names[pid];
      if (name == null) return null;
      final sym = symbolKey(name);
      bone = hi != sym >>> 32 || lo != sym & 0xFFFFFFFF;
    }
    final now = _now.storage;
    for (var k = 0; k < 16; k++) {
      now[k] = p.world(id, k);
    }
    if (!bone) {
      e._leftBone();
      return _now;
    }
    final parent = _parent.storage;
    for (var k = 0; k < 16; k++) {
      parent[k] = p.world(pid, k);
    }
    return _relative(e, _now, _parent, dt, fixes);
  }

  /// The world of [e]'s agent [now] at last frame's place relative to its
  /// [parent]'s root, which keeps this frame's relative for the next.
  /// With [fixes] it takes the trail's place instead.
  static Matrix4 _relative(
    RuntimeEmitter e,
    Matrix4 now,
    Matrix4 parent,
    double dt,
    bool fixes,
  ) {
    if (fixes) {
      final trail = e._trail ??= BoneTrail(); // alloc: once per emitter
      final place = trail.next(dt);
      if (place.copyInverse(parent) == 0.0) {
        throw ArgumentError.value(parent, 'other', 'Matrix cannot be inverted');
      }
      place.multiply(now);
      trail.at(_past);
      return parent..multiply(_past);
    }
    // The relative of this frame goes into the matrix of the frame before
    // last, after the world takes last frame's.
    final had = e._hasRelative;
    final last = e._relatives[e._turn], next = e._relatives[e._turn ^ 1];
    if (next.copyInverse(parent) == 0.0) {
      throw ArgumentError.value(parent, 'other', 'Matrix cannot be inverted');
    }
    next.multiply(now);
    e
      .._turn ^= 1
      .._hasRelative = true;
    return had ? (parent..multiply(last)) : now;
  }
}

/// One emitter: its agent, name (the agent's, or `<agent>/<prop file>` for a
/// VFX group's), values and simulation.
class RuntimeEmitter {
  RuntimeEmitter._(
    this.agent,
    this.name,
    this.entry,
    this.values,
    this.emitter,
    this.fx,
  );
  final String agent, name;

  /// A VFX group emitter's prop file values (by Symbol, parents merged);
  /// null for an emitter agent ([values] are then its own keys).
  final Map<String, Object?>? fx;
  final SliceAgent entry;
  final ParticleValues values;
  final ParticleEmitter emitter;

  /// Its last fill's quads, kept for the views that the frame's particle
  /// buckets take of them.
  final quads = ParticleQuads();

  /// The block that its fill in this view's stage writes into.
  Uint8List? block;

  /// The entry's scene lower-cased.
  late final String? sceneLower = entry.scene?.toLowerCase();

  // The agent relative to its attachment parent's root in the last two
  // frames, last frame's at [_turn], held while attached to a bone.
  // alloc: once per emitter
  late final _relatives = [Matrix4.zero(), Matrix4.zero()];
  int _turn = 0;
  bool _hasRelative = false;

  /// The places on the bone for the mod Original Game Fixes, else null.
  BoneTrail? _trail;

  void _leftBone() {
    _hasRelative = false;
    _trail?.clear();
  }

  // The agent's entity in the sim's store and the serial of the store at
  // which it was found.
  int _entity = -1, _entityAt = -1;

  // The agent's answer of alive at the last step and the count of the
  // reported parts that the emitter does not model.
  bool _alive = false;
  int _unsupported = 0;

  // The agent's Runtime: Visible as read at the property version
  // [_visibleAt].
  bool _visible = false;
  int _visibleAt = -1;

  // The agent's property version its params were read at.
  int? _paramsVersion;
}

/// An agent's property: a chore or direct write, else the scene's value,
/// else its props' (by name or Symbol). Slice answers never change and are
/// memoized.
class ParticleValues {
  ParticleValues(this._rt, this._agent, this._entry);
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

  // What the last [record]ed reads saw: the agent's set, the store's
  // structClock and, per key read, both forms' keyClocks. While all of them
  // stand, every key resolves as it did.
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
