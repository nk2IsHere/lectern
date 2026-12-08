@Tags(['gamedata'])
library;

import 'package:telltale/telltale.dart';
import 'package:telltale/testing.dart';
import 'package:test/test.dart';

import '../support/gamedata.dart';

/// S2's classes beyond the narrative ones: material props, compressed
/// animations, blend graphs, the dialog settings, the language lookup map
/// and the preload packages round-trip byte for byte, and every sampled
/// CSPK2 value decodes (formats/s2/, formats/telltale/visual/animation.md).
void main() {
  final dir = gameDir('s2');
  final reg = MetaTypeRegistry.s2;
  late GameVfs vfs;
  setUpAll(() {
    // Without an install the tests skip and this does nothing.
    if (dir == null) return;
    vfs = GameVfs.mount(GameInstall.open(dir, seasons: baseProfiles()));
  });
  tearDownAll(() {
    // Without an install the tests skip and this does nothing.
    if (dir == null) return;
    vfs.close();
  });

  for (final (ext, every) in [
    ('prop', 5),
    ('anm', 25),
    ('bgh', 1),
    ('dss', 1),
    ('llm', 1),
    ('scene', 1),
    ('preloadpackagerts', 10),
    ('preloadpackagertd', 5),
  ]) {
    test('$ext: parse and byte round-trip', () {
      final winners = [
        for (final c in vfs.allCopies())
          if (c.first.name.toLowerCase().endsWith('.$ext')) c.first,
      ]..sort((a, b) => a.name.compareTo(b.name));
      final failures = <String>[];
      var n = 0;
      for (var i = 0; i < winners.length; i += every) {
        final c = winners[i];
        n++;
        try {
          final src = c.open();
          final f = MetaFile.parse(src, reg);
          if (!_eq(f.toBytes(), src.read(0, c.entry.size))) {
            failures.add('${c.name}: round-trip differs');
          }
          if (ext == 'anm') AnimationData.fromMeta(f);
        } on TelltaleFormatError catch (e) {
          failures.add('${c.name}: ${e.message}');
        }
      }
      expect(n, greaterThan(0));
      expect(failures, isEmpty);
    }, skip: dir == null ? 'no s2 install' : false);
  }
}

bool _eq(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
