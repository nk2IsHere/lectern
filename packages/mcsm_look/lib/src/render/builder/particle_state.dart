import 'dart:convert';
import 'dart:typed_data';

import 'package:mcsm_chore/mcsm_chore.dart' show symbolOf;
import 'package:mcsm_particles/minecraft2.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:prismarine_frame/prismarine_frame.dart';
import 'package:prismarine_kept/prismarine_kept.dart';
import 'package:vector_math/vector_math.dart';

import '../constant_block.dart';
import '../frame_source.dart';

/// A `.particle` file as the frame draws it: its baked curves (for the
/// animation count) and its property maps rebuilt from them, each texel
/// the float as the shipped map stores it (round(f · 255) in an
/// R8G8B8A8_UNORM map, the half in an RGBA16F one; formats/s2/particles.md
/// "`.particle`"), one texture object per file.
class ParticleFile {
  ParticleFile(this.curves, this.maps);
  final ParticleCurves curves;

  /// Position, orientation and colour maps, then the Rotation 3D map when
  /// the file has four (its texels all (0, 0, 0, 1)).
  final List<ConstantTexture> maps;

  static ParticleFile? load(String slice, String file) {
    final f = sliceGameFile(slice, 'particles/$file.json');
    if (f == null) return null;
    final j = jsonDecode(f.readAsString()) as Map<String, Object?>;
    final curves = ParticleCurves.fromJson(j);
    // A slice cut before the maps were listed: three 8-bit maps.
    final formats = [for (final m in (j['maps'] as List? ?? const [])) '$m'];
    final fmts = formats.isEmpty
        ? const ['R8G8B8A8_UNORM', 'R8G8B8A8_UNORM', 'R8G8B8A8_UNORM']
        : formats;
    final rows = curves.animations.length;
    final maps = <ConstantTexture>[];
    for (var i = 0; i < fmts.length; i++) {
      final half = fmts[i] == 'R16G16B16A16_FLOAT';
      final bytes = ByteData(1024 * (rows == 0 ? 1 : rows) * (half ? 8 : 4));
      for (var a = 0; a < rows; a++) {
        final s = curves.animations[a].samples;
        for (var k = 0; k < 1024; k++) {
          for (var c = 0; c < 4; c++) {
            // The fourth map (Rotation 3D) is not among the floats.
            final v = i < 3 ? s[k * 12 + i * 4 + c] : (c == 3 ? 1.0 : 0.0);
            final t = (a * 1024 + k) * 4 + c;
            if (half) {
              bytes.setUint16(t * 2, _half(v), Endian.little);
            } else {
              bytes.setUint8(t, (v.clamp(0.0, 1.0) * 255).round());
            }
          }
        }
      }
      maps.add(
        ConstantTexture(
          fmts[i],
          bytes.buffer.asUint8List(),
          width: 1024,
          height: rows == 0 ? 1 : rows,
        ),
      );
    }
    return ParticleFile(curves, maps);
  }

  /// Float to half, rounded to nearest even (the maps' 16F texels are the
  /// floats so rounded [LOCAL particle_maps.dart]).
  static int _half(double v) {
    final b = ByteData(4)..setFloat32(0, v, Endian.little);
    final x = b.getUint32(0, Endian.little);
    final sign = (x >> 16) & 0x8000;
    var e = ((x >> 23) & 0xff) - 127 + 15;
    var m = x & 0x7fffff;
    if (e <= 0) return sign;
    if (e >= 31) return sign | 0x7c00;
    final round = m & 0x1fff;
    m >>= 13;
    if (round > 0x1000 || (round == 0x1000 && m & 1 == 1)) {
      m++;
      if (m == 0x400) {
        m = 0;
        e++;
      }
    }
    return sign | e << 10 | m;
  }
}

/// One emitter of the frame's scenes with what it was made from.
class EmitterSlot {
  EmitterSlot(this.name, this.emitter, this.keysSet, this.version);
  final String name;
  final Emitter emitter;
  Object? keysSet;
  int? version;
  int seen = 0;
  late Bucket bucket;
}

/// The frame's particle emitters and buckets, kept from frame to frame in
/// the builder's memory: each emitter agent (module_particleemitter) and
/// each entry of a VFX group's `VFX Properties`, updated once a frame in
/// the source's agent order, then every bucket simulated (Minecraft2.exe's
/// render-step order: the scene particle manager's updates, then the
/// buckets' jobs; formats/s2/particles.md "The emitter update").
class FrameParticles {
  FrameParticles(this.slice);
  final String slice;

