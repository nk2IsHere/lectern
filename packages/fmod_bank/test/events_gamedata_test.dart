@Tags(['gamedata'])
library;

import 'package:fmod_bank/fmod_bank.dart';
import 'package:telltale/telltale.dart';
import 'package:test/test.dart';

import 'support/gamedata.dart';

void main() {
  for (final season in ['s1', 's2']) {
    final dir = gameDir(season);
    test('$season: every event of every bank resolves with no problems', () {
      final vfs = GameVfs.mount(GameInstall.open(dir!));
      addTearDown(vfs.close);
      final strings = () {
        final e = vfs.resolve('Master Bank.strings.bank')!;
        return FevBank.parse(e.open().read(0, e.entry.size)).strings!;
      }();
      final banks = [
        for (final c in vfs.allCopies())
          if (c.first.name.toLowerCase().endsWith('.bank')) c.first.name,
      ]..sort();
      final tally = <String, int>{}, kinds = <String, int>{};
      for (final name in banks) {
        final e = vfs.resolve(name)!;
        final bytes = e.open().read(0, e.entry.size);
        final r = resolveEvents(
          BankModel.parse(bytes),
          pathOf: strings.pathOf,
          samples: FevBank.parse(bytes).fsb?.samples,
        );
        expect(
          r.problems.take(5),
          isEmpty,
          reason: '$name: ${r.problems.length} problems',
        );
        r.tally.forEach((k, v) => tally[k] = (tally[k] ?? 0) + v);
        r.instrumentKinds.forEach((k, v) => kinds[k] = (kinds[k] ?? 0) + v);
      }
      if (season == 's1') {
        // research/2026-10-10/audio/fev/summary_s1.txt
        expect(tally, {
          'event|no_instruments': 8,
          'event|programmer': 6,
          'event|waveforms': 8929,
          'event|waveforms+programmer': 461,
          'nested|no_instruments': 16,
          'nested|waveforms': 208,
          'snapshot|no_instruments': 177,
          'unnamed|waveforms': 69,
          'unnamed|waveforms+programmer': 1,
        });
        expect(kinds, {
          'single': 15580,
          'multi': 791,
          'scatterer': 113,
          'programmer': 468,
          'event': 275,
        });
      } else {
        print('s2 tally $tally; instruments $kinds');
      }
    }, skip: dir == null ? 'no $season install' : false);
  }
}
