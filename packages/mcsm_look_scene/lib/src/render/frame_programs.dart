import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_gpu/gpu.dart' as gpu;
import 'package:prismarine_frame/prismarine_frame.dart';

/// Our own programs, which the app ships. They are the player's shader
/// entries `frame` and `effects` in its prismarine.yaml, cooked by its build
/// hook into `shaders_generated/` and `effects_generated/` among the app's
/// assets. A slice's [RenderAssets] finds them beside its own by their ids,
/// such as `Frame/quad.vert` and `post/final_resolve.frag`.
class FramePrograms {
  /// The set of [records] in [_libraries]. The programs that the runner
  /// draws by ids of its own ([runnerIds]) join [records] under those ids.
  FramePrograms(this._libraries, this.records)
    : _entries = _runnerEntries(records);

  FramePrograms._view(this._libraries, this.records, this._entries);

  final List<gpu.ShaderLibrary> _libraries;

  /// Each program's interface, by its id (the cook's `records.json`).
  final Map<String, ShaderRecord> records;

  /// The entry in the libraries of each id that names another form.
  final Map<String, String> _entries;

  /// The set as a pulled pass draws it, by the ids of the forms that the
  /// builder gives its draws. A program with the static feature `PULLED` is
  /// its form with `PULLED` at 1 under the id of its form at 0. A pixel
  /// stage without it that reads no material texture is itself. A vertex
  /// stage without it reads vertex inputs and has no pulled form.
  late final FramePrograms pulled = _pulledForms();

  // alloc-cold: once, on a slice's first pulled pass.
  FramePrograms _pulledForms() {
    final out = <String, ShaderRecord>{}, entries = <String, String>{};
    for (final MapEntry(key: id, value: r) in records.entries) {
      if (r.statics['PULLED'] case final pulled?) {
        if (pulled != 1) continue;
        final plain = id.replaceFirst('.PULLED_1', '');
        out[plain] = r;
        entries[plain] = id;
      } else if (r.stage == 'pixel' &&
          !r.textures.any((t) => t.name.startsWith(materialInputPrefix))) {
        out[id] = r;
      }
    }
    for (final alias in runnerIds.keys) {
      if (records[alias] case final r?) {
        out[alias] = r;
        entries[alias] = _entries[alias] ?? alias;
      }
    }
    return FramePrograms._view(_libraries, out, entries);
  }

  /// The programs that prismarine's runner draws by ids of its own, the
  /// pulled passes' culling kernels, and the ids of the set's programs that
  /// stand for them.
  static const runnerIds = {
    'PulledCull/cull.comp': 'compute/pulled_cull.comp',
    'PulledCull/cull_cascades.comp': 'compute/pulled_cull_cascades.comp',
  };

  static Map<String, String> _runnerEntries(Map<String, ShaderRecord> records) {
    final entries = <String, String>{};
    for (final MapEntry(key: alias, value: id) in runnerIds.entries) {
      if (records[id] case final r?) {
        records[alias] = r;
        entries[alias] = id;
      }
    }
    return entries;
  }

  /// The start of the names of a material's textures, which a pulled pass
  /// binds as texture arrays.
  static const materialInputPrefix = 'Sampler_sMaterialInput';

  final _shaders = <String, gpu.Shader>{};

  /// The set the app was built with, once [load]ed; null before, or in a
  /// tool without the app's assets.
  static FramePrograms? loaded;

  /// The asset folders of the cooked entries. A build-time mod with programs
  /// of its own adds the folder of its entry before the set is [load]ed.
  static final outputs = ['shaders_generated', 'effects_generated'];

  /// The folders of the programs of mods by the mod's id, which
  /// `mcsm mods build` makes. A program has the id `<mod>:<id in the folder>`.
  /// Add one before the set is [load]ed.
  static final modFolders = <String, String>{};

  /// Adds the programs of the mod [id] in [folder], also after the set is
  /// [load]ed.
  static Future<void> addMod(String id, String folder) async {
    modFolders[id] = folder;
    if (_loading case final f?) await f;
    if (loaded case final set?) await set._addMod(id, folder, _backend);
  }