  final slots = <String, EmitterSlot>{};

  /// Buckets by key, in the order they were made.
  final buckets = <Object, Bucket>{};
  int _frame = 0;

  final _files = <String, ParticleFile?>{};
  final _sprites = <String, SpriteDef?>{};

  ParticleFile? file(String name) =>
      _files.putIfAbsent(name, () => ParticleFile.load(slice, name));

  SpriteDef? sprite(String name) => _sprites.putIfAbsent(name, () {
    final f = sliceGameFile(slice, 'json/sprite/$name.json');
    if (f == null) return null;
    return SpriteDef.fromJson(
      jsonDecode(f.readAsString()) as Map<String, Object?>,
    );
  });

  /// One frame of [step] seconds over [source]'s agents.
  void step(FrameSource source) {
    _frame++;
    final dt = source.step;
    final group = source.propKeys('module_vfx_group.prop');
    _groups.clear();
    final agents = _agents = source.agents;
    for (var i = 0; i < agents.length; i++) {
      final a = agents[i];
      if (!_kinds(a).$3) continue;
      final world = Matrix4.fromFloat32List(Float32List.fromList(a.world));
      for (final g in affectorGroups(a.keys)) {
        addAffector(_groups.putIfAbsent(g, ParticleGroup.new), a.keys, world);
      }
    }
    for (var i = 0; i < agents.length; i++) {
      final a = agents[i];
      final (emitter, list, _, nested) = _kinds(a);
      if (emitter) _update(a.name, a, a.keys, dt);
      if (group == null) continue;
      _groupEntries(source, a, a.name, list, a.keys, group, dt, own: true);
      // `VFX Group Properties`: groups the agent's group owns, each with its
      // own entries, the owner's set keys (its Trigger Enable among them)
      // pushed onto theirs.
      if (nested is! List) continue;
      for (final (i, file) in _handles(nested).indexed) {
        final inner = source.propKeys(file);
        if (inner == null) continue;
        final keys = nestedGroupKeys(inner, a.keys, group);
        final name = '${a.name}#g$i/$file';
        _groupEntries(
          source,
          a,
          name,
          inner('VFX Properties'),
          keys,
          group,
          dt,
          own: false,
        );
      }
    }
    // Emitters whose agent left the frame's scenes go with their particles
    // (gathered in scratch).
    final gone = _gone..clear();
    for (final s in slots.values) {
      if (s.seen != _frame) gone.add(s);
    }
    for (var i = 0; i < gone.length; i++) {
      final s = gone[i];
      slots.remove(s.name);
      s.bucket.particles.removeWhere((q) => identical(q.emitter, s.emitter));
      s.bucket.emitters.remove(s.emitter);
    }
    for (final s in slots.values) {
      s.bucket.add(s.emitter);
    }
    buckets.removeWhere((_, b) => b.emitters.isEmpty);
    for (final b in buckets.values) {
      b.simulate(dt);
    }
  }

  /// The emitters of a VFX group's `VFX Properties` [list] on agent [a],
  /// under the group's keys [keys] (formats/s2/particles.md "VFX groups");
  /// [own]: the agent's own group's, not a group it owns.
  void _groupEntries(
    FrameSource source,
    SceneAgent a,
    String name,
    Object? list,
    KeyValue keys,
    KeyValue defaults,
    double dt, {
    required bool own,
  }) {
    if (list is! List) return;
    // The entries' ids and files, made again only when the list is another
    // (perf: a list, an iterator, a record and an id string per entry a
    // frame).
    final ids = _idsOf(name, list);
    for (var i = 0; i < ids.length; i += 2) {
      final id = ids[i], file = ids[i + 1];
      // The entry's keys under the group read again only when the agent's
      // keys may have changed: the entry and the module defaults are the
      // slice's props, and the group's keys are the agent's (or, nested,
      // made from them); reading every override key per entry and frame
      // was much of the step.
      final v = a.keysVersion;
      final had = _groupKeysOf[id];
      if (v != null &&
          had != null &&
          had.$1 == v &&
          identical(had.$2, a.keysSet)) {
        _update(id, a, had.$3, dt, hiddenWithAgent: own);
        continue;
      }
      final entry = source.propKeys(file);
      if (entry == null) continue;
      final groupKeys = groupKeysOf(entry, keys, defaults);
      if (v != null) _groupKeysOf[id] = (v, a.keysSet, groupKeys);
      _update(id, a, groupKeys, dt, hiddenWithAgent: own);
    }
  }

