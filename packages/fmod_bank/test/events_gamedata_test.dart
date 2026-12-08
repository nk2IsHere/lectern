@Tags(['gamedata'])
library;

import 'package:fmod_bank/fmod_bank.dart';
import 'package:telltale/telltale.dart';
import 'package:telltale/testing.dart';
import 'package:test/test.dart';

import 'support/gamedata.dart';

void main() {
  for (final season in ['s1', 's2']) {
    final dir = gameDir(season);
    test('$season: every event of every bank resolves with no problems', () {
      final vfs = GameVfs.mount(
        GameInstall.open(dir!, seasons: baseProfiles()),
      );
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
      final returns = <String, int>{}, paramTypes = <String, int>{};
      Map<String, int>? masterMixer;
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
        // No mixer bus feeds an event's master track: those are the event's.
        final masters = {
          for (final ev in r.events) (ev['masterTrack'] as Map)['guid'],
        };
        final mixerBuses = (r.mixer['buses'] as List).cast<Map>();
        expect(
          mixerBuses.where((b) => masters.contains(b['output'])),
          isEmpty,
          reason: name,
        );
        for (final ev in r.events) {
          final n = (ev['returns'] as List).length;
          if (n > 0) returns[name] = (returns[name] ?? 0) + n;
        }
        for (final b in [
          ...mixerBuses,
          for (final ev in r.events)
            for (final k in const ['masterTrack', 'inputBus'])
              if (ev[k] case final Map m) m,
          for (final ev in r.events)
            for (final k in const ['tracks', 'returns'])
              ...(ev[k] as List).cast<Map>(),
        ]) {
          for (final fx in (b['effects'] as List? ?? const []).cast<Map>()) {
            for (final p
                in (fx['parameters'] as List? ?? const []).cast<Map>()) {
              final key =
                  '${p['type']}:${(p['value'] ?? p['data']).runtimeType}';
              paramTypes[key] = (paramTypes[key] ?? 0) + 1;
            }
          }
        }
        if (name == 'Master Bank.bank') {
          final m = masterMixer = {
            'vcas': (r.mixer['vcas'] as List).length,
            'sidechains': (r.mixer['sidechains'] as List).length,
          };
          for (final b in mixerBuses) {
            m.update(b['kind'] as String, (n) => n + 1, ifAbsent: () => 1);
          }
        }
        r.instrumentKinds.forEach((k, v) => kinds[k] = (kinds[k] ?? 0) + v);
      }
      // FMOD_DSP_PARAMETER_TYPE: FLOAT 0, INT 1, BOOL 2, DATA 3.
      expect(paramTypes.keys.map((k) => k.split(':')[1]).toSet(), {
        'double',
        'int',
        'bool',
        'String',
      }, reason: '$paramTypes');
      expect(
        [
          for (final k in paramTypes.keys)
            if (k.startsWith('1:')) k,
        ],
        ['1:int'],
        reason: '$paramTypes',
      );
      if (season == 's1') {
        // Echo returns of sfx_bigGhast_moan/_scream (101) and three in 102.
        expect(returns, {'101.bank': 2, '102.bank': 3});
        expect(masterMixer, {
          'GBUS': 84,
          'RBUS': 2,
          'MBUS': 1,
          'vcas': 9,
          'sidechains': 4,
        });
        // The S1 install's tally of event and instrument kinds.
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
        expect(returns, isEmpty);
        print('s2 tally $tally; instruments $kinds; master mixer $masterMixer');
      }
    }, skip: dir == null ? 'no $season install' : false);
  }
}
