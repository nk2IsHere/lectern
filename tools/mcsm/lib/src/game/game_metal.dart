// The Metal libraries of an overlay's S2 shader bundles, which only a Mac
// with Apple's Metal compiler makes. An overlay made on Linux or Windows, or
// on a Mac without the compiler, carries the Metal sources alone. The engine
// compiles a program's source when a draw first uses it.

import 'dart:io';
import 'dart:typed_data';

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:prismarine_shaders/prismarine_shaders.dart';

import '../cook/cook_into.dart' show foldCook;
import '../slice/shader_bundle.dart';
import 'game_base.dart';
import 'game_metadata.dart';

/// The overlays of [game] whose Metal bundles carry no Metal libraries
/// (`metal: false`), by name. A folder whose name holds a dot is not one.
List<String> overlaysWithoutMetal(String game) => [
  if (Directory(game).existsSync())
    for (final d in listSlashed(Directory(game)).whereType<Directory>())
      if (!baseNameOf(d.path).contains('.') &&
          metalOf(SliceOverlays.metadataOf(d.path)) == false)
        baseNameOf(d.path),
]..sort();

/// Compiles the Metal libraries of the overlay [dir]'s Metal bundles with
/// [metal] through the shader cache and puts the bundles together again
/// with them, as a cook on a Mac with the compiler writes them. A packed
/// overlay's cooked archive takes the new bundles. Its `metal:` becomes
/// true. Returns the count of libraries, compiled or from the cache, and
/// of the sources that the compiler refused.
Future<({int libraries, int refused})> addMetalLibraries(
  String dir,
  MetalCompiler metal, {
  String? cacheDir,
  int? jobs,
}) async {
  final flags = metalCompileFlags(bundleEntryOptions);
  final cache = cacheDir ?? defaultShaderCache();
  final store = cache == null
      ? null
      : ShaderEntryCache.open(cache, '-', metal.metal, {
          'metalFlags': flags,
          'sdk': metal.sdk,
        });
  final work = Directory.systemTemp.createTempSync('mcsm_metal');
  var libraries = 0, refused = 0;
  final replaced = <String>{};
  try {
    for (final e in overlayEntries(dir, metalBundles)) {
      final f = e.file;
      if (f == null || !e.rel.endsWith('.shaderbundle.gz')) continue;
      final bundle = Uint8List.fromList(gzip.decode(f.bytes()));
      final sources = metalSources(bundle);
      final libs = <String, Uint8List>{};
      final names = sources.keys.toList();
      final n = (jobs ?? Platform.numberOfProcessors).clamp(1, 64);
      for (var at = 0; at < names.length; at += n) {
        await Future.wait([
          for (final (i, name) in names.skip(at).take(n).indexed)
            () async {
              final msl = sources[name]!;
              final key = store?.metalKey(msl, flags);
              var hit = key == null ? null : store!.metal(key);
              if (hit == null) {
                hit = await metal.compile(msl, '${work.path}/w$i', flags);
                if (key != null) store!.storeMetal(key, hit.$1, hit.$2);
              }
              if (hit.$1 case final lib?) {
                libs[name] = lib;
              } else {
                refused++;
              }
            }(),
        ]);
      }
      libraries += libs.length;
      final shaders = splitShaderBundle(bundle);
      final shaderNames = shaderBundleNames(bundle);
      final one = assembleShaderBundle(
        [for (final (i, s) in shaders.indexed) (s, shaderNames[i])],
        {'metal_desktop'},
        metalCompiled: libs,
      );
      // The gzip header's OS byte as the slicer's bundles have it.
      final z = Uint8List.fromList(gzip.encode(one))..[9] = 255;
      final out = File('$dir/${e.rel}.$pid.new')
        ..parent.createSync(recursive: true)
        ..writeAsBytesSync(z);
      replaceFile(out.path, '$dir/${e.rel}');
      replaced.add(e.rel);
    }
  } finally {
    work.deleteSync(recursive: true);
  }
  if (replaced.isNotEmpty && PackedLayer.packedAt(dir)) foldCook(dir, replaced);
  SliceOverlays.forget(dir);
  rewriteMetadata(dir, metal: metalRecord(dir));
  return (libraries: libraries, refused: refused);
}