  /// [name]'s entries of [list]: id, file, id, file…, kept while the list
  /// is the same object.
  List<String> _idsOf(String name, List<Object?> list) {
    final had = _entryIds[name];
    if (had != null && identical(had.$1, list)) return had.$2;
    final handles = _handles(list);
    final ids = <String>[
      for (final (i, file) in handles.indexed) ...['$name#$i/$file', file],
    ];
    _entryIds[name] = (list, ids);
    return ids;
  }

  final _entryIds = <String, (List<Object?>, List<String>)>{};

  /// Each group entry's keys ([groupKeysOf]) with the keys version and set
  /// of the agent they were read under.
  final _groupKeysOf = <String, (int, Object?, KeyValue)>{};

  static List<String> _handles(List<Object?> list) => [
    for (final h in list)
      switch (h) {
        {'file': final String f} when f.isNotEmpty => f,
        final String f when f.isNotEmpty => f,
        _ => '',
      },
  ];

  /// Per agent whether it is an emitter, its `VFX Properties`, whether it
  /// is a particle affector and its `VFX Group Properties`, read again only
  /// when its keys may have changed: the frame's every agent is asked, and
  /// few are any (a key read per agent per frame was most of the step).
  final _kindsOf = <String, (int, Object?, (bool, Object?, bool, Object?))>{};

  (bool, Object?, bool, Object?) _kinds(SceneAgent a) {
    final v = a.keysVersion;
    if (v == null) return _read(a);
    final had = _kindsOf[a.name];
    if (had != null && had.$1 == v && identical(had.$2, a.keysSet)) {
      return had.$3;
    }
    final kinds = _read(a);
    _kindsOf[a.name] = (v, a.keysSet, kinds);
    return kinds;
  }

  static (bool, Object?, bool, Object?) _read(SceneAgent a) => (
    a.keys('Emitter - Enabled') != null,
    a.keys('VFX Properties'),
    a.keys('Affector - Type') != null,
    a.keys('VFX Group Properties'),
  );

  final _gone = KeptList<EmitterSlot>();

  /// This frame's particle groups by symbol, with their affectors.
  final _groups = <String, ParticleGroup>{};

  void _update(
    String name,
    SceneAgent a,
    KeyValue value,
    double dt, {
    bool hiddenWithAgent = false,
  }) {
    var slot = slots[name];
    final version = a.keysVersion;
    if (slot != null &&
        !(identical(slot.keysSet, a.keysSet) &&
            version != null &&
            version == slot.version)) {
      // The keys again while every key they read reads the same: a chore
      // that keys another value of the agent leaves them, and the draws
      // kept by them, as they were.
      if (version != null &&
          identical(slot.keysSet, a.keysSet) &&
          slot.emitter.keys.readsSame(value)) {
        slot.version = version;
      } else {
        final keys = EmitterKeys(value);
        if (keys.properties != slot.emitter.keys.properties ||
            keys.sprite != slot.emitter.keys.sprite) {
          slots.remove(name);
          slot = null;
        } else {
          slot
            ..emitter.keys = keys
            ..keysSet = a.keysSet
            ..version = version;
        }
      }
    }
    if (slot == null) {
      final keys = EmitterKeys(value);
      final props = keys.properties == null ? null : file(keys.properties!);
      final sp = keys.sprite == null ? null : sprite(keys.sprite!);
      final e = Emitter(
        keys,
        props?.curves,
        sp,
        // The exe's clock seed, fixed per emitter so frames repeat.
        clockSeed: int.parse(symbolOf(name).substring(8), radix: 16) | 1,
      );
      slot = slots[name] = EmitterSlot(name, e, a.keysSet, version);
      slot.bucket = buckets.putIfAbsent(
        keys.uniqueBucket ? name : _bucketKey(keys),
        () => Bucket(name, localSpace: keys.localSpace),
      );
    }
    slot.seen = _frame;
    final e = slot.emitter;
    e.group = switch (e.keys.particleGroup) {
      final g? => _groups[g],
      null => null,
    };
    // An entry of the agent's own VFX group draws only while the agent
    // shows, its own Use Agent Visibility notwithstanding; the groups it
    // owns keep theirs (formats/s2/particles.md "VFX groups").
    e.visible = a.visible || (!hiddenWithAgent && !e.keys.useAgentVisibility);
    e.agentVisible = a.visible;
    // The Particle spawn shapes' and SpawnVolParticleCount's source: the
    // bucket of `Spawn Volume Agent`'s emitter, else of the agent's own
    // (formats/s2/particles.md "Particle sources").
    final k = e.keys;
    e.source = k.shape == 5 || k.shape == 6 || k.maxFrom == 2
        ? slots[k.volumeAgent == null ? a.name : _agentNamed(k.volumeAgent!)]
              ?.bucket
              .particles
        : null;
    // The ToTarget shape's target, read during the update only (scratch).
    e.target = k.shape == 4 && k.targetAgent != null
        ? _placeOf(k.targetAgent!)
        : null;
    // In scratch: the update reads it only during the call (perf: a copy
    // and a matrix per emitter a frame).
    _world.storage.setAll(0, a.world);
    e.update(dt, _world);
  }

