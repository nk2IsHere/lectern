@Tags(['gamedata'])
library;

import 'package:mcsm_convert/mcsm_convert.dart';
import 'package:prismarine_assets/prismarine_assets.dart' show readKtx2;
import 'package:telltale/telltale.dart';
import 'package:telltale/testing.dart';
import 'package:test/test.dart';

import 'support/gamedata.dart';

void main() {
  final dir = gameDir('s1');
  test('every 25th S1 texture converts; sizes and descriptions sane', () {
    final vfs = GameVfs.mount(GameInstall.open(dir!, seasons: baseProfiles()));
    final reg = MetaTypeRegistry.s1;
    final winners = [
      for (final c in vfs.allCopies())
        if (c.first.name.toLowerCase().endsWith('.d3dtx')) c.first,
    ]..sort((a, b) => a.name.compareTo(b.name));
    final failures = <String>[];
    var n = 0;
    for (var i = 0; i < winners.length; i += 25) {
      n++;
      try {
        final t = TextureInfo.fromMeta(MetaFile.parse(winners[i].open(), reg));
        final k = readKtx2(textureKtx2File(t));
        expect(textureSidecar(t)['width'], t.width);
        expect((k.width, k.height), (t.width, t.height));
        decodeTextureLevel(t, t.topMip(), t.width, t.height);
      } on TelltaleFormatError catch (e) {
        failures.add('${winners[i].name}: ${e.message}');
      }
    }
    print(
      'textures: $n converted, ${failures.length} failed\n  ${failures.take(10).join('\n  ')}',
    );
    expect(failures, isEmpty);
    vfs.close();
  }, skip: dir == null ? 'no s1 install' : false);
}
