// generatePassShader over the forms a slice uses of the scene passes
// (dump_effects.dart, used.json): <out dir>/<effect>/<shader>.glsl.
//   dart --packages=… gen_passes.dart <effects dump> <out dir> <effect>…
import 'dart:convert';
import 'dart:io';

import 'package:mcsm_convert/mcsm_convert.dart';

void main(List<String> args) {
  final buffers = EffectBuffers.parse(
    File('packages/mcsm_convert/lib/effects/buffers.glsl').readAsStringSync(),
  );
  final used =
      jsonDecode(File('${args[0]}/../used.json').readAsStringSync())
          as Map<String, Object?>;
  for (final effect in args.skip(2)) {
    var done = 0, refused = 0;
    final why = <String>[];
    for (final name in (used[effect] as List).cast<String>()) {
      if (!name.startsWith('pixel_')) continue;
      final text = File('${args[0]}/$effect/$name').readAsStringSync();
      final g = generatePassShader(text);
      if (g == null) {
        refused++;
        why.add(name);
        continue;
      }
      done++;
      File('${args[1]}/$effect/${name.replaceAll('.txt', '.glsl')}')
        ..parent.createSync(recursive: true)
        ..writeAsStringSync(buffers.named(g));
    }
    print('$effect: $done generated, $refused refused ${why.take(3)}');
  }
}
