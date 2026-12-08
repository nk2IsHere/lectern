@Tags(['gamedata'])
library;

import 'package:telltale/telltale.dart';
import 'package:telltale/testing.dart';
import 'package:test/test.dart';

import '../support/gamedata.dart';

void main() {
  final dir = gameDir('s1');
  final reg = MetaTypeRegistry.s1;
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

  (int, List<String>) sweep(String ext, {int every = 1}) {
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
        final original = src.read(0, c.entry.size);
        final f = MetaFile.parse(src, reg);
        if (!_eq(f.toBytes(), original)) {
          failures.add('${c.name}: round-trip differs');
        }
      } on TelltaleFormatError catch (e) {
        failures.add('${c.name}: ${e.message}');
      }
    }
    print(
      '$ext: $n parsed, ${failures.length} failures${failures.isEmpty ? '' : '\n  ${failures.take(10).join('\n  ')}'}',
    );
    return (n, failures);
  }

  for (final (ext, every, maxFailures) in [
    ('scene', 1, 0),
    ('wbox', 1, 0),
    ('dlog', 1, 0),
    ('landb', 3, 0),
    ('prop', 10, 2),
    ('chore', 20, 0),
    ('skl', 1, 0),
    ('d3dtx', 20, 0),
    ('d3dmesh', 20, 0),
    ('anm', 10, 0),
    // The ParticleProperties tail codec.
    ('particle', 1, 0),
    ('sprite', 1, 0),
    // Event stores and their flushed pages (the generated choice logs);
    // generatedLog105A_Page1546.epage's default section is compressed (ZCTT,
    // size flag 0x80000000).
    ('estore', 1, 0),
    ('epage', 1, 0),
  ]) {
    test('$ext: block-exact parse and byte round-trip', () {
      final (n, failures) = sweep(ext, every: every);
      expect(n, greaterThan(0));
      expect(
        failures.length,
        lessThanOrEqualTo(maxFailures),
        reason: failures.join('\n'),
      );
    }, skip: dir == null ? 'no s1 install' : false);
  }
  _unnamed(() => vfs, reg, dir == null ? 'no s1 install' : false);
}

// The one S1 file with a class no descriptor names (unnamed_types.dart).
void _unnamed(GameVfs Function() vfs, MetaTypeRegistry reg, Object? skip) {
  test('portalNetwork_16: the unnamed value class parses and round-trips', () {
    const name = 'env_labMesaUnderground_cs_portalNetwork_16.chore';
    final c = vfs().copies(name).first;
    final src = c.open();
    final original = src.read(0, c.entry.size);
    final f = MetaFile.parse(src, reg);
    expect(_eq(f.toBytes(), original), isTrue);
    expect(reg.typeNameOf(0x691c7ae3b992f499), 'Unnamed_691c7ae3b992f499');
    expect(reg.crcOfType('Unnamed_691c7ae3b992f499'), 0x691c7ae3b992f499);
  }, skip: skip);
}

bool _eq(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
