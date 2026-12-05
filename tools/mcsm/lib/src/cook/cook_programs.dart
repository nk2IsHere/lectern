import 'dart:io';

import 'package:mcsm_look/mcsm_look.dart' show depthLibraryFolder;
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:prismarine_shaders/prismarine_shaders.dart';

import '../slice/shader_bundle.dart';
import 'cook_into.dart';
import 'library_cook.dart';
import 'merged_mesh.dart';
import 'pulled_program.dart';

/// The effects whose programs the renderer draws in pulled form (R0: the
/// opaque geometry's depth and G-buffer passes and its main pass; R0d: the
/// shadow maps).
const pulledEffects = ['SceneGBuffer', 'ScenePreZ', 'Mesh', 'SceneShadowMap'];

/// The varying location the instance index rides on, above any a program
/// uses (S2's stages use at most 8).
const pulledLocation = 15;

/// The Object and Instance members pixel stage [frag] reads, with its
/// body (`#include "<effect>/bodies/…"`, under [src]); none when absent.
({List<String> object, List<String> instance}) _pixelReads(
  String src,
  String frag,
) {
  final f = File(frag);
  if (!f.existsSync()) {
    return (object: const <String>[], instance: const <String>[]);
  }
  var text = readText(f);
  final inc = RegExp(r'#include "([^"]+)"').firstMatch(text);
  if (inc != null && File('$src/${inc[1]}').existsSync()) {
    text += readText(File('$src/${inc[1]}'));
  }
  return pixelRowReads(text);
}

/// What [cookPrograms] made.
class CookedPrograms {
  CookedPrograms(this.written, this.refused, this.report);

  /// Programs written in pulled form, by effect.
  final Map<String, int> written;

  /// Programs left in their slice form (an input with no pool stream).
  final List<String> refused;
  final ShaderBundleReport? report;
}

/// Generates the pulled form of every program of [pulledEffects] in
/// [slice]'s editable shader tree (`shaders/programs/<effect>/…`, bodies
/// included) into `<out>/shaders/programs/` and, with [impellerc], compiles
/// them into `<out>/shaders/bundle/` as the slicer bundles a slice's.
///
/// The Mesh programs are the main pass's, which draws them merged per
/// lighting key (merged_mesh.dart): `MeshMerged/<group>.<stage>`, their
/// bodies beside the Mesh bodies they include, and
/// `<out>/shaders/merged.json`, which names each slice program's merged
/// form. A Mesh program has no pulled form of its own. The library forms
/// of mesh_clustered are `MeshLibrary/` (library_cook.dart).
Future<CookedPrograms> cookPrograms(
  String slice,
  String out, {
  String? impellerc,
}) async {
  final tree = ownFolderOnDisk(slice, 'shaders/programs', only: pulledEffects);
  try {
    return await _cookPrograms(slice, tree.path, out, impellerc: impellerc);
  } finally {
    tree.done();
  }
}

Future<CookedPrograms> _cookPrograms(
  String slice,
  String src,
  String out, {
  String? impellerc,
}) async {
  final dst = Directory('$out/shaders/programs');
  if (dst.existsSync()) dst.deleteSync(recursive: true);
  final written = <String, int>{};
  final refused = <String>[];
  for (final effect in pulledEffects) {
    _pulledTree(
      src,
      effect,
      dst,
      written,
      refused,
      bodiesOnly: effect == 'Mesh',
    );
  }
  // The merged programs in slice form, then through the same transforms.
  final index = File('$out/shaders/merged.json');
  if (index.existsSync()) index.deleteSync();
  final tree = '$out/shaders/merged_src';
  final m = mergeSliceMesh(src);
  for (final p in m.programs) {
    File('$tree/$mergedEffect/${p.name}.frag')
      ..createSync(recursive: true)
      ..writeAsStringSync(p.frag);
    File('$tree/$mergedEffect/${p.name}.vert').writeAsStringSync(p.vert);
    File('$tree/Mesh/bodies/merged_${p.name}.frag.glsl')
      ..createSync(recursive: true)
      ..writeAsStringSync(p.fragBody);
    File(
      '$tree/Mesh/bodies/merged_${p.name}.vert.glsl',
    ).writeAsStringSync(p.vertBody);
  }
  _pulledTree(tree, 'Mesh', dst, written, refused);
  _pulledTree(tree, mergedEffect, dst, written, refused, merged: true);
  Directory(tree).deleteSync(recursive: true);
  index.writeAsStringSync(mergedIndex(m.programs));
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
  refused.addAll(library.refused);
  // Our own culling stage, generated from the row layouts.
  File('${dst.path}/PulledCull/cull.comp')
    ..createSync(recursive: true)
    ..writeAsStringSync(pulledCullShader());
  File('${dst.path}/PulledCull/cull_cascades.comp')
    ..createSync(recursive: true)
    ..writeAsStringSync(pulledCascadeCullShader());
  written['PulledCull'] = 2;
  // The shader index reads the slice's buffer declarations beside the tree.
  File(
    '$out/shaders/buffers.glsl',
  ).writeAsBytesSync(overlayGameFile(slice, 'shaders/buffers.glsl')!.bytes());
  // Every pulled program is generated again, so its bundles start afresh
  // (a cook stopped half way leaves partial files).
  final bundle = Directory('$out/shaders/bundle');
  if (bundle.existsSync()) bundle.deleteSync(recursive: true);
  bundle.createSync(recursive: true);
  final report = impellerc == null
      ? null
      : await buildEffectShaderBundle(
          out,
          impellerc: impellerc,
          effects: {
            ...pulledEffects,
            'PulledCull',
            mergedEffect,
            libraryEffect,
            depthLibraryFolder,
          },
          cacheDir: defaultShaderCache(),
        );
  return CookedPrograms(written, refused, report);
}

