// generateSurface over every reference shader (dump_shortest.dart), writing
// <out dir>/<crc>.glsl and listing what it refused and why, weighted by use.
//   dart --packages=… gen_surfaces.dart <ref dir> <out dir> <crc_use.json>
import 'dart:convert';
import 'dart:io';

import 'package:mcsm_convert/mcsm_convert.dart';

void main(List<String> args) {
  final buffers = EffectBuffers.parse(
    File('packages/mcsm_convert/lib/effects/buffers.glsl').readAsStringSync(),
  );
  final use = <String, int>{
    for (final e in jsonDecode(File(args[2]).readAsStringSync()) as List)
      (e as List)[0] as String: e[1] as int,
  };
  Directory(args[1]).createSync(recursive: true);
  final why = <String, List<String>>{};
  var done = 0, doneUse = 0;
  for (final f in Directory(args[0]).listSync().whereType<File>()) {
    final crc = f.uri.pathSegments.last.split('.').first;
    final text = f.readAsStringSync();
    final surface = generateSurface(text);
    if (surface != null) {
      File('${args[1]}/$crc.glsl').writeAsStringSync(buffers.named(surface));
      done++;
      doneUse += use[crc] ?? 0;
    } else {
      (why[surfaceRefusal(text)] ??= []).add(crc);
    }
  }
  final total = use.values.fold(0, (a, b) => a + b);
  print('$done materials, ${(100 * doneUse / total).toStringAsFixed(2)}% of use');
  final rows = why.entries.toList()
    ..sort((a, b) => b.value.length.compareTo(a.value.length));
  for (final MapEntry(:key, :value) in rows) {
    final w = value.fold(0, (a, c) => a + (use[c] ?? 0));
    print('  ${value.length} crcs, $w uses: $key e.g. ${value.first}');
  }
}