  /// The emitter agent a `Spawn Volume Agent` value names: by its symbol
  /// (16 hex digits) or its name; null: none of the frame's emitters.
  String? _agentNamed(String value) {
    // A name found stays while its emitter does (perf: a symbol per
    // emitter a frame).
    final had = _named[value];
    if (had != null && slots.containsKey(had)) return had;
    return _findNamed(value);
  }

  // alloc-cold: once per source name, while its emitter stays
  String? _findNamed(String value) {
    for (final name in slots.keys) {
      if (_names(name, value)) return _named[value] = name;
    }
    return null;
  }

  /// Whether agent [name] is the one [value] names (a name, any case, or
  /// its symbol).
  static bool _names(String name, String value) =>
      name.toLowerCase() == value.toLowerCase() || symbolOf(name) == value;

  // alloc: once, kept with the frame's particles
  final _named = <String, String>{};

  /// This frame's agents ([step]).
  // alloc: once, kept with the frame's particles
  List<SceneAgent> _agents = const [];

  /// The world place of the frame's agent a `Target Agent` value names (by
  /// symbol or name), into scratch; null: none shown.
  Vector3? _placeOf(String value) {
    // The agent found stays while it holds its place in the list (perf: a
    // symbol per agent a frame).
    final agents = _agents;
    var i = _shownIndex[value] ?? -1;
    if (i < 0 ||
        i >= agents.length ||
        !identical(agents[i].name, _shownName[value])) {
      i = _findShown(value);
    }
    if (i < 0) return null;
    final w = agents[i].world;
    return _target..setValues(w[12], w[13], w[14]);
  }

  // alloc-cold: once per target name, while its agent keeps its place
  int _findShown(String value) {
    final agents = _agents;
    for (var j = 0; j < agents.length; j++) {
      if (_names(agents[j].name, value)) {
        _shownName[value] = agents[j].name;
        return _shownIndex[value] = j;
      }
    }
    return -1;
  }

  // alloc: once, kept with the frame's particles
  final _shownIndex = <String, int>{};
  // alloc: once, kept with the frame's particles
  final _shownName = <String, String>{};
  static final _target = Vector3.zero();

  static final _world = Matrix4.zero();

  /// What a world-space bucket's key compares (formats/s2/particles.md
  /// "Buckets").
  static String _bucketKey(EmitterKeys k) => [
    k.sort,
    k.geometry,
    k.pivotX,
    k.pivotY,
    k.renderLayer,
    k.layerBias,
    k.alphaRef,
    k.alphaMode,
    k.properties,
    k.sprite,
    k.envLightGroup,
    k.maskTest,
    k.faceDirection,
    k.fog,
    k.smooth,
    k.lowResolution,
    k.softDepth,
    k.forceLinearDepthWrite,
    k.linearDepthAlphaScale,
    k.linearDepthAlphaBias,
    k.depthTest,
    k.twist,
    k.rotation3d,
    k.lighting,
    k.particleGroup,
  ].join('|');
}
