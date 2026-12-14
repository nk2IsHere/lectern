import 'dart:collection';
import 'dart:convert';

import 'package:prismarine_frame/prismarine_frame.dart'
    show FileSource, ShaderRecord;

import 'buffers/buffer_members.dart';
import 'materials/program_samplers.dart';
import 'overlay_source.dart';
import 'shader_source.dart';
import 'tables/exe_tables.g.dart';

/// A program's key as Minecraft2.exe files it: effect, static and dynamic
/// feature bits, material CRC and quality (formats/s2/shaders.md "How a
/// material picks its programs").
class ProgramKey {
  const ProgramKey(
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
      other is ProgramKey &&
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
      'ProgramKey($effect, ${staticBits.toRadixString(16)}, '
      '${dynamicBits.toRadixString(16)}, $crc, q$quality)';
}

/// One pass of a program: its shader ids (`<pack>_<index>`) and state words.
class ProgramPass {
  ProgramPass(this.vertex, this.pixel, this.compute, this.state);
  final String? vertex, pixel, compute;
  final List<int> state;
}

class Program {
  Program(
    this.key,
    this.passes,
    this.samplers, {
    this.effectName = '',
    this.features = const [],
  });
  final ProgramKey key;
  final List<ProgramPass> passes;

  /// The effect's name (`FX_PostColor`, `Mesh`, …) and the names of the
  /// feature bits its key sets.
  final String effectName;
  final List<String> features;

  /// The program's raw sampler records (`u32[3]` each).
  final List<List<int>> samplers;
}

/// An S2 slice's `shaders/` (formats/port/slice.md "shaders/"): every
/// program keyed as the exe keys it, every shader's interface and bundle
/// entry, and the exe's member tables.
class ShaderIndex {
  ShaderIndex._(this.files, this.programs, this.shaders, this.members);

  /// The `shaders/` folder.
  final FileSource files;

  /// The path that `shaders/` has on disk or would have in its overlay's
  /// folder.
  String get dir => files.label;
  final Map<ProgramKey, Program> programs;
  final Map<String, ShaderRecord> shaders;

  /// The exe's constant-buffer members by buffer (parameter id) and name:
  /// (value type, array count, scalar offset).
  final Map<int, Map<String, ({int type, int count, int offset})>> members;

  /// An index of [files] without programs, for a slice whose programs are
  /// all the app's.
  static ShaderIndex empty(FileSource files) =>
      ShaderIndex._(files, const {}, _SourceShaders(files, const {}), const {});

  /// The index of `<sliceDir>/shaders` in the overlay folder [sliceDir]
  /// of either form, or null when it has no programs.
  static ShaderIndex? load(String sliceDir) =>
      loadFrom(OverlaySource(sliceDir));

