// The converted textures are KTX2 files alone (the KTX2-only design in
// docs/superpowers/specs). This test reads the code of every package, app,
// mod and tool and fails on a path to a texture PNG, a font page PNG or a
// PNG decode outside the places that read a mod's own art or migrate old
// folders.
import 'dart:io';

import 'package:test/test.dart';

/// The files that may name a texture PNG: the lookup of a mod's art, the
/// image decode of the UI and the migration that removes the PNGs.
const _allowed = {
  'packages/mcsm_paths/lib/src/texture_files.dart',
  'packages/mcsm_ui/lib/src/theme/texture_image.dart',
  'tools/mcsm/lib/src/game/game_rewrite_ktx2.dart',
};

final _checks = <(String, RegExp)>[
  ('a path to a texture PNG', RegExp(r'''textures/[^'"\s]*\.png''')),
  ('a path to a font page PNG', RegExp(r'''fonts/[^'"\s]*\.png''')),
  ('a PNG decode', RegExp(r'instantiateImageCodec|decodeImageFromList')),
];

void main() {
  test('no code reads a converted texture as a PNG', () {
    final repo = _repo();
    final roots = [
      for (final top in ['packages', 'apps', 'mods', 'tools'])
        if (Directory('$repo/$top').existsSync()) Directory('$repo/$top'),
    ];
    final found = <String>[];
    for (final root in roots) {
      for (final f in root.listSync(recursive: true).whereType<File>()) {
        final rel = f.path.substring(repo.length + 1).replaceAll(r'\', '/');
        if (!rel.endsWith('.dart') ||
            !rel.contains('/lib/') ||
            rel.contains('/.dart_tool/') ||
            _allowed.contains(rel)) {
          continue;
        }
        final lines = f.readAsLinesSync();
        for (var i = 0; i < lines.length; i++) {
          final line = lines[i];
          if (line.trimLeft().startsWith('//')) continue;
          for (final (what, re) in _checks) {
            if (re.hasMatch(line)) found.add('$rel:${i + 1}: $what');
          }
        }
      }
    }
    expect(found, isEmpty);
  });
}

String _repo() {
  var d = Directory.current.absolute;
  while (!File('${d.path}/CLAUDE.md').existsSync()) {
    if (d.parent.path == d.path) throw StateError('no repository above');
    d = d.parent;
  }
  return d.path;
}
