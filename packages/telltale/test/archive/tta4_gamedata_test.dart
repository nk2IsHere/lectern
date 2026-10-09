@Tags(['gamedata'])
library;

import 'package:telltale/telltale.dart';
import 'package:test/test.dart';
import '../support/gamedata.dart';

void main() {
  for (final season in ['s1', 's2']) {
    final dir = gameDir(season);
    test('$season: every NCTT/ZCTT table parses and passes integrity', () {
      for (final f in archivesOf(dir!)) {
        final file = FileByteSource.open(f.path);
        if (containerKindOf(file) == ContainerKind.ectt) {
          file.close();
          continue;
        }
        final a = Tta4Archive.parse(openContainer(file));
        expect(a.entries, isNotEmpty, reason: f.path);
        expect(a.checkIntegrity(), isEmpty, reason: f.path);
        a.close();
      }
    }, skip: dir == null ? 'no $season install' : false);
  }
}