  static String get _backend =>
      Platform.isMacOS || Platform.isIOS ? 'metal' : 'vulkan';

  /// Loads the set through [asset] and [text] (the app's asset bundle:
  /// `rootBundle.load`, `rootBundle.loadString`), every shard of each group
  /// of programs of [outputs] for this computer's backend, into [loaded].
  /// A call while one runs gets the same set. The engine tells the programs of
  /// two sets apart.
  static Future<FramePrograms> load(
    Future<ByteData> Function(String key) asset,
    Future<String> Function(String key) text,
  ) => _loading ??= _load(asset, text).whenComplete(() => _loading = null);

  static Future<FramePrograms>? _loading;

  static Future<FramePrograms> _load(
    Future<ByteData> Function(String key) asset,
    Future<String> Function(String key) text,
  ) async {
    final backend = _backend;
    final libraries = <gpu.ShaderLibrary>[];
    final records = <String, ShaderRecord>{};
    for (final out in outputs) {
      final json = (jsonDecode(await text('$out/records.json')) as Map)
          .cast<String, Object?>();
      for (final group in {for (final id in json.keys) id.split('/').first}) {
        for (var k = 0; ; k++) {
          final ByteData gz;
          try {
            gz = await asset('$out/bundle/$backend/$group.$k.shaderbundle.gz');
          } on Object {
            break;
          }
          final bytes = Uint8List.fromList(
            gzip.decode(Uint8List.sublistView(gz)),
          );
          final lib = await gpu.ShaderLibrary.fromBytes(
            ByteData.sublistView(bytes),
          );
          if (lib == null) {
            throw StateError('our program shard $out $group.$k did not load');
          }
          libraries.add(lib);
        }
      }
      for (final MapEntry(:key, :value) in json.entries) {
        records[key] = ShaderRecord(
          (value as Map).cast<String, Object?>(),
          builtIn(out, key),
        );
      }
    }
    final set = FramePrograms(libraries, records);
    for (final MapEntry(key: mod, value: folder) in modFolders.entries) {
      await set._addMod(mod, folder, backend);
    }
    return loaded = set;
  }

  /// Adds the programs of [mod] in [folder] under their own ids.
  Future<void> _addMod(String mod, String folder, String backend) async {
    final json =
        (jsonDecode(File('$folder/records.json').readAsStringSync()) as Map)
            .cast<String, Object?>();
    final libraries = <gpu.ShaderLibrary>[];
    for (final f in Directory('$folder/bundle/$backend').listSync()) {
      if (f is! File || !f.path.endsWith('.shaderbundle.gz')) continue;
      final bytes = Uint8List.fromList(gzip.decode(f.readAsBytesSync()));
      final lib = await gpu.ShaderLibrary.fromBytes(
        ByteData.sublistView(bytes),
      );
      if (lib == null) throw StateError('the programs ${f.path} did not load');
      libraries.add(lib);
    }
    for (final MapEntry(key: id, :value) in json.entries) {
      final shader = libraries.map((l) => l[id]).nonNulls.firstOrNull;
      if (shader == null) throw StateError('$folder has no program $id');
      _shaders['$mod:$id'] = shader;
      records['$mod:$id'] = ShaderRecord(
        (value as Map).cast<String, Object?>(),
        builtIn(mod, id),
      );
    }
  }

  /// The build of program [id] of the asset folder [out] as a record reads
  /// it, bundled in the library of its group. The runner makes a draw ready
  /// ahead of its frame only when both its stages have a library
  /// (FrameRunner.prepare), else its pipeline, mesh and textures load in
  /// the frame that first records it.
  static Map<String, Object?> builtIn(String out, String id) => {
    'state': 'bundled',
    'shard': '$out/${id.split('/').first}',
    'entry': id,
  };

  /// Whether [id] is one of the set's programs.
  bool has(String id) => records.containsKey(id);

  /// Program [id] of the set.
  gpu.Shader shader(String id) => _shaders[id] ??= _find(_entries[id] ?? id);

  gpu.Shader _find(String id) {
    for (final lib in _libraries) {
      if (lib[id] case final s?) return s;
    }
    throw StateError('no program $id among our own');
  }
}