  /// The index of the folder `shaders` of [content], or null when it has no
  /// programs.
  static ShaderIndex? loadFrom(FileSource content) {
    final shaderFiles = content.at('shaders');
    if (!shaderFiles.folders('').contains('programs')) {
      return shaderFiles.exists(shaderKeysFile) ? _keysOnly(shaderFiles) : null;
    }
    // `programs/<effect>/<shard>/<file>`: a shader's id is `<effect>/<file>`,
    // its bundle `<effect>.<shard>`; a program's key and passes are in the
    // file names (`<crc>.q<quality>.s<static>.d<dynamic>.p<pass>.<stage>`).
    final build = <String, Map<String, Object?>>{};
    final passes = <ProgramKey, Map<int, Map<String, String>>>{};
    final name = RegExp(
      r'^([0-9a-f]{16})\.q(\d+)\.s([0-9a-f]+)\.d([0-9a-f]+)\.p(\d+)\.(\w+)$',
    );
    for (final f in shaderFiles.files('programs')) {
      // Either separator: Windows lists with backslashes.
      final parts = f.split(_separator);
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
      final effectId = effectFolderId(effect);
      if (m == null || effectId == null) continue;
      final key = ProgramKey(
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
    final shaders = _SourceShaders(shaderFiles, build);
    final programs = <ProgramKey, Program>{};
    for (final MapEntry(:key, :value) in passes.entries) {
      final effect = effectNames[key.effect] ?? 'e${key.effect}';
      final features = _featureNames(key);
      programs[key] = Program(
        key,
        [
          for (final i in value.keys.toList()..sort())
            ProgramPass(
              value[i]!['vertex'],
              value[i]!['pixel'],
              value[i]!['compute'],
              const [],
            ),
        ],
        programSamplers(effect, features),
        effectName: effect,
        features: features,
      );
    }
    final members = bufferMembers(
      utf8.decode(shaderFiles.read('buffers.glsl')),
    );
    return ShaderIndex._(shaderFiles, programs, shaders, members);
  }

  /// The index of a `shaders/` folder that holds the keys of its programs
  /// ([shaderKeysFile]) and no programs: each program without a stage.
  static ShaderIndex _keysOnly(FileSource shaderFiles) {
    final programs = <ProgramKey, Program>{};
    final keys =
        jsonDecode(utf8.decode(shaderFiles.read(shaderKeysFile))) as Map;
    for (final MapEntry(:key, :value) in keys.entries) {
      final effectId = effectFolderId(key as String);
      if (effectId == null) continue;
      final effect = effectNames[effectId] ?? 'e$effectId';
      for (final name in (value as List).cast<String>()) {
        final m = _keyName.firstMatch(name);
        if (m == null) continue;
        final k = ProgramKey(
          effectId,
          int.parse(m[3]!, radix: 16),
          int.parse(m[4]!, radix: 16),
          m[1]!,
          int.parse(m[2]!),
        );
        programs[k] = Program(
          k,
          const [],
          const [],
          effectName: effect,
          features: _featureNames(k),
        );
      }
    }
    final members = bufferMembers(
      utf8.decode(shaderFiles.read('buffers.glsl')),
    );
    return ShaderIndex._(
      shaderFiles,
      programs,
      _SourceShaders(shaderFiles, const {}),
      members,
    );
  }

  static final _keyName = RegExp(
    r'^([0-9a-f]{16})\.q(\d+)\.s([0-9a-f]+)\.d([0-9a-f]+)$',
  );

  /// The engine program of effect [name] (no material) with exactly the
  /// [features] named, as the exe's engine passes ask for theirs by
  /// effect and feature bits (formats/s2/shaders.md).
  Program engine(
    String name, [
    Iterable<String> features = const [],
    int quality = 0,
  ]) {
    // Asked for by every engine pass a frame: each answer is kept by the
    // names as asked (the programs never change), and by the features
    // object for a const list (perf: a record and a joined string per ask).
    final byFeatures = (_engineBy[name] ??= {})[quality] ??=
        HashMap<Iterable<String>, Program>.identity();
    final hit = byFeatures[features];
    if (hit != null) return hit;
    final key = (name, quality, features.join('\u0000'));
    final p = _engineFound[key] ??= _engineOf(name, features, quality);
    if (byFeatures.length < 64) byFeatures[features] = p;
    return p;
  }

  final _engineFound = <(String, int, String), Program>{};
  final _engineBy = <String, Map<int, Map<Iterable<String>, Program>>>{};

  Program _engineOf(String name, Iterable<String> features, int quality) {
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

  final _engine = <String, List<Program>>{};
  static const _noMaterial = '0000000000000000';

  /// The programs of [effect] and material [crc] (all features), for a
  /// draw's choice.
  Iterable<Program> of(int effect, String crc) =>
      programs.values.where((p) => p.key.effect == effect && p.key.crc == crc);
}

/// The name of the pixel stage of the program [key]'s first pass as a slice
/// files it, `<effect>/<crc>.q<quality>.s<static>.d<dynamic>.p0.frag`,
/// which orders the main pass's draws as the exe's program order does.
String programPixelName(ProgramKey key) =>
    _pixelNamesOf[key] ?? _pixelNameOf(key);

/// [programPixelName] by key object: draws keep their program keys from
/// frame to frame, and the map by value hashes every field.
String _pixelNameOf(ProgramKey key) {
  // A bound on the key objects kept: new keys come with new draws.
  if (_pixelNamesOf.length > 8192) _pixelNamesOf.clear();
  // alloc: a program key object's first name
  return _pixelNamesOf[key] = _pixelNames[key] ??= _pixelName(key);
}

final _pixelNamesOf = HashMap<ProgramKey, String>.identity();

// alloc-cold: a name once per program key.
String _pixelName(ProgramKey key) =>
    '${effectFolder(key.effect)}/${key.crc}.q${key.quality}'
    '.s${key.staticBits.toRadixString(16).padLeft(13, '0')}'
    '.d${key.dynamicBits.toRadixString(16).padLeft(8, '0')}.p0.frag';

final _pixelNames = <ProgramKey, String>{};

/// The names of the feature bits that [key] sets.
List<String> _featureNames(ProgramKey key) => [
  for (var b = 0; b < 52; b++)
    if (key.staticBits >> b & 1 != 0) featureDefines[b] ?? 'F$b',
  for (var b = 0; b < 31; b++)
    if (key.dynamicBits >> b & 1 != 0) featureDefines[52 + b] ?? 'F${52 + b}',
];

/// The file of a slice's `shaders/` folder that holds the keys of its
/// programs by effect folder, as `<crc>.q<quality>.s<static>.d<dynamic>`.
/// The builder chooses a draw's program key among them as the exe does,
/// and the app's effects draw it.
const shaderKeysFile = 'keys.json';

/// The keys file ([shaderKeysFile]) of the program files [files], each a
/// path such as `Mesh/12/<crc>.q0.s100.d0.p0.frag` under `programs/`.
String shaderKeys(Iterable<String> files) {
  final name = RegExp(
    r'^([0-9a-f]{16}\.q\d+\.s[0-9a-f]+\.d[0-9a-f]+)\.p\d+\.\w+$',
  );
  final out = SplayTreeMap<String, SplayTreeSet<String>>();
  for (final f in files) {
    final parts = f.split(_separator);
    if (parts.contains('bodies')) continue;
    final m = name.firstMatch(parts.last);
    if (m == null) continue;
    (out[parts.first] ??= SplayTreeSet()).add(m[1]!);
  }
  return const JsonEncoder.withIndent(' ').convert({
    for (final MapEntry(:key, :value) in out.entries) key: [...value],
  });
}

/// Shaders by id, each record read from its kept source on first use
/// (shaderRecordFromSource); `build.json` says which source.
class _SourceShaders extends MapBase<String, ShaderRecord> {
  _SourceShaders(this._files, this._build);
  final FileSource _files;
  final Map<String, Map<String, Object?>> _build;
  final _read = <String, ShaderRecord?>{};

  // The runner asks for a shader several times a draw: a read one is
  // found without a closure made per call.
  @override
  ShaderRecord? operator [](Object? id) {
    final had = _read[id];
    if (had != null || _read.containsKey(id)) return had;
    return _read['$id'] = _load(id);
  }

  ShaderRecord? _load(Object? id) {
    final b = _build[id];
    final source = b?['source'] as String?;
    if (b == null || source == null) return null;
    final stage = switch (source.split('.').last) {
      'vert' => 'vertex',
      'comp' => 'compute',
      'geom' => 'geometry',
      _ => 'pixel',
    };
    final text = utf8.decode(_files.read(source));
    return ShaderRecord(shaderRecordFromSource(text, stage), b);
  }

  @override
  Iterable<String> get keys =>
      _build.keys.where((k) => _build[k]?['source'] != null);

  // MapBase's walks [keys]: tens of thousands of shaders, for each draw the
  // runner records (its depth-only pixel stage asks per draw).
  @override
  bool containsKey(Object? key) => _build[key]?['source'] != null;

  @override
  void operator []=(String key, ShaderRecord value) =>
      throw UnsupportedError('read only');

  @override
  void clear() => throw UnsupportedError('read only');

  @override
  ShaderRecord? remove(Object? key) => throw UnsupportedError('read only');
}

/// The folder a program of [effect] goes in: the effect's name, with its id
/// when other effects share the name; `e<id>` for an unnamed one.
String effectFolder(int effect) {
  final name = effectNames[effect];
  if (name == null) return 'e$effect';
  final shared = effectNames.values.where((n) => n == name).length > 1;
  return shared ? '$name.$effect' : name;
}

/// The effect id of a program folder ([effectFolder]).
int? effectFolderId(String folder) {
  final dot = folder.lastIndexOf('.');
  if (dot > 0) return int.tryParse(folder.substring(dot + 1));
  if (folder.startsWith('e')) {
    final id = int.tryParse(folder.substring(1));
    if (id != null) return id;
  }
  for (final MapEntry(:key, :value) in effectNames.entries) {
    if (value == folder) return key;
  }
  return null;
}

final _separator = RegExp(r'[/\\]');
