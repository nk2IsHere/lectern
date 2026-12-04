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
  FramePrograms(this._libraries, this.records);

  final List<gpu.ShaderLibrary> _libraries;

  /// Each program's interface, by its id (the cook's `records.json`).
  final Map<String, ShaderRecord> records;

  final _shaders = <String, gpu.Shader>{};

  /// The set the app was built with, once [load]ed; null before, or in a
  /// tool without the app's assets.
  static FramePrograms? loaded;

  /// The asset folders of the cooked entries.
  static const outputs = ['shaders_generated', 'effects_generated'];

  /// Loads the set through [asset] and [text] (the app's asset bundle:
  /// `rootBundle.load`, `rootBundle.loadString`), every shard of each group
  /// of programs of [outputs] for this computer's backend, into [loaded].
  static Future<FramePrograms> load(
    Future<ByteData> Function(String key) asset,
    Future<String> Function(String key) text,
  ) async {
    final backend = Platform.isMacOS || Platform.isIOS ? 'metal' : 'vulkan';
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
          null,
        );
      }
    }
    return loaded = FramePrograms(libraries, records);
  }

  /// Whether [id] is one of the set's programs.
  bool has(String id) => records.containsKey(id);

  /// Program [id] of the set.
  gpu.Shader shader(String id) => _shaders[id] ??= _find(id);

  gpu.Shader _find(String id) {
    for (final lib in _libraries) {
      if (lib[id] case final s?) return s;
    }
    throw StateError('no program $id among our own');
  }
}
