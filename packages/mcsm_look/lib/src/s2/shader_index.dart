import 'dart:collection';
import 'dart:io';

import 'buffer_members.dart';
import 'exe_tables_s2.g.dart';
import 'program_samplers_s2.dart';
import 'shader_source.dart';

/// A program's key as Minecraft2.exe files it: effect, static and dynamic
/// feature bits, material CRC and quality (formats/s2/shaders.md "How a
/// material picks its programs").
class S2ProgramKey {
  const S2ProgramKey(
    this.effect,
    this.staticBits,
    this.dynamicBits,
    this.crc,
    this.quality,
  );
  final int effect, staticBits, dynamicBits;

  /// The material CRC as 16 hex digits (engine programs: 0).
  final String crc;
  final int quality;

  @override
  bool operator ==(Object other) =>
      other is S2ProgramKey &&
      other.effect == effect &&
      other.staticBits == staticBits &&
      other.dynamicBits == dynamicBits &&
      other.crc == crc &&
      other.quality == quality;

  @override
  int get hashCode =>
      Object.hash(effect, staticBits, dynamicBits, crc, quality);

  @override
  String toString() =>
      'S2ProgramKey($effect, ${staticBits.toRadixString(16)}, '
      '${dynamicBits.toRadixString(16)}, $crc, q$quality)';
}

/// One pass of a program: its shader ids (`<pack>_<index>`) and state words.
class S2ProgramPass {
  S2ProgramPass(this.vertex, this.pixel, this.compute, this.state);
  final String? vertex, pixel, compute;
  final List<int> state;
}

class S2Program {
  S2Program(
    this.key,
    this.passes,
    this.samplers, {
    this.effectName = '',
    this.features = const [],
  });
  final S2ProgramKey key;
  final List<S2ProgramPass> passes;

  /// The effect's name (`FX_PostColor`, `Mesh`, …) and the names of the
  /// feature bits its key sets.
  final String effectName;
  final List<String> features;

  /// The program's raw sampler records (`u32[3]` each).
  final List<List<int>> samplers;
}

/// A constant buffer a shader declares: its uniform block name (the exe's
/// parameter name), parameter id, `cb#` register and size in 16-byte rows.
class S2Block {
  S2Block(this.name, this.parameter, this.slot, this.rows);
  final String name;

  /// The exe's parameter id; null for a block of the renderer's own shaders
  /// (the slice's stencil copy).
  final int? parameter;
  final int slot, rows;
}

/// A texture object (or texel buffer) a shader declares.
class S2TextureSlot {
  S2TextureSlot(this.name, this.type, this.parameter, this.slot);
  final String name, type;
  final int? parameter;
  final int slot;
}

/// A vertex input: GLSL location, semantic name and index.
class S2Attribute {
  S2Attribute(
    this.location,
    this.semantic,
    this.index,
    this.type,
    this.register, {
    String? glslName,
  }) : name = glslName ?? 'vsi$register';
  final int location, index, register;
  final String semantic, type;

  /// Its GLSL name: `vsi<register>`, or with its semantic in a native shader.
  final String name;
}

/// One translated shader and where its bundle entry is.
class S2Shader {
  S2Shader(this.json, this.build)
    : stage = json['stage'] as String,
      blocks = [
        for (final b in (json['blocks'] as List? ?? const []).cast<Map>())
          // A block compiled out has no binding to fill.
          if ((build?['bound'] as List?)?.contains(b['name']) ?? true)
            S2Block(
              b['name'] as String,
              b['parameter'] as int?,
              b['slot'] as int,
              b['rows'] as int,
            ),
      ],
      textures = [
        for (final t in (json['textures'] as List? ?? const []).cast<Map>())
          S2TextureSlot(
            t['name'] as String,
            t['type'] as String,
            t['parameter'] as int?,
            t['slot'] as int,
          ),
      ],
      samplers = [
        for (final s in (json['samplers'] as List? ?? const []).cast<Map>())
          (s['slot'] as int, s['comparison'] as bool),
      ],
      attributes = [
        for (final a in (json['attributes'] as List? ?? const []).cast<Map>())
          S2Attribute(
            a['location'] as int,
            a['semantic'] as String,
            a['index'] as int,
            a['type'] as String,
            a['register'] as int,
            glslName: a['name'] as String?,
          ),
      ];
  final Map<String, Object?> json;
  final Map<String, Object?>? build;
  final String stage;
  final List<S2Block> blocks;
  final List<S2TextureSlot> textures;

