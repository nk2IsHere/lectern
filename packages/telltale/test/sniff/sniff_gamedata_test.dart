@Tags(['gamedata'])
library;

import 'package:telltale/telltale.dart';
import 'package:telltale/testing.dart';
import 'package:test/test.dart';

import '../support/gamedata.dart';

void main() {
  for (final (season, codec, meta) in [
    ('s1', 'fsb5:mpeg', 'meta:MSV5'),
    ('s2', 'fsb5:vorbis', 'meta:MSV6'),
  ]) {
    final dir = gameDir(season);
    test('$season: voice .wav are $codec; .anm are $meta', () {
      final v = GameVfs.mount(GameInstall.open(dir!, seasons: baseProfiles()));
      var wav = 0, anm = 0;
      for (final copies in v.allCopies()) {
        final c = copies.first;
        final n = c.name.toLowerCase();
        String kind() => sniff(
          c.open().read(
            0,
            c.entry.size < sniffHeadLength ? c.entry.size : sniffHeadLength,
          ),
        );
        if (wav < 200 && n.endsWith('.wav')) {
          expect(kind(), codec, reason: n);
          wav++;
        } else if (anm < 200 && n.endsWith('.anm')) {
          expect(kind(), meta, reason: n);
          anm++;
        }
      }
      expect(wav, 200);
      expect(anm, 200);
      v.close();
    }, skip: dir == null ? 'no $season install' : false);
  }
}