/// The pulled varyings of [dir]'s every pair, the same in each: its top
/// location (the lowest any vertex stage leaves free) and the Object and
/// Instance members its pixel stages read, handed over from the vertex
/// stage. One hand-over for all, as the program choice pairs a vertex stage
/// with another file's pixel stage (each stage chosen on its own), whose
/// own reads would put a member at another location in each stage (Ep201's
/// Mesh: `sObjectAlpha` read by 3,424 of its 9,425 pixel stages, sorting
/// first).
(int, List<(String, String, String, List<int>)>) effectHandOver(
  String src,
  Directory dir,
) {
  var location = pulledLocation;
  final object = <String>{}, instance = <String>{};
  for (final f in listSlashed(dir, recursive: true).whereType<File>()) {
    if (f.path.contains('/bodies/')) continue;
    if (f.path.endsWith('.vert')) {
      final l = pulledLocationFor(readText(f));
      if (l < location) location = l;
    } else if (f.path.endsWith('.frag')) {
      final r = _pixelReads(src, f.path);
      object.addAll(r.object);
      instance.addAll(r.instance);
    }
  }
  final reads = (
    object: object.toList()..sort(),
    instance: instance.toList()..sort(),
  );
  return (location, rowVaryings(reads, location - 2));
}

/// The folder of the merged Mesh programs, an effect of its own to the
/// bundler and the renderer.
const mergedEffect = 'MeshMerged';

/// The programs of [effect] in the slice-form tree [src] in pulled form,
/// written flat under [dst]/[effect], its bodies under [dst]/[effect]/bodies.
/// [merged]: merged Mesh programs (pulledVertex, pulledPixel). [bodiesOnly]:
/// the bodies alone, which other programs include.
void _pulledTree(
  String src,
  String effect,
  Directory dst,
  Map<String, int> written,
  List<String> refused, {
  bool merged = false,
  bool bodiesOnly = false,
}) {
  final dir = Directory('$src/$effect');
  if (!dir.existsSync()) return;
  final (location, varyings) = effectHandOver(src, dir);
  for (final f in listSlashed(dir, recursive: true).whereType<File>()) {
    final rel = f.path.substring(dir.path.length + 1);
    final parts = rel.split('/');
    if (parts.first == 'bodies') {
      // Included by the programs as "<effect>/bodies/<hash>.glsl".
      File('${dst.path}/$effect/bodies/${parts.last}')
        ..createSync(recursive: true)
        ..writeAsStringSync(pulledBody(readText(f)));
      continue;
    }
    if (bodiesOnly) continue;
    final name = parts.last;
    final text = readText(f);
    final String? pulled;
    if (name.endsWith('.vert')) {
      pulled = pulledVertex(
        text,
        location: location,
        toPixel: varyings,
        merged: merged,
      );
    } else if (name.endsWith('.frag')) {
      pulled = pulledPixel(
        text,
        location: location,
        fromVertex: varyings,
        merged: merged,
      );
    } else {
      continue;
    }
    if (pulled == null) {
      refused.add('$effect/$name');
      continue;
    }
    // Flat under the effect: the bundler shards it again.
    File('${dst.path}/$effect/$name')
      ..createSync(recursive: true)
      ..writeAsStringSync(pulled);
    written[effect] = (written[effect] ?? 0) + 1;
  }
}
