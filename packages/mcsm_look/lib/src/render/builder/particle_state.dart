import 'dart:collection';
import 'dart:convert';
import 'dart:typed_data';

import 'package:mcsm_chore/mcsm_chore.dart' show KeyMarks, PropKeys, symbolOf;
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

  /// Taken out of [FrameParticles.slots]: a kept reference to it is stale.
  bool removed = false;

  /// The marks of the agent's keys and the tick at which the emitter's keys
  /// last read the same ([KeyMarks]).
  KeyMarks? _marks;
  int _tick = 0;

  /// For each read of [_idsOf], the property key that it reads and the
  /// group key that can replace it (groupKeyOf), −1 for none.
  Object? _idsOf;
  // alloc: with the emitter's keys
  final _ids = <int>[];

  /// Takes the emitter's keys as read now on [a].
  void _held(SceneAgent a) {
    final m = _marks = a.keyMarks;
    _tick = m?.tick ?? 0;
  }
}

/// What the frame's particles keep with one agent of the source's list:
/// its kinds as read under its keys' version and set, the slot of its own
/// emitter, and the entries of its VFX groups.
final class _AgentParticles {
  _AgentParticles(this.agent);
  final SceneAgent agent;
  bool kindsRead = false;
  int kindsVersion = 0;
  Object? kindsSet;
  (bool, Object?, bool, Object?) kinds = (false, null, false, null);
  EmitterSlot? slot;

  /// The `VFX Properties` list that [own] was made from.
  Object? ownList;
  List<_GroupEntry> own = const [];

  /// The `VFX Group Properties` list that [nested] was made from.
  Object? nestedList;
  List<_NestedGroup> nested = const [];
}

/// A group the agent's group owns: its file, the name of its entries and
/// the entries of the `VFX Properties` list [list].
final class _NestedGroup {
  _NestedGroup(this.file, this.name);
  final String file, name;
  Object? list;
  List<_GroupEntry> entries = const [];
}

/// One entry of a VFX group's `VFX Properties`: its id and file, its keys
/// under the group as read under the agent's keys' version and set, and
/// its emitter's slot.
final class _GroupEntry {
  _GroupEntry(this.id, this.file);
  final String id, file;
  KeyValue? keys;
  int version = 0;
  Object? keysSet;
  EmitterSlot? slot;

  /// The marks of the agent's keys and the tick at which [keys] was made.
  KeyMarks? marks;
  int tick = 0;
}

