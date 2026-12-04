// Counts a slice's material records with pre-shaders, runtime names, a
// legacy blend key and UV transforms, and the pass sets whose layout or
// pre-shader code differs between materials.
import 'dart:convert';
import 'dart:io';

import 'package:mcsm_look/mcsm_look.dart';

void main(List<String> args) {
  final dir = args[0];
  final sm = SliceMaterials(dir);
  var n = 0, pre = 0, rt = 0, legacy = 0, transforms = 0;
  final byCrc = <String, Set<String>>{};
  final codeByCrc = <String, Set<String>>{};
  for (final file in sm.files()) {
    for (final r in sm.of(file)) {
      final s = ((r['slots'] as Map)['0'] as Map?)?.cast<String, Object?>();
      if (s == null) continue;
      n++;
      if ((s['preShaders'] as List).isNotEmpty) pre++;
      if ((r['runtime'] as Map).isNotEmpty) rt++;
      if (r['legacyBlend'] != null) legacy++;
      if ((s['transforms'] as List).isNotEmpty) transforms++;
      final crcs = [
        for (final p in (s['passes'] as List).cast<Map>()) p['crc'],
      ].join(',');
      final layout = jsonEncode(
        {
          ...s,
          'textures': [
            for (final t in (s['textures'] as List).cast<Map>())
              {...t}..remove('file'),
          ],
        }..remove('preShaderCode'),
      );
      (byCrc[crcs] ??= {}).add(layout);
      (codeByCrc[crcs] ??= {}).add('${s['preShaderCode']}');
    }
  }
  print(
    'materials $n, with pre-shaders $pre, runtime $rt, legacy $legacy, transforms $transforms',
  );
  print(
    'pass sets ${byCrc.length}, with >1 layout ${byCrc.values.where((v) => v.length > 1).length}, with >1 code ${codeByCrc.values.where((v) => v.length > 1).length}',
  );
  exit(0);
}
