import 'dart:convert';
import 'dart:typed_data';

import 'package:fmod_bank/fmod_bank.dart';
import 'package:test/test.dart';

Uint8List bytes(List<int> b) => Uint8List.fromList(b);

void main() {
  const box = [
    P('instrument', Prim.guid),
    P('start', Prim.u32),
    P('length', Prim.u32),
  ];
  final layout = <Field>[
    const P('guid', Prim.guid),
    const P('flag', Prim.b8),
    const P('gated', Prim.i32, since: 0x40),
    const P('old', Prim.u16, until: 0x40),
    const Sized('routable', [P('output', Prim.guid), P('mask', Prim.u32)]),
    const FixedList('boxes', box),
    const FixedList('ids', [P('', Prim.guid)]),
    const VersionedList('names', [
      P('name', Prim.string),
      P('value', Prim.f32),
    ]),
    const P('type', Prim.i32),
    const Switch('type', {
      1: [P('amount', Prim.f32)],
      2: [Blob('data')],
    }),
  ];
  final g = '01234567-89ab-cdef-0123-456789abcdef';
  final record = <String, Object?>{
    'guid': g,
    'flag': true,
    'old': 7,
    'routable': {'output': g, 'mask': 3},
    'boxes': [
      {'instrument': g, 'start': 10, 'length': 20},
    ],
    'ids': [g, g],
    'names': [
      {'name': 'IgnorePlayerOrigin', 'value': 1.0},
    ],
    'type': 2,
    'data': '00ff10',
  };

  test('writer then reader round-trips a record at a version', () {
    final b = RecordWriter(0x3F, 't').write(layout, record);
    expect(RecordReader(b, 0x3F, 't').read(layout), record);
    expect(
      RecordWriter(
        0x3F,
        't',
      ).write(layout, RecordReader(b, 0x3F, 't').read(layout)),
      b,
    );
  });

  test('gates pick fields by version', () {
    final at58 = {...record}..remove('old');
    at58['gated'] = -5;
    final b = RecordWriter(0x58, 't').write(layout, at58);
    expect(RecordReader(b, 0x58, 't').read(layout), at58);
  });

  test('guid bytes are Windows layout', () {
    expect(guidBytesOf('01234567-89ab-cdef-0123-456789abcdef'), [
      0x67, 0x45, 0x23, 0x01, 0xab, 0x89, 0xef, 0xcd, //
      0x01, 0x23, 0x45, 0x67, 0x89, 0xab, 0xcd, 0xef,
    ]);
  });

  test('non-finite and negative-zero f32 keep their bits', () {
    const f = [P('v', Prim.f32)];
    for (final bits in [
      0x7fc00001,
      0xff800000,
      0x7f800000,
      0x80000000,
      0x3f800000,
    ]) {
      final b = Uint8List(4)
        ..buffer.asByteData().setUint32(0, bits, Endian.little);
      final r = RecordReader(b, 0x3F, 't').read(f);
      expect(
        RecordWriter(0x3F, 't').write(f, r),
        b,
        reason: bits.toRadixString(16),
      );
    }
    final nan = Uint8List(4)
      ..buffer.asByteData().setUint32(0, 0x7fc00001, Endian.little);
    expect(RecordReader(nan, 0x3F, 't').read(f), {'v': 'f32:7fc00001'});
  });

  test('f32 edge values survive JSON text between reader and writer', () {
    const f = [P('v', Prim.f32)];
    for (final bits in [
      0x7fc00001,
      0x7f800001,
      0xff800000,
      0x80000000,
      0x00000001,
      0x7f7fffff,
    ]) {
      final b = Uint8List(4)
        ..buffer.asByteData().setUint32(0, bits, Endian.little);
      final json = jsonDecode(jsonEncode(RecordReader(b, 0x3F, 't').read(f)));
      expect(
        RecordWriter(0x3F, 't').write(f, json as Map<String, Object?>),
        b,
        reason: bits.toRadixString(16),
      );
    }
  });

  test('X16 long form counts', () {
    const f = [Blob('data')];
    final r = {'data': 'ab' * 0x8001};
    final b = RecordWriter(0x3F, 't').write(f, r);
    expect(b.sublist(0, 4), [0x01, 0x80, 0x01, 0x00]);
    expect(RecordReader(b, 0x3F, 't').read(f), r);
  });

  group('malformed input is a FormatException naming the chunk', () {
    void bad(List<Field> f, List<int> b, String needle) => expect(
      () => RecordReader(bytes(b), 0x3F, 'EVTB@12').read(f),
      throwsA(
        isA<FormatException>().having(
          (e) => e.message,
          'm',
          allOf(contains('EVTB@12'), contains(needle)),
        ),
      ),
    );
    test('overrun', () => bad(const [P('a', Prim.u32)], [1, 2], 'overruns'));
    test(
      'left-over bytes',
      () => bad(const [P('a', Prim.u8)], [1, 2], 'left over'),
    );
    test(
      'bool other than 0/1',
      () => bad(const [P('a', Prim.b8)], [2], 'bool'),
    );
    test(
      'fixed list without flag bit',
      () => bad(
        const [
          FixedList('l', [P('', Prim.u32)]),
        ],
        [2, 0, 4, 0, 1, 0, 0, 0],
        'fixed list',
      ),
    );
    test(
      'element size mismatch',
      () => bad(
        const [
          FixedList('l', [P('', Prim.u32)]),
        ],
        [3, 0, 5, 0, 1, 0, 0, 0, 0],
        'element',
      ),
    );
    test(
      'versioned list with flag bit',
      () => bad(
        const [
          VersionedList('l', [P('', Prim.u8)]),
        ],
        [3, 0],
        'versioned list',
      ),
    );
    test(
      'sized struct mismatch',
      () => bad(
        const [
          Sized('s', [P('a', Prim.u8)]),
        ],
        [2, 0, 1, 1],
        'sized',
      ),
    );
    test(
      'negative counted list',
      () => bad(
        const [
          CountedList('l', [P('', Prim.u8)]),
        ],
        [0xff, 0xff, 0xff, 0xff],
        'count',
      ),
    );
    test(
      'switch without a case',
      () => bad(
        const [
          P('t', Prim.i32),
          Switch('t', {1: []}),
        ],
        [9, 0, 0, 0],
        't = 9',
      ),
    );
    test(
      'bad utf-8',
      () => bad(const [P('s', Prim.string)], [1, 0, 0xff], 'string'),
    );
    test(
      'truncated long-form X16',
      () => bad(const [Blob('b')], [0x01, 0x80], 'overruns'),
    );
    test(
      'sized struct past the end',
      () => bad(
        const [
          Sized('s', [P('a', Prim.u8)]),
        ],
        [10, 0, 1],
        'overruns',
      ),
    );
    test(
      'huge counted list',
      () => bad(
        const [
          CountedList('l', [P('', Prim.u8)]),
        ],
        [0xff, 0xff, 0xff, 0x7f],
        'count',
      ),
    );
  });
}
