// lectern_mod is under the MIT licence, so that the author of a mod chooses
// the licence of the mod. Every package of Lectern beside it is under the GPL,
// and a mod would fall under that by one import.
import 'dart:io';

import 'package:test/test.dart';

/// The packages that lectern_mod may use. All are under free licences without
/// a condition for the programs that use them.
const _allowed = {
  'ffi',
  'lectern_mod',
  'prismarine_frame',
  'prismarine_math',
  'prismarine_programs',
  'prismarine_snap',
};

void main() {
  test('the licence is the MIT one', () {
    expect(
      File('LICENSE').readAsStringSync(),
      startsWith('MIT License\n\nCopyright (c) 2026 The Lectern authors\n'),
    );
  });

  test('the code uses no package of Lectern', () {
    final uses = RegExp(
      r'''^\s*(?:import|export|part)\s+'([^']+)''',
      multiLine: true,
    );
    for (final f in Directory('lib').listSync(recursive: true)) {
      if (f is! File || !f.path.endsWith('.dart')) continue;
      for (final m in uses.allMatches(f.readAsStringSync())) {
        final to = m[1]!;
        if (to.startsWith('dart:')) continue;
        if (to.startsWith('package:')) {
          final name = to.substring(8).split('/').first;
          expect(_allowed, contains(name), reason: '${f.path} uses $to');
          continue;
        }
        // A path must not leave the package either.
        final at = f.absolute.uri.resolve(to).toFilePath();
        expect(at, startsWith(Directory('lib').absolute.path), reason: f.path);
      }
    }
  });

  test('the pubspec names no other package', () {
    final lines = File('pubspec.yaml').readAsLinesSync();
    final from = lines.indexOf('dependencies:');
    final to = lines.indexOf('dev_dependencies:');
    final names = [
      for (final l in lines.sublist(from + 1, to))
        if (RegExp(r'^  (\w+):').firstMatch(l) case final m?) m[1],
    ];
    expect(names, isNotEmpty);
    expect(_allowed, containsAll(names));
  });
}
