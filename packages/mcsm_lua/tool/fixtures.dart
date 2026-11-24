// Compiles our own fixture programs (test/fixtures/*.lua) with the reference
// oracle's luac, MCSM_LUA52F, else <data>/tools/lua52f.
import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';

void main() {
  final oracle =
      Platform.environment['MCSM_LUA52F'] ?? mcsmPath('tools/lua52f');
  final fixtures = Directory(
    '${File(Platform.script.toFilePath()).parent.parent.path}/test/fixtures',
  );
  for (final f in fixtures.listSync().whereType<File>()) {
    final name = f.uri.pathSegments.last;
    if (!name.endsWith('.lua')) continue;
    // luac writes the file name into the chunk, so it gets the bare name.
    final r = Process.runSync('$oracle/luac52f', [
      '-o',
      '${name.substring(0, name.length - 4)}.luac',
      name,
    ], workingDirectory: fixtures.path);
    if (r.exitCode != 0) {
      stderr.write('fixtures: ${f.path}\n${r.stderr}');
      exit(1);
    }
  }
}
