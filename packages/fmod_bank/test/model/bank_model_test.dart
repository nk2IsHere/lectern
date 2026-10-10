import 'dart:typed_data';

import 'package:fmod_bank/fmod_bank.dart';
import 'package:test/test.dart';

import '../support/fev_writer.dart';
import '../support/fsb5_writer.dart';

void main() {
  const v = 0x3F;
  const g1 = '11111111-0000-0000-0000-000000000001';
  const g2 = '22222222-0000-0000-0000-000000000002';
  final fsb = writeFsb5(
    codec: 15,
    samples: [
      (
        rate: 48000,
        channels: 1,
        numSamples: 64,
        data: Uint8List(32),
        chunks: const [],
        name: 'a',
      ),
    ],
  );

  Uint8List event(int version, {List<Uint8List>? children}) => list(
    'EVNT',
    children ??
        [
          record('EVTB', version, {'guid': g1}),
          collection('PRPS', [
            record('PROP', version, {'index': 4}),
          ]),
        ],
  );

  Uint8List bank({
    int version = v,
    List<Uint8List>? events,
    List<Uint8List> extra = const [],
    Uint8List? lcnt,
    Uint8List? efis,
  }) => bankBytes(
    [
      record('BNKI', version, {'guid': g2}),
      if (lcnt == null)
        collection('EVTS', events ?? [event(version)])
      else
        list('EVTS', [
          lcnt,
          ...events ?? [event(version)],
        ]),
      collection('WAVS', [
        record('WAV ', version, {'guid': g2, 'subsoundIndex': 0}),
      ]),
      efis ?? list('EFIS', const []),
      ...extra,
    ],
    version: version,
    fsb: fsb,
  );

  test('a bank round-trips byte-exact; records counted; JSON tree', () {
    final b = bank();
    final m = BankModel.parse(b);
    expect(m.version, v);
    expect(m.compatVersion, 0x3B);
    expect(m.toBytes(), b);
    expect(m.recordCounts(), {
      'FMT ': 1,
      'BNKI': 1,
      'LCNT': 3,
      'EVTB': 1,
      'PROP': 1,
      'WAV ': 1,
      'SNDH': 1,
    });
    final e = m.collection('EVTS').single as BankList;
    expect(e.type, 'EVNT');
    expect((e.children.first as BankRecord).record['guid'], g1);
    final tree = m.toJson()['tree'] as List;
    expect(tree.first, {
      'chunk': 'FMT ',
      'record': {'fileVersion': 63, 'compatVersion': 59},
    });
    expect(tree.last, {'chunk': 'SND ', 'size': isPositive});
  });

  test('S2 version 0x58 round-trips too', () {
    final b = bank(version: 0x58);
    expect(BankModel.parse(b).toBytes(), b);
  });

  void fails(Uint8List b, String needle) => expect(
    () => BankModel.parse(b),
    throwsA(
      isA<FormatException>().having((e) => e.message, 'm', contains(needle)),
    ),
  );

  test('an unsupported version fails, naming it', () {
    final b = bankBytes([
      record('BNKI', v, {'guid': g2}),
    ]);
    b.buffer.asByteData().setUint32(20, 0x40, Endian.little); // FMT fileVersion
    fails(b, '0x40');
  });

  test('LCNT must equal the item count', () {
    fails(bank(lcnt: record('LCNT', v, {'count': 2})), 'LCNT 2');
  });

  test('item children must be in the known order', () {
    fails(
      bank(
        events: [
          event(
            v,
            children: [
              collection('PRPS', const []),
              record('EVTB', v, {'guid': g1}),
            ],
          ),
        ],
      ),
      'LIST(EVNT) children',
    );
  });

  test('an unknown PROJ chunk fails', () {
    fails(
      bank(
        extra: [
          chunk('ABCD', const [1, 2]),
        ],
      ),
      'ABCD',
    );
  });

  test('a non-zero pad byte fails', () {
    final pefb = record('PEFB', v, {'plugin': 'ab', 'name': ''});
    expect(pefb.length.isOdd, isFalse); // body 27 bytes + pad
    pefb[pefb.length - 1] = 1;
    final peff = list('PEFF', [
      pefb,
      record('PMEF', v),
      collection('PRPS', const []),
    ]);
    fails(
      bank(
        extra: [
          collection('PEFX', [peff]),
        ],
      ),
      'pad byte',
    );
  });

  test('a non-empty collection that is never decoded fails', () {
    fails(
      bank(efis: collection('EFIS', [list('FEIT', const [])])),
      'not empty',
    );
  });

  test('SND padding before the FSB5 must be zero', () {
    final b = bank();
    final m = BankModel.parse(b);
    final sndBody = b.length - (m.children.last as BankRaw).body.length;
    final fsbAt =
        (m.project.children
                        .whereType<BankRecord>()
                        .singleWhere((r) => r.id == 'SNDH')
                        .record['sounds']
                    as List)
                .single['offset']
            as int;
    expect(fsbAt, greaterThan(sndBody)); // padding exists in this fixture
    b[sndBody] = 1;
    fails(b, 'SND padding');
  });

  test('a non-canonical encoding (long-form length) is rejected', () {
    // PEFB: guid, layout, plugin "ab" with a long-form X16 length, name "", bypass.
    final body = [
      ...Uint8List(16),
      ...u32(0),
      0x02,
      0x80,
      0x00,
      0x00,
      0x61,
      0x62,
      0,
      0,
      0, //
    ];
    final peff = list('PEFF', [
      chunk('PEFB', body),
      record('PMEF', v),
      collection('PRPS', const []),
    ]);
    fails(
      bank(
        extra: [
          collection('PEFX', [peff]),
        ],
      ),
      'not canonical',
    );
  });

  test('a repeated PROJ chunk or collection is rejected', () {
    fails(
      bank(
        extra: [
          collection('WAVS', [
            record('WAV ', v, {'guid': g1}),
          ]),
        ],
      ),
      'repeated',
    );
  });

  test('truncated input is a FormatException, not a RangeError', () {
    final b = bank();
    fails(Uint8List.sublistView(b, 0, b.length - 1), 'RIFF size');
    final cut = Uint8List.fromList(b)
      ..buffer.asByteData().setUint32(4, b.length - 8 - 1, Endian.little);
    expect(
      () => BankModel.parse(Uint8List.sublistView(cut, 0, b.length - 1)),
      throwsFormatException,
    );
  });
}
