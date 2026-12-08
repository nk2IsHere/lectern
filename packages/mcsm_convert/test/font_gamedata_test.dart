@Tags(['gamedata'])
library;

import 'package:mcsm_convert/mcsm_convert.dart';
import 'package:telltale/telltale.dart';
import 'package:telltale/testing.dart';
import 'package:test/test.dart';

import 'support/gamedata.dart';

void main() {
  final dir = gameDir('s1');
  test('the signpost font: glyph table and A4R4G4B4 pages', () {
    final vfs = GameVfs.mount(GameInstall.open(dir!, seasons: baseProfiles()));
    final c = vfs.allCopies().firstWhere(
      (c) => c.first.name.toLowerCase() == 'mojangbitmap_nofilter.font',
    );
    final f = convertFont(MetaFile.parse(c.first.open(), MetaTypeRegistry.s1));
    expect(f.json['height'], 74);
    expect(f.json['base'], 65);
    expect(f.pages, hasLength(72));
    expect((f.json['pageWidth'], f.json['pageHeight']), (512, 512));
    final glyphs = (f.json['glyphs'] as List).cast<List>();
    expect(glyphs, hasLength(3980));
    // 'A': page 7, (0.6445, 0.7012, 0.9023, 0.9961), 29 × 48 [LOCAL].
    final a = glyphs.firstWhere((g) => g[0] == 0x41);
    expect(a.sublist(1, 3), [7, 15]);
    expect(a[3], closeTo(0.64453125, 1e-9));
    expect(a[9], 29);
    expect(a[10], 48);
    vfs.close();
  }, skip: dir == null ? 'no s1 install' : false);
}
