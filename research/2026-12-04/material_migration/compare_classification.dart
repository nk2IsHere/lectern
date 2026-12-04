// Compares S1's material classification (TtMaterial) of every glb of a
// slice part with that of the same glb in an overlay, through its
// dependencies. Run as `dart run compare_classification.dart <part> <overlay>`.
// A part holds no textures, and the values that the classification reads
// from a texture's sidecar are left out.
import 'dart:io';

import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_paths/mcsm_paths.dart';

String _key(TtMaterial t) => [
  t.name,
  t.family,
  t.alphaMode,
  t.flags,
  t.diffuseFile,
  t.lightmap?.split('/').last,
  t.lightmapUvSet,
  t.emissive?.split('/').last,
  t.vertexColor,
  t.diffuseColor,
  t.ambientColor,
  t.receiveShadowIntensity,
  t.sphereCenter,
  t.sphereRadius,
  t.unsupported,
  t.specularColor,
  t.specularPower,
  t.reflectivity,
  t.glowIntensity,
  t.outline.color,
  t.outline.size,
  t.outlineHull,

  t.environment?.split('/').last,
  t.normalMap?.split('/').last,
  t.bumpHeight,
  t.detail?.split('/').last,
  t.detailUvSet,
].join('|');

void main(List<String> args) {
  var same = 0, n = 0;
  final differ = <String>[];
  for (final sub in const ['meshes', 'rigs']) {
    final d = Directory('${args[0]}/$sub');
    if (!d.existsSync()) continue;
    for (final f in d.listSync().whereType<File>()) {
      final rel = '$sub/${f.uri.pathSegments.last}';
      final old = sliceGameFile(args[1], rel);
      if (old == null) continue;
      final a = TtMaterial.fromGlb(GlbSource.of(old));
      final b = TtMaterial.fromGlb(GlbSource.read(f.path));
      for (final MapEntry(:key, :value) in a.entries) {
        n++;
        final other = b[key];
        if (other != null && _key(other) == _key(value)) {
          same++;
        } else {
          differ.add('$rel $key');
        }
      }
    }
  }
  print('$n materials, $same classified alike, ${differ.length} not');
  differ.take(10).forEach(print);
  exit(0);
}