  /// (`s#` register, comparison) per sampler object.
  final List<(int, bool)> samplers;
  final List<S2Attribute> attributes;

  /// A vertex stage that clamps depth per vertex and leaves the per-pixel
  /// clamp to the slice's depth-clamp pixel shader (Direct3D's depth clamp,
  /// the key light's cascades).
  bool get depthClamp => json['depthClamp'] == true;

  /// Storage resources by name → `buffer` or the image type (`image2D`,
  /// `image2DArray`, `uimage3D`, `imageBuffer`, …).
  late final Map<String, String> storage = {
    for (final MapEntry(:key, :value)
        in ((json['storage'] as Map?) ?? const {}).entries)
      key as String: value as String,
  };

  /// The storage buffers it only reads (`readonly buffer`).
  late final Set<String> readonlyStorage = {
    for (final n in (json['readonly'] as List?) ?? const []) n as String,
  };

  /// The bundle entry (`g<hash>`) and shard, when it bundled.
  String? get entry =>
      build?['state'] == 'bundled' ? build!['entry'] as String : null;
  String? get shard =>
      build?['state'] == 'bundled' ? build!['shard'] as String : null;
}

/// An S2 slice's `shaders/` (formats/port/slice.md "shaders/"): every
/// program keyed as the exe keys it, every shader's interface and bundle
/// entry, and the exe's member tables.
class S2ShaderIndex {
  S2ShaderIndex._(this.dir, this.programs, this.shaders, this.members);

  final String dir;
  final Map<S2ProgramKey, S2Program> programs;
  final Map<String, S2Shader> shaders;

  /// The exe's constant-buffer members by buffer (parameter id) and name:
  /// (value type, array count, scalar offset).
  final Map<int, Map<String, ({int type, int count, int offset})>> members;

  static S2ShaderIndex? load(String sliceDir) {
    final tree = Directory('$sliceDir/shaders/programs');
    if (!tree.existsSync()) return null;
    // `programs/<effect>/<shard>/<file>`: a shader's id is `<effect>/<file>`,
    // its bundle `<effect>.<shard>`; a program's key and passes are in the
    // file names (`<crc>.q<quality>.s<static>.d<dynamic>.p<pass>.<stage>`).
    final build = <String, Map<String, Object?>>{};
    final passes = <S2ProgramKey, Map<int, Map<String, String>>>{};
    final name = RegExp(
      r'^([0-9a-f]{16})\.q(\d+)\.s([0-9a-f]+)\.d([0-9a-f]+)\.p(\d+)\.(\w+)$',
    );
    for (final f in tree.listSync(recursive: true).whereType<File>()) {
      final parts = f.path.substring(tree.path.length + 1).split('/');
      if (parts.length != 3 || parts[1] == 'bodies') continue;
      final [effect, shard, file] = parts;
      final id = '$effect/$file';
      build[id] = {
        'state': 'bundled',
        'entry': id,
        'shard': '$effect.$shard',
        'source': 'programs/$effect/$shard/$file',
      };
      final m = name.firstMatch(file);
      final effectId = s2EffectFolderId(effect);
      if (m == null || effectId == null) continue;
      final key = S2ProgramKey(
        effectId,
        int.parse(m[3]!, radix: 16),
        int.parse(m[4]!, radix: 16),
        m[1]!,
        int.parse(m[2]!),
      );
      final stage = switch (m[6]) {
        'vert' => 'vertex',
        'comp' => 'compute',
        'geom' => 'geometry',
        _ => 'pixel',
      };
      ((passes[key] ??= {})[int.parse(m[5]!)] ??= {})[stage] = id;
    }
    final shaders = _SourceShaders('$sliceDir/shaders', build);
    final programs = <S2ProgramKey, S2Program>{};
    for (final MapEntry(:key, :value) in passes.entries) {
      final effect = s2EffectNames[key.effect] ?? 'e${key.effect}';
      final features = [
        for (var b = 0; b < 52; b++)
          if (key.staticBits >> b & 1 != 0) s2FeatureDefines[b] ?? 'F$b',
        for (var b = 0; b < 31; b++)
          if (key.dynamicBits >> b & 1 != 0)
            s2FeatureDefines[52 + b] ?? 'F${52 + b}',
      ];
      programs[key] = S2Program(
        key,
        [
          for (final i in value.keys.toList()..sort())
            S2ProgramPass(
              value[i]!['vertex'],
              value[i]!['pixel'],
              value[i]!['compute'],
              const [],
            ),
        ],
        s2ProgramSamplers(effect, features),
        effectName: effect,
        features: features,
      );
    }
    final members = s2BufferMembers(
      File('$sliceDir/shaders/buffers.glsl').readAsStringSync(),
    );
    return S2ShaderIndex._('$sliceDir/shaders', programs, shaders, members);
  }

