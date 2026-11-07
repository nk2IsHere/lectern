// generateVertexUv over the forms a slice uses of an effect's vertex shaders,
// or generatePassShader with a fourth argument: <out dir>/<shader>.glsl.
//   dart --packages=… gen_vertex.dart <effects dump> <out dir> <effect> [whole]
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
  var done = 0, none = 0;
  for (final name in (used[args[2]] as List).cast<String>()) {
    if (!name.startsWith('vertex_')) continue;
    final text = File('${args[0]}/${args[2]}/$name').readAsStringSync();
    final g = args.length > 3
        ? generatePassShader(text)
        : generateVertexUv(text);
    if (g == null) {
      none++;
      continue;
    }
    done++;
    File('${args[1]}/${name.replaceAll('.txt', '.glsl')}')
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(buffers.named(g));
  }
  print('$done with a UV, $none without');
}
