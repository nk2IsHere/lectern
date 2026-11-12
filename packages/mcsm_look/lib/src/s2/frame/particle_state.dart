import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:mcsm_chore/mcsm_chore.dart' show symbolOf;
import 'package:mcsm_particles/mcsm_particles.dart';
import 'package:vector_math/vector_math.dart';

import '../constant_block.dart';
import '../frame_plan.dart';
import 'frame_source.dart';

/// A `.particle` file as the frame draws it: its baked curves (for the
/// animation count) and its property maps rebuilt from them, each texel
/// the float as the shipped map stores it (round(f · 255) in an
/// R8G8B8A8_UNORM map, the half in an RGBA16F one; formats/s2/particles.md
/// "`.particle`"), one texture object per file.
class S2ParticleFile {
  S2ParticleFile(this.curves, this.maps);
  final ParticleCurves curves;

  /// Position, orientation and colour maps, then the Rotation 3D map when
  /// the file has four (its texels all (0, 0, 0, 1)).
  final List<S2ConstantTexture> maps;

  static S2ParticleFile? load(String slice, String file) {
    final f = File('$slice/particles/$file.json');
    if (!f.existsSync()) return null;
    final j = jsonDecode(f.readAsStringSync()) as Map<String, Object?>;
    final curves = ParticleCurves.fromJson(j);
    // A slice cut before the maps were listed: three 8-bit maps.
    final formats = [for (final m in (j['maps'] as List? ?? const [])) '$m'];
    final fmts = formats.isEmpty
        ? const ['R8G8B8A8_UNORM', 'R8G8B8A8_UNORM', 'R8G8B8A8_UNORM']
        : formats;
    final rows = curves.animations.length;
    final maps = <S2ConstantTexture>[];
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
        S2ConstantTexture(
          fmts[i],
          bytes.buffer.asUint8List(),
          width: 1024,
          height: rows == 0 ? 1 : rows,
        ),
      );
    }
    return S2ParticleFile(curves, maps);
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
class S2EmitterSlot {
  S2EmitterSlot(this.name, this.emitter, this.keysSet, this.version);
  final String name;
  final S2Emitter emitter;
  Object? keysSet;
  int? version;
  int seen = 0;
  late S2Bucket bucket;
}

/// The frame's particle emitters and buckets, kept from frame to frame in
/// the builder's memory: each emitter agent (module_particleemitter) and
/// each entry of a VFX group's `VFX Properties`, updated once a frame in
/// the source's agent order, then every bucket simulated (Minecraft2.exe's
/// render-step order: the scene particle manager's updates, then the
/// buckets' jobs; formats/s2/particles.md "The emitter update").
class S2Particles {
  S2Particles(this.slice);
  final String slice;

  final slots = <String, S2EmitterSlot>{};

  /// Buckets by key, in the order they were made.
  final buckets = <Object, S2Bucket>{};
  int _frame = 0;

  final _files = <String, S2ParticleFile?>{};
  final _sprites = <String, SpriteDef?>{};

  S2ParticleFile? file(String name) =>
      _files.putIfAbsent(name, () => S2ParticleFile.load(slice, name));

  SpriteDef? sprite(String name) => _sprites.putIfAbsent(name, () {
    final f = File('$slice/json/sprite/$name.json');
    if (!f.existsSync()) return null;
    return SpriteDef.fromJson(
      jsonDecode(f.readAsStringSync()) as Map<String, Object?>,
    );
  });

