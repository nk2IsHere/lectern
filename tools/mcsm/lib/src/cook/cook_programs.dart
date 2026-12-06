import 'dart:io';

import 'package:mcsm_look/mcsm_look.dart' show depthLibraryFolder;
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:prismarine_shaders/prismarine_shaders.dart';

import '../slice/shader_bundle.dart';
import 'library_cook.dart';

/// What [cookPrograms] made.
class CookedPrograms {
  CookedPrograms(this.written, this.refused, this.report);

  /// Programs written, by folder.
  final Map<String, int> written;

  /// The library entries that no form takes, with why.
  final List<String> refused;
  final ShaderBundleReport? report;
}

/// Writes the episode's library forms of mesh_clustered (`MeshLibrary/`)
/// and of the depth effects (`DepthLibrary/`, library_cook.dart) for
/// [slice]'s materials with a custom surface or a vertex function into
/// `<out>/shaders/programs/` with their index `<out>/shaders/library.json`
/// and, with [impellerc], compiles them into `<out>/shaders/bundle/`. Every
/// other program of a draw is the app's.
Future<CookedPrograms> cookPrograms(
  String slice,
  String out, {
  String? impellerc,
}) async {
  final dst = Directory('$out/shaders/programs');
  if (dst.existsSync()) dst.deleteSync(recursive: true);
  dst.createSync(recursive: true);
  for (final old in ['merged.json', 'library.json']) {
    final f = File('$out/shaders/$old');
    if (f.existsSync()) f.deleteSync();
  }
  final written = <String, int>{};
  final library = libraryPrograms(slice);
  writeLibraryPrograms(
    library.programs,
    sceneEffectsDir(),
    Directory('${dst.path}/$libraryEffect'),
  );
  writeDepthLibraryPrograms(
    library.programs,
    sceneEffectsDir(),
    Directory('${dst.path}/$depthLibraryFolder'),
  );
  File(
    '$out/shaders/library.json',
  ).writeAsStringSync(libraryIndex(library.programs));
  final depth = library.programs.where((p) => p.effect != null).length;
  written[libraryEffect] = (library.programs.length - depth) * 2;
  written[depthLibraryFolder] = depth * 2;
  // The shader index reads the slice's buffer declarations beside the tree.
  File(
    '$out/shaders/buffers.glsl',
  ).writeAsBytesSync(overlayGameFile(slice, 'shaders/buffers.glsl')!.bytes());
  // Every form is generated again, so its bundles start afresh (a cook
  // stopped half way leaves partial files).
  final bundle = Directory('$out/shaders/bundle');
  if (bundle.existsSync()) bundle.deleteSync(recursive: true);
  bundle.createSync(recursive: true);
  final report = impellerc == null
      ? null
      : await buildEffectShaderBundle(
          out,
          impellerc: impellerc,
          effects: {libraryEffect, depthLibraryFolder},
          cacheDir: defaultShaderCache(),
        );
  return CookedPrograms(written, library.refused, report);
}
