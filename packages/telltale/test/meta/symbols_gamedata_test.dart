@Tags(['gamedata'])
library;

import 'package:telltale/telltale.dart';
import 'package:telltale/testing.dart';
import 'package:test/test.dart';

import '../support/gamedata.dart';

void main() {
  for (final season in ['s1', 's2']) {
    final dir = gameDir(season);
    test(
      '$season: symbol table from the exe resolves class tables of sampled meta files',
      () {
        final inst = GameInstall.open(dir!, seasons: baseProfiles());
        final symbols = SymbolTable.fromExecutable(inst.readExecutable());
        final v = GameVfs.mount(inst);
        final unresolved = <int>{}, seen = <int>{};
        var files = 0;
        for (final copies in v.allCopies()) {
          if (files >= 3000) break;
          final c = copies.first;
          final head = c.open().read(
            0,
            c.entry.size < sniffHeadLength ? c.entry.size : sniffHeadLength,
          );
          if (!sniff(head).startsWith('meta:MSV')) continue;
          files++;
          for (final ref in parseMetaHeader(c.open()).classes) {
            if (seen.add(ref.typeCrc) && symbols.lookup(ref.typeCrc) == null) {
              unresolved.add(ref.typeCrc);
            }
          }
        }
        print(
          '$season: ${symbols.length} symbols, ${seen.length} class hashes, '
          '${unresolved.length} unresolved: '
          '${unresolved.map(hex64).take(20).toList()}',
        );
        expect(unresolved.length, lessThanOrEqualTo(seen.length ~/ 50));
        v.close();
      },
      skip: dir == null ? 'no $season install' : false,
    );
  }
}