  /// One frame of [step] seconds over [source]'s agents.
  void step(S2FrameSource source) {
    _frame++;
    final dt = source.step;
    final group = source.propKeys('module_vfx_group.prop');
    _groups.clear();
    for (final a in source.agents) {
      if (!_kinds(a).$3) continue;
      final world = Matrix4.fromFloat32List(Float32List.fromList(a.world));
      for (final g in s2AffectorGroups(a.keys)) {
        s2AddAffector(
          _groups.putIfAbsent(g, S2ParticleGroup.new),
          a.keys,
          world,
        );
      }
    }
    for (final a in source.agents) {
      final (emitter, list, _, nested) = _kinds(a);
      if (emitter) _update(a.name, a, a.keys, dt);
      if (group == null) continue;
      _groupEntries(source, a, a.name, list, a.keys, group, dt);
      // `VFX Group Properties`: groups the agent's group owns, each with its
      // own entries, the owner's set keys (its Trigger Enable among them)
      // pushed onto theirs.
      if (nested is! List) continue;
      for (final (i, file) in _handles(nested).indexed) {
        final inner = source.propKeys(file);
        if (inner == null) continue;
        final keys = s2NestedGroupKeys(inner, a.keys, group);
        final name = '${a.name}#g$i/$file';
        _groupEntries(
          source,
          a,
          name,
          inner('VFX Properties'),
          keys,
          group,
          dt,
        );
      }
    }
    // Emitters whose agent left the frame's scenes go with their particles.
    final gone = [
      for (final s in slots.values)
        if (s.seen != _frame) s,
    ];
    for (final s in gone) {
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
  /// under the group's keys [keys] (formats/s2/particles.md "VFX groups").
  void _groupEntries(
    S2FrameSource source,
    S2SceneAgent a,
    String name,
    Object? list,
    S2KeyValue keys,
    S2KeyValue defaults,
    double dt,
  ) {
    if (list is! List) return;
    for (final (i, file) in _handles(list).indexed) {
      final id = '$name#$i/$file';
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
        _update(id, a, had.$3, dt);
        continue;
      }
      final entry = source.propKeys(file);
      if (entry == null) continue;
      final groupKeys = s2GroupKeys(entry, keys, defaults);
      if (v != null) _groupKeysOf[id] = (v, a.keysSet, groupKeys);
      _update(id, a, groupKeys, dt);
    }
  }

  /// Each group entry's keys ([s2GroupKeys]) with the keys version and set
  /// of the agent they were read under.
  final _groupKeysOf = <String, (int, Object?, S2KeyValue)>{};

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

  (bool, Object?, bool, Object?) _kinds(S2SceneAgent a) {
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

  static (bool, Object?, bool, Object?) _read(S2SceneAgent a) => (
    a.keys('Emitter - Enabled') != null,
    a.keys('VFX Properties'),
    a.keys('Affector - Type') != null,
    a.keys('VFX Group Properties'),
  );

  /// This frame's particle groups by symbol, with their affectors.
  final _groups = <String, S2ParticleGroup>{};

  void _update(String name, S2SceneAgent a, S2KeyValue value, double dt) {
    var slot = slots[name];
    final version = a.keysVersion;
    if (slot != null &&
        !(identical(slot.keysSet, a.keysSet) &&
            version != null &&
            version == slot.version)) {
      final keys = S2EmitterKeys(value);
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
    if (slot == null) {
      final keys = S2EmitterKeys(value);
      final props = keys.properties == null ? null : file(keys.properties!);
      final sp = keys.sprite == null ? null : sprite(keys.sprite!);
      final e = S2Emitter(
        keys,
        props?.curves,
        sp,
        // The exe's clock seed, fixed per emitter so frames repeat.
        clockSeed: int.parse(symbolOf(name).substring(8), radix: 16) | 1,
      );
      slot = slots[name] = S2EmitterSlot(name, e, a.keysSet, version);
      slot.bucket = buckets.putIfAbsent(
        keys.uniqueBucket ? name : _bucketKey(keys),
        () => S2Bucket(name, localSpace: keys.localSpace),
      );
    }
    slot.seen = _frame;
    final e = slot.emitter;
    e.group = switch (e.keys.particleGroup) {
      final g? => _groups[g],
      null => null,
    };
    e.visible = a.visible || !e.keys.useAgentVisibility;
    e.agentVisible = a.visible;
    e.update(dt, Matrix4.fromFloat32List(Float32List.fromList(a.world)));
  }

  /// What a world-space bucket's key compares (formats/s2/particles.md
  /// "Buckets").
  static String _bucketKey(S2EmitterKeys k) => [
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
