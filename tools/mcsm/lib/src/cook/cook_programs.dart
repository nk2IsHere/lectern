import 'dart:io';

import '../slice/shader_bundle.dart';
import 'pulled_program.dart';

/// The effects whose programs the renderer draws in pulled form (R0: the
/// opaque geometry's depth and G-buffer passes).
const pulledEffects = ['SceneGBuffer', 'ScenePreZ'];

/// The varying location the instance index rides on, above any a program
/// uses (S2's stages use at most 8).
const pulledLocation = 15;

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
      final String? pulled;
      if (name.endsWith('.vert')) {
        pulled = pulledVertex(text, location: pulledLocation);
      } else if (name.endsWith('.frag')) {
        pulled = pulledPixel(text, location: pulledLocation);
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
  written['PulledCull'] = 1;
  // The shader index reads the slice's buffer declarations beside the tree.
  File('$slice/shaders/buffers.glsl').copySync('$out/shaders/buffers.glsl');
  // The bundler rebuilds only these effects' shards and lists the rest.
  Directory('$out/shaders/bundle').createSync(recursive: true);
  final report = impellerc == null
      ? null
      : await buildS2ShaderBundle(
          out,
          impellerc: impellerc,
          effects: {...pulledEffects, 'PulledCull'},
        );
  return CookedPrograms(written, refused, report);
}
