@Tags(['gamedata'])
library;

import 'package:telltale/telltale.dart';
import 'package:telltale/testing.dart';
import 'package:test/test.dart';

import '../support/gamedata.dart';

void main() {
  for (final season in ['s1', 's2']) {
    final dir = gameDir(season);
    group(season, () {
      test('profile detected', () {
        expect(
          GameInstall.open(dir!, seasons: baseProfiles()).profile.season,
          season,
        );
      });

      test(
        'every archive (incl. ECTT) opens, TTA4 parses, integrity holds',
        () {
          final inst = GameInstall.open(dir!, seasons: baseProfiles());
          for (final p in inst.archivePaths()) {
            final a = inst.openArchive(p);
            expect(a.checkIntegrity(), isEmpty, reason: p);
            a.close();
          }
        },
      );

      test('wrong season key is a TelltaleFormatError', () {
        final inst = GameInstall.open(dir!, seasons: baseProfiles());
        final other = (season == 's1' ? baseProfile('s2') : baseProfile('s1'))
            .newCipher();
        final ectt = inst.archivePaths().firstWhere((p) {
          final f = FileByteSource.open(p);
          final k = containerKindOf(f);
          f.close();
          return k == ContainerKind.ectt;
        });
        expect(
          () => Tta4Archive.parse(
            openContainer(FileByteSource.open(ectt), decrypt: other.decrypt),
          ),
          throwsA(isA<TelltaleFormatError>()),
        );
      });
    }, skip: dir == null ? 'no $season install' : false);
  }
}
