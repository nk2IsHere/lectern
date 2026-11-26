import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_gpu/gpu.dart' as gpu;
import 'package:prismarine_frame/prismarine_frame.dart';

/// Our own programs of the parts both seasons draw one way (the one-builder
/// plan, step P): the player's shader entry `frame` in its prismarine.yaml,
/// cooked by its build hook into `shaders_generated/` and shipped among the
/// app's assets. A slice's [RenderAssets] finds them beside its own by
/// their ids (`Frame/<file>`).
class FramePrograms {
  FramePrograms(this._libraries, this.records);

  final List<gpu.ShaderLibrary> _libraries;

  /// Each program's interface, by its id (the cook's `records.json`).
  final Map<String, ShaderRecord> records;

  final _shaders = <String, gpu.Shader>{};

  /// The set the app was built with, once [load]ed; null before, or in a
  /// tool without the app's assets.
  static FramePrograms? loaded;

  /// Loads the set through [asset] and [text] (the app's asset bundle:
  /// `rootBundle.load`, `rootBundle.loadString`), every shard of the
  /// effect `Frame` for this computer's backend, into [loaded].
  static Future<FramePrograms> load(
    Future<ByteData> Function(String key) asset,
    Future<String> Function(String key) text,
  ) async {
    final backend = Platform.isMacOS || Platform.isIOS ? 'metal' : 'vulkan';
    final json =
        (jsonDecode(await text('shaders_generated/records.json')) as Map)
            .cast<String, Object?>();
    final libraries = <gpu.ShaderLibrary>[];
    for (var k = 0; ; k++) {
      final ByteData gz;
      try {
        gz = await asset(
          'shaders_generated/bundle/$backend/Frame.$k.shaderbundle.gz',
        );
      } on Object {
        break;
      }
      final bytes = Uint8List.fromList(gzip.decode(Uint8List.sublistView(gz)));
      final lib = await gpu.ShaderLibrary.fromBytes(
        ByteData.sublistView(bytes),
      );
      if (lib == null) throw StateError('our program shard $k did not load');
      libraries.add(lib);
    }
    return loaded = FramePrograms(libraries, {
      for (final MapEntry(:key, :value) in json.entries)
        key: ShaderRecord((value as Map).cast<String, Object?>(), null),
    });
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
