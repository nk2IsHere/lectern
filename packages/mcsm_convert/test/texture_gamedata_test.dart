@Tags(['gamedata'])
library;

import 'dart:io';
import 'package:mcsm_convert/mcsm_convert.dart';
import 'package:telltale/telltale.dart';
import 'package:test/test.dart';
import 'support/gamedata.dart';

void main() {
  final dir = gameDir('s1');
  test('every 25th S1 texture converts; sizes and sidecars sane', () {
    final vfs = GameVfs.mount(GameInstall.open(dir!));
    final reg = MetaTypeRegistry.s1;
    final winners = [
      for (final c in vfs.allCopies())
        if (c.first.name.toLowerCase().endsWith('.d3dtx')) c.first,
    ]..sort((a, b) => a.name.compareTo(b.name));
    final failures = <String>[];
    var n = 0;
    final outDir = Directory.systemTemp.createTempSync('tex');
    for (var i = 0; i < winners.length; i += 25) {
      n++;
      try {
        final t = TextureInfo.fromMeta(MetaFile.parse(winners[i].open(), reg));
        final c = convertTexture(t);
        expect(c.sidecar['width'], t.width);
        if (n <= 5) {
          File('${outDir.path}/${winners[i].name}.png').writeAsBytesSync(c.png);
        }
      } on TelltaleFormatError catch (e) {
        failures.add('${winners[i].name}: ${e.message}');
      }
    }
    print(
      'textures: $n converted, ${failures.length} failed; samples in ${outDir.path}\n  ${failures.take(10).join('\n  ')}',
    );
    expect(failures, isEmpty);
    vfs.close();
  }, skip: dir == null ? 'no s1 install' : false);
}