/// The property keys of the VFX group keys that groupKeysOf and
/// nestedGroupKeys read of the agent.
final _groupKeyIds = [
  for (final k in [...groupOverrides, 'Enabled'])
    PropKeys.named('Emitters - $k'),
];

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

  /// The blocks that this frame's fills reserve from, null for none.
  VertexBlocks? get blocks => _blocks;

  /// The live particles of the frame's emitters and buckets.
  // alloc: once, kept with the frame's particles
  final store = ParticleStore();

  /// The vertex blocks that this frame's fills reserved ([vertexBlocks]).
  /// The next frame lets go of those that its plan did not take.
  // alloc: once, kept with the frame's particles
  final reserved = KeptList<Uint8List>();
  VertexBlocks? _blocks;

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
    final blocks = _blocks;
    if (blocks != null) {
      for (var i = 0; i < reserved.length; i++) {
        blocks.unreserve(reserved[i]);
      }
    }
    reserved.clear();
    _blocks = vertexBlocks;
    final dt = source.step;
    final group = source.propKeys('module_vfx_group.prop');
    _groups.clear();
    final agents = _agents = source.agents;
    final states = _statesOf(agents);
    for (var i = 0; i < agents.length; i++) {
      final a = agents[i];
      if (!_kinds(states[i]).$3) continue;
      final world = Matrix4.fromFloat32List(Float32List.fromList(a.world));
      for (final g in affectorGroups(a.keys)) {
        addAffector(_groups.putIfAbsent(g, ParticleGroup.new), a.keys, world);
      }
    }
    for (var i = 0; i < agents.length; i++) {
      final a = agents[i], st = states[i];
      final (emitter, list, _, nested) = _kinds(st);
      if (emitter) st.slot = _update(a.name, a, a.keys, dt, kept: st.slot);
      if (group == null) continue;
      if (list is List) {
        if (!identical(st.ownList, list)) {
          st
            ..ownList = list
            ..own = _entriesOf(a.name, list);
        }
        _groupEntries(source, a, st.own, a.keys, group, dt, own: true);
      }
      // `VFX Group Properties`: groups the agent's group owns, each with its
      // own entries, the owner's set keys (its Trigger Enable among them)
      // pushed onto theirs.
      if (nested is! List) continue;
      if (!identical(st.nestedList, nested)) {
        st
          ..nestedList = nested
          ..nested = _nestedOf(a.name, nested);
      }
      for (final g in st.nested) {
        final inner = source.propKeys(g.file);
        if (inner == null) continue;
        final list = inner('VFX Properties');
        if (list is! List) continue;
        if (!identical(g.list, list)) {
          g
            ..list = list
            ..entries = _entriesOf(g.name, list);
        }
        _groupEntries(
          source,
          a,
          g.entries,
          nestedGroupKeys(inner, a.keys, group),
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
      s.removed = true;
      s.bucket.remove(s.emitter);
      store.despawn(s.emitter.id);
    }
    for (final s in slots.values) {
      s.bucket.add(s.emitter);
    }
    buckets.removeWhere(_dropEmpty);
    store.simulate(dt);
  }

  /// Lets [b] go when it holds no emitter.
  static bool _dropEmpty(Object _, Bucket b) {
    if (b.emitters.isNotEmpty) return false;
    b.dispose();
    return true;
  }

  /// Each agent's kept state, by its place in [agents]: last frame's states
  /// again while they hold the same agents in the same order, else found
  /// by agent.
  List<_AgentParticles> _statesOf(List<SceneAgent> agents) {
    final kept = _states;
    var same = kept.length == agents.length;
    for (var i = 0; same && i < kept.length; i++) {
      same = identical(kept[i].agent, agents[i]);
    }
    if (same) return kept;
    return _newStates(agents);
  }

  // alloc-cold: a new list of the frame's agents
  List<_AgentParticles> _newStates(List<SceneAgent> agents) {
    final had = HashMap<SceneAgent, _AgentParticles>.identity();
    for (final st in _states) {
      had[st.agent] = st;
    }
    return _states = [for (final a in agents) had[a] ?? _AgentParticles(a)];
  }

  List<_AgentParticles> _states = const [];

  /// The emitters of a VFX group's `VFX Properties` [entries] on agent
  /// [a], under the group's keys [keys] (formats/s2/particles.md "VFX
  /// groups"); [own]: the agent's own group's, not a group it owns.
  void _groupEntries(
    FrameSource source,
    SceneAgent a,
    List<_GroupEntry> entries,
    KeyValue keys,
    KeyValue defaults,
    double dt, {
    required bool own,
  }) {
    for (var i = 0; i < entries.length; i++) {
      final e = entries[i];
      // The entry's keys under the group read again only when the agent's
      // keys may have changed: the entry and the module defaults are the
      // slice's props, and the group's keys are the agent's (or, nested,
      // made from them); reading every override key per entry and frame
      // was much of the step.
      final v = a.keysVersion;
      var groupKeys = e.keys;
      if (v == null ||
          groupKeys == null ||
          e.version != v ||
          !identical(e.keysSet, a.keysSet)) {
        if (v != null &&
            groupKeys != null &&
            identical(e.keysSet, a.keysSet) &&
            _groupKeysHold(e, a)) {
          e.version = v;
        } else {
          final entry = source.propKeys(e.file);
          if (entry == null) continue;
          groupKeys = groupKeysOf(entry, keys, defaults);
          if (v != null) {
            final m = a.keyMarks;
            e
              ..keys = groupKeys
              ..version = v
              ..keysSet = a.keysSet
              ..marks = m
              ..tick = m?.tick ?? 0;
          }
        }
      }
      e.slot = _update(
        e.id,
        a,
        groupKeys,
        dt,
        hiddenWithAgent: own,
        kept: e.slot,
      );
    }
  }

  // alloc-cold: a group's list made again
  /// [name]'s entries of [list], each with its id and file.
  static List<_GroupEntry> _entriesOf(String name, List<Object?> list) => [
    for (final (i, file) in _handles(list).indexed)
      _GroupEntry('$name#$i/$file', file),
  ];

  // alloc-cold: an agent's owned groups made again
  /// The groups that agent [name]'s `VFX Group Properties` [list] holds.
  static List<_NestedGroup> _nestedOf(String name, List<Object?> list) => [
    for (final (i, file) in _handles(list).indexed)
      _NestedGroup(file, '$name#g$i/$file'),
  ];

  static List<String> _handles(List<Object?> list) => [
    for (final h in list)
      switch (h) {
        {'file': final String f} when f.isNotEmpty => f,
        final String f when f.isNotEmpty => f,
        _ => '',
      },
  ];

  /// Whether the agent is an emitter, its `VFX Properties`, whether it is a
  /// particle affector and its `VFX Group Properties`, read again only
  /// when its keys may have changed: the frame's every agent is asked, and
  /// few are any (a key read per agent per frame was most of the step).
  (bool, Object?, bool, Object?) _kinds(_AgentParticles st) {
    final a = st.agent;
    final v = a.keysVersion;
    if (v == null) return _read(a);
    if (st.kindsRead &&
        st.kindsVersion == v &&
        identical(st.kindsSet, a.keysSet)) {
      return st.kinds;
    }
    st
      ..kindsRead = true
      ..kindsVersion = v
      ..kindsSet = a.keysSet
      ..kinds = _read(a);
    return st.kinds;
  }

  static (bool, Object?, bool, Object?) _read(SceneAgent a) => (
    a.keys('Emitter - Enabled') != null,
    a.keys('VFX Properties'),
    a.keys('Affector - Type') != null,
    a.keys('VFX Group Properties'),
  );

  final _gone = KeptList<EmitterSlot>();

  /// Whether [slot]'s emitter keys read the same through [value] on [a].
  /// With the marks of [a]'s keys, a read whose key and group key are not
  /// marked after the slot's tick is not read again.
  bool _readsSame(EmitterSlot slot, SceneAgent a, KeyValue value) {
    final keys = slot.emitter.keys;
    final m = a.keyMarks;
    if (m == null || !identical(m, slot._marks)) {
      if (!keys.readsSame(value)) return false;
      slot._held(a);
      return true;
    }
    final names = keys.readKeys, ids = slot._ids;
    if (!identical(slot._idsOf, keys)) {
      slot._idsOf = keys;
      ids.clear();
    }
    for (var i = ids.length ~/ 2; i < names.length; i++) {
      ids
        ..add(PropKeys.named(names[i]))
        ..add(switch (groupKeyOf(names[i])) {
          final g? => PropKeys.named(g),
          null => -1,
        });
    }
    var unchanged = _unchanged;
    if (unchanged.length < names.length) {
      // alloc: an emitter that reads more keys than any before
      unchanged = _unchanged = Uint8List(names.length * 2);
    }
    final tick = slot._tick;
    for (var i = 0; i < names.length; i++) {
      final g = ids[2 * i + 1];
      unchanged[i] =
          m.markOf(ids[2 * i]) <= tick && (g < 0 || m.markOf(g) <= tick)
          ? 1
          : 0;
    }
    if (!keys.readsSameExcept(value, unchanged)) return false;
    slot._tick = m.tick;
    return true;
  }

  // alloc: with the frame's particles
  var _unchanged = Uint8List(256);

  /// Whether no VFX group key of [a] that [e]'s keys read changed since
  /// they were made. The entry's file and the module defaults are the
  /// slice's props.
  static bool _groupKeysHold(_GroupEntry e, SceneAgent a) {
    final m = a.keyMarks;
    if (m == null || !identical(m, e.marks)) return false;
    final tick = e.tick;
    for (var i = 0; i < _groupKeyIds.length; i++) {
      if (m.markOf(_groupKeyIds[i]) > tick) return false;
    }
    e.tick = m.tick;
    return true;
  }

  /// This frame's particle groups by symbol, with their affectors.
  final _groups = <String, ParticleGroup>{};

  /// Updates emitter [name] of agent [a] under [value]; its slot, which
  /// [kept] is while it stays in [slots].
  EmitterSlot _update(
    String name,
    SceneAgent a,
    KeyValue value,
    double dt, {
    bool hiddenWithAgent = false,
    EmitterSlot? kept,
  }) {
    var slot = kept != null && !kept.removed ? kept : slots[name];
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
          _readsSame(slot, a, value)) {
        slot.version = version;
      } else {
        final keys = EmitterKeys(value);
        if (keys.properties != slot.emitter.keys.properties ||
            keys.sprite != slot.emitter.keys.sprite) {
          slots.remove(name)?.removed = true;
          slot = null;
        } else {
          slot
            ..emitter.keys = keys
            ..keysSet = a.keysSet
            ..version = version
            .._held(a);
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
        store: store,
      );
      slot = slots[name] = EmitterSlot(name, e, a.keysSet, version).._held(a);
      slot.bucket = buckets.putIfAbsent(
        keys.uniqueBucket ? name : _bucketKey(keys),
        () => Bucket(store, name, localSpace: keys.localSpace),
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
        : null;
    // The ToTarget shape's target, read during the update only (scratch).
    e.target = k.shape == 4 && k.targetAgent != null
        ? _placeOf(k.targetAgent!)
        : null;
    // In scratch: the update reads it only during the call (perf: a copy
    // and a matrix per emitter a frame).
    _world.storage.setAll(0, a.world);
    e.update(dt, _world);
    return slot;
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
