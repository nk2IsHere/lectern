// `mcsm shaders check`: one small effect compiled into a shader bundle the
// way a cook of programs compiles, with the tool's impellerc and a cache of
// compiled entries, in a scratch folder. A release's checks run it from each
// bundle, as the compiled tool takes other paths than a run from sources.
import 'dart:io';

import 'package:args/command_runner.dart';

import '../slice/shader_bundle.dart';
import 'impellerc.dart';

const _vertex = '''
in vec2 position;

void main() {
  gl_Position = vec4(position, 0.0, 1.0);
}
''';

const _pixel = '''
out vec4 frag_color;

void main() {
  frag_color = vec4(1.0);
}
''';

class ShadersCheckCommand extends Command<int> {
  ShadersCheckCommand(this.out);
  final StringSink out;

  @override
  final name = 'check';
  @override
  final description =
      "Compile one small effect into a bundle with the tool's impellerc and "
      'a cache of compiled entries; exit 1 when it fails.';

  @override
  Future<int> run() async {
    final impellerc = mcsmImpellerc();
    if (impellerc == null) {
      out.writeln('shaders: no impellerc found');
      return 1;
    }
    final tmp = Directory.systemTemp.createTempSync('mcsm-shaders-check');
    try {
      final programs = Directory('${tmp.path}/slice/shaders/programs/check')
        ..createSync(recursive: true);
      File('${programs.path}/check.vert').writeAsStringSync(_vertex);
      File('${programs.path}/check.frag').writeAsStringSync(_pixel);
      // The second build takes the entries from the cache that the first
      // wrote, as a later cook does.
      for (final pass in ['compiled', 'from the cache']) {
        await buildEffectShaderBundle(
          '${tmp.path}/slice',
          impellerc: impellerc,
          jobs: 1,
          cacheDir: '${tmp.path}/cache',
        );
        final bundle = Directory('${tmp.path}/slice/shaders/bundle');
        final files = bundle.existsSync()
            ? bundle.listSync(recursive: true).whereType<File>().length
            : 0;
        if (files == 0) {
          out.writeln('shaders: no bundle written ($pass)');
          return 1;
        }
        out.writeln('shaders: $files bundle files, $pass');
      }
      out.writeln('shaders: ok');
      return 0;
    } finally {
      tmp.deleteSync(recursive: true);
    }
  }
}
