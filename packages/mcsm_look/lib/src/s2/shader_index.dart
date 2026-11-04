import 'dart:convert';
import 'dart:io';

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
  final int parameter, slot, rows;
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
    this.register,
  );
  final int location, index, register;
  final String semantic, type;
  String get name => 'vsi$register';
}

/// One translated shader and where its bundle entry is.
class S2Shader {
  S2Shader(this.json, this.build)
    : stage = json['stage'] as String,
      blocks = [
        for (final b in (json['blocks'] as List? ?? const []).cast<Map>())
          S2Block(
            b['name'] as String,
            b['parameter'] as int,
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

  /// Storage resources by name → `buffer` or the image type (`image2D`,
  /// `image2DArray`, `uimage3D`, `imageBuffer`, …).
  late final Map<String, String> storage = {
    for (final MapEntry(:key, :value)
        in ((json['storage'] as Map?) ?? const {}).entries)
      key as String: value as String,
  };

  /// The bundle entry (`g<hash>`) and shard, when it bundled.
  String? get entry =>
      build?['state'] == 'bundled' ? build!['entry'] as String : null;
  int? get shard =>
      build?['state'] == 'bundled' ? build!['shard'] as int : null;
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
    final f = File('$sliceDir/shaders/programs.json');
    if (!f.existsSync()) return null;
    final j = jsonDecode(f.readAsStringSync()) as Map<String, Object?>;
    final bf = File('$sliceDir/shaders/build.json');
    final build = bf.existsSync()
        ? ((jsonDecode(bf.readAsStringSync()) as Map)['shaders'] as Map)
              .cast<String, Map<String, Object?>>()
        : const <String, Map<String, Object?>>{};
    final shaders = {
      for (final MapEntry(key: id, value: s)
          in (j['shaders'] as Map).cast<String, Map<String, Object?>>().entries)
        id: S2Shader(s, build[id]),
    };
    final programs = <S2ProgramKey, S2Program>{};
    for (final p in (j['programs'] as List).cast<Map<String, Object?>>()) {
      final key = S2ProgramKey(
        p['effect'] as int,
        int.parse(p['static'] as String, radix: 16),
        int.parse(p['dynamic'] as String, radix: 16),
        p['crc'] as String,
        p['quality'] as int,
      );
      programs[key] = S2Program(
        key,
        [
          for (final pass in (p['passes'] as List).cast<Map<String, Object?>>())
            S2ProgramPass(
              pass['vertex'] as String?,
              pass['pixel'] as String?,
              pass['compute'] as String?,
              (pass['state'] as List).cast<int>(),
            ),
        ],
        [
          for (final s in (p['samplers'] as List? ?? const []))
            (s as List).cast<int>(),
        ],
        effectName: p['effectName'] as String? ?? '',
        features: (p['features'] as List? ?? const []).cast<String>(),
      );
    }
    final tables = j['tables'] as Map<String, Object?>;
    final members = <int, Map<String, ({int type, int count, int offset})>>{};
    for (final m in (tables['members'] as List).cast<Map<String, Object?>>()) {
      (members[m['buffer'] as int] ??= {})[m['name'] as String] = (
        type: m['type'] as int,
        count: (m['count'] ?? 1) as int,
        offset: m['offset'] as int,
      );
    }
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
