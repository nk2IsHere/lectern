import 'dart:io';

import 'package:prismarine_shaders/prismarine_shaders.dart';

import '../slice/shader_bundle.dart';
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
  var text = f.readAsStringSync();
  final inc = RegExp(r'#include "([^"]+)"').firstMatch(text);
  if (inc != null && File('$src/${inc[1]}').existsSync()) {
    text += File('$src/${inc[1]}').readAsStringSync();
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
Future<CookedPrograms> cookPrograms(
  String slice,
  String out, {
  String? impellerc,
}) async {
  final src = '$slice/shaders/programs';
  final dst = Directory('$out/shaders/programs');
  if (dst.existsSync()) dst.deleteSync(recursive: true);
  final written = <String, int>{};
  final refused = <String>[];
  for (final effect in pulledEffects) {
    final dir = Directory('$src/$effect');
    if (!dir.existsSync()) continue;
    for (final f in dir.listSync(recursive: true).whereType<File>()) {
      final rel = f.path.substring(dir.path.length + 1);
      final parts = rel.split('/');
      if (parts.first == 'bodies') {
        // Included by the programs as "<effect>/bodies/<hash>.glsl".
        File('${dst.path}/$effect/bodies/${parts.last}')
          ..createSync(recursive: true)
          ..writeAsStringSync(pulledBody(f.readAsStringSync()));
        continue;
      }
      final name = parts.last;
      final text = f.readAsStringSync();
      // A pixel stage's Object and Instance reads come from its vertex
      // stage (the pair shares the file name but for the stage).
      final stem = name.substring(0, name.lastIndexOf('.'));
      // Both stages of a pair take the same locations, by the vertex's.
      final vert = File('${f.parent.path}/$stem.vert');
      final location = vert.existsSync()
          ? pulledLocationFor(vert.readAsStringSync())
          : pulledLocation;
      final varyings = rowVaryings(
        _pixelReads(src, '${f.parent.path}/$stem.frag'),
        location - 2,
      );
      final String? pulled;
      if (name.endsWith('.vert')) {
        pulled = pulledVertex(text, location: location, toPixel: varyings);
      } else if (name.endsWith('.frag')) {
        pulled = pulledPixel(text, location: location, fromVertex: varyings);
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
  // Our own culling stage, generated from the row layouts.
  File('${dst.path}/PulledCull/cull.comp')
    ..createSync(recursive: true)
    ..writeAsStringSync(pulledCullShader());
  File('${dst.path}/PulledCull/cull_cascades.comp')
    ..createSync(recursive: true)
    ..writeAsStringSync(pulledCascadeCullShader());
  written['PulledCull'] = 2;
  // The shader index reads the slice's buffer declarations beside the tree.
  File('$slice/shaders/buffers.glsl').copySync('$out/shaders/buffers.glsl');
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
          effects: {...pulledEffects, 'PulledCull'},
          cacheDir: defaultShaderShardCache(),
        );
  return CookedPrograms(written, refused, report);
}
