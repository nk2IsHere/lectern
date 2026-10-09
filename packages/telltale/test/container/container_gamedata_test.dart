@Tags(['gamedata'])
library;

import 'package:telltale/telltale.dart';
import 'package:test/test.dart';
import '../support/gamedata.dart';

void main() {
  for (final season in ['s1', 's2']) {
    final dir = gameDir(season);
    test(
      '$season: every NCTT/ZCTT archive opens and its stream starts with 4ATT',
      () {
        for (final f in archivesOf(dir!)) {
          final file = FileByteSource.open(f.path);
          if (containerKindOf(file) == ContainerKind.ectt) {
            file.close();
            continue;
          }
          final c = openContainer(file);
          expect(String.fromCharCodes(c.read(0, 4)), '4ATT', reason: f.path);
          c.close();
        }
      },
      skip: dir == null ? 'no $season install' : false,
    );
  }
}