  /// The engine program of effect [name] (no material) with exactly the
  /// [features] named, as the exe's engine passes ask for theirs by
  /// effect and feature bits (formats/s2/shaders.md).
  S2Program engine(
    String name, [
    Iterable<String> features = const [],
    int quality = 0,
  ]) {
    // Asked for by every engine pass a frame: each answer is kept by the
    // names as asked (the programs never change).
    final key = (name, quality, features.join('\u0000'));
    final had = _engineFound[key];
    if (had != null) return had;
    return _engineFound[key] = _engineOf(name, features, quality);
  }

  final _engineFound = <(String, int, String), S2Program>{};

  S2Program _engineOf(String name, Iterable<String> features, int quality) {
    final want = features.toSet();
    final found =
        (_engine[name] ??= [
          for (final p in programs.values)
            if (p.effectName == name && p.key.crc == _noMaterial) p,
        ]).where(
          (p) =>
              p.key.quality == quality &&
              p.features.length == want.length &&
              p.features.every(want.contains),
        );
    if (found.isEmpty) {
      throw StateError('no $name program with $want in $dir');
    }
    return found.first;
  }

  final _engine = <String, List<S2Program>>{};
  static const _noMaterial = '0000000000000000';

  /// The programs of [effect] and material [crc] (all features), for a
  /// draw's choice.
  Iterable<S2Program> of(int effect, String crc) =>
      programs.values.where((p) => p.key.effect == effect && p.key.crc == crc);
}

/// Shaders by id, each record read from its kept source on first use
/// (s2ShaderRecordFromSource); `build.json` says which source.
class _SourceShaders extends MapBase<String, S2Shader> {
  _SourceShaders(this._dir, this._build);
  final String _dir;
  final Map<String, Map<String, Object?>> _build;
  final _read = <String, S2Shader?>{};

  // The runner asks for a shader several times a draw: a read one is
  // found without a closure made per call.
  @override
  S2Shader? operator [](Object? id) {
    final had = _read[id];
    if (had != null || _read.containsKey(id)) return had;
    return _read['$id'] = _load(id);
  }

  S2Shader? _load(Object? id) {
    final b = _build[id];
    final source = b?['source'] as String?;
    if (b == null || source == null) return null;
    final stage = switch (source.split('.').last) {
      'vert' => 'vertex',
      'comp' => 'compute',
      'geom' => 'geometry',
      _ => 'pixel',
    };
    final text = File('$_dir/$source').readAsStringSync();
    return S2Shader(s2ShaderRecordFromSource(text, stage), b);
  }

  @override
  Iterable<String> get keys =>
      _build.keys.where((k) => _build[k]?['source'] != null);

  // MapBase's walks [keys]: tens of thousands of shaders, for each draw the
  // runner records (its depth-only pixel stage asks per draw).
  @override
  bool containsKey(Object? key) => _build[key]?['source'] != null;

  @override
  void operator []=(String key, S2Shader value) =>
      throw UnsupportedError('read only');

  @override
  void clear() => throw UnsupportedError('read only');

  @override
  S2Shader? remove(Object? key) => throw UnsupportedError('read only');
}

/// The folder a program of [effect] goes in: the effect's name, with its id
/// when other effects share the name; `e<id>` for an unnamed one.
String s2EffectFolder(int effect) {
  final name = s2EffectNames[effect];
  if (name == null) return 'e$effect';
  final shared = s2EffectNames.values.where((n) => n == name).length > 1;
  return shared ? '$name.$effect' : name;
}

/// The effect id of a program folder ([s2EffectFolder]).
int? s2EffectFolderId(String folder) {
  final dot = folder.lastIndexOf('.');
  if (dot > 0) return int.tryParse(folder.substring(dot + 1));
  if (folder.startsWith('e')) {
    final id = int.tryParse(folder.substring(1));
    if (id != null) return id;
  }
  for (final MapEntry(:key, :value) in s2EffectNames.entries) {
    if (value == folder) return key;
  }
  return null;
}
