@Tags(['gamedata'])
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:fmod_bank/fmod_bank.dart';
import 'package:telltale/telltale.dart';
import 'package:telltale/testing.dart';
import 'package:test/test.dart';

import 'support/gamedata.dart';

/// Every metadata chunk of every S1 bank, counted over the install (STDT
/// stays raw here).
const s1Counts = {
  'BEFB': 16647, 'BNKI': 30, 'BUS ': 30166, 'CTRL': 16981, 'CTRO': 28241, //
  'CURV': 16981, 'EVIB': 275, 'EVTB': 9875, 'FMT ': 30, 'GBSB': 10585,
  'IBSB': 9698, 'INST': 17227, 'LCNT': 18366, 'MAP ': 388, 'MBSB': 9876,
  'MODU': 1002, 'MUIB': 791, 'PEFB': 41, 'PLST': 904, 'PMEF': 16688,
  'PMLB': 18366, 'PRIB': 468, 'PRMB': 18366, 'PROP': 18042, 'RBSB': 7,
  'SCEF': 4, 'SEFB': 1465, 'SNAB': 177, 'SNDH': 26, 'SPIB': 113,
  'TLNB': 9875, 'TRNB': 10899, 'TRTL': 10899, 'VCA ': 9, 'WAIB': 15580,
  'WAV ': 12405,
};

/// Index of the first differing byte, or -1.
int firstDiff(Uint8List a, Uint8List b) {
  final n = a.length < b.length ? a.length : b.length;
  for (var i = 0; i < n; i++) {
    if (a[i] != b[i]) return i;
  }
  return a.length == b.length ? -1 : n;
}

void main() {
  for (final season in ['s1', 's2']) {
    final dir = gameDir(season);
    test(
      '$season: every bank decodes every metadata chunk and rebuilds byte-exact',
      () {
        final vfs = GameVfs.mount(
          GameInstall.open(dir!, seasons: baseProfiles()),
        );
        addTearDown(vfs.close);
        final banks = [
          for (final c in vfs.allCopies())
            if (c.first.name.toLowerCase().endsWith('.bank')) c.first.name,
        ]..sort();
        expect(banks, isNotEmpty);
        final counts = <String, int>{};
        final versions = <int>{};
        for (final name in banks) {
          final e = vfs.resolve(name)!;
          final src = e.open().read(0, e.entry.size);
          final BankModel m;
          try {
            m = BankModel.parse(src);
          } on FormatException catch (x) {
            fail('$name: ${x.message}');
          }
          versions.add(m.version);
          expect(firstDiff(m.toBytes(), src), -1, reason: name);
          // model.json is lossless for records: JSON text → writer gives the same bytes.
          void viaJson(BankNode n) {
            switch (n) {
              case BankList():
                n.children.forEach(viaJson);
              case BankRecord():
                final layout = chunkLayout(n.id, m.version)!;
                final w = RecordWriter(m.version, n.id);
                final back =
                    jsonDecode(jsonEncode(n.record)) as Map<String, Object?>;
                if (firstDiff(
                      w.write(layout, back),
                      w.write(layout, n.record),
                    ) !=
                    -1) {
                  fail('$name: ${n.id} ${n.record['guid']} differs after JSON');
                }
              case BankRaw():
            }
          }

          m.children.forEach(viaJson);
          m.recordCounts().forEach((k, v) => counts[k] = (counts[k] ?? 0) + v);
        }
        if (season == 's1') {
          expect(banks, hasLength(30));
          expect(versions, {0x3F});
          expect(counts, s1Counts);
        } else {
          expect(versions, {0x58});
          print('s2: ${banks.length} banks, records $counts');
        }
      },
      skip: dir == null ? 'no $season install' : false,
    );
  }
}
