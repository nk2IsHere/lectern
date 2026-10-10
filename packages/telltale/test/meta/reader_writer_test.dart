import 'dart:typed_data';
import 'package:telltale/telltale.dart';
import 'package:test/test.dart';

final reg = MetaTypeRegistry.s1;

Uint8List roundTrip(String type, Object? v) {
  final w = MetaWriter(reg)..write(type, v);
  final bytes = w.takeBytes();
  final r = MetaReader(bytes, reg, source: 't');
  final back = r.read(type);
  expect(r.pos, bytes.length, reason: 'consumed exactly');
  final w2 = MetaWriter(reg)..write(type, back);
  expect(w2.takeBytes(), bytes, reason: 'stable re-serialization');
  return bytes;
}

void main() {
  test('intrinsics, bool as ASCII, string as len+latin1', () {
    expect(roundTrip('int32', -5), [0xfb, 0xff, 0xff, 0xff]);
    expect(roundTrip('bool', true), [0x31]);
    expect(roundTrip('String', 'ab'), [2, 0, 0, 0, 0x61, 0x62]);
    expect(roundTrip('float', 1.5).length, 4);
    expect(roundTrip('Vector3', [1.0, 2.0, 3.0]).length, 12);
  });

  test('u64 high bit round-trips', () {
    final b = roundTrip('Symbol', const MetaSymbol(-0x2000000000000000));
    expect(b.length, 8);
    expect(
      MetaReader(b, reg).read('Symbol'),
      isA<MetaSymbol>().having((s) => s.crc, 'crc', -0x2000000000000000),
    );
    roundTrip('uint64', const MetaU64(-1));
  });

  test(
    'NaN float bit patterns (signaling NaN payloads) round-trip exactly',
    () {
      final snan = Uint8List.fromList([
        0x01,
        0x00,
        0x95,
        0xff,
      ]); // 0xff950001: signaling NaN
      final v = MetaReader(snan, reg).read('float');
      expect(v, isA<MetaF32Bits>().having((b) => b.bits, 'bits', 0xff950001));
      expect((MetaWriter(reg)..write('float', v)).takeBytes(), snan);
      final vec = Uint8List.fromList([0, 0, 0x80, 0x3f, ...snan, 0, 0, 0, 0]);
      final read = MetaReader(vec, reg).read('Vector3') as List;
      expect(read[0], 1.0);
      expect((MetaWriter(reg)..write('Vector3', read)).takeBytes(), vec);
    },
  );

  test('containers: DCArray (count), SArray (fixed), Map (pairs)', () {
    expect(roundTrip('DCArray<int>', [1, 2]), [
      2,
      0,
      0,
      0,
      1,
      0,
      0,
      0,
      2,
      0,
      0,
      0,
    ]);
    expect(roundTrip('SArray<int,3>', [1, 2, 3]).length, 12);
    roundTrip(
      'Map<Symbol,int,less<Symbol>>',
      MetaMap([(const MetaSymbol(7), 1)]),
    );
  });

  test(
    'class members: blocked String, unblocked Symbol; Ptr and flag-1 members skipped',
    () {
      // DlgObjID{Symbol mID} and ActorAgentBinding{String mActorName}.
      final abb = MetaObject(
        'ActorAgentBinding',
        fields: {'mActorName': 'JESSE'},
      );
      final bytes = roundTrip('ActorAgentBinding', abb);
      // block(4 + 4 + 5) then content
      expect(bytes.sublist(0, 4), [13, 0, 0, 0]);
      final b = roundTrip(
        'ChoreResource::Block',
        MetaObject(
          'ChoreResource::Block',
          fields: {
            'mStartTime': 0.0,
            'mEndTime': 1.0,
            'mbLoopingBlock': false,
            'mScale': 1.0,
          },
        ),
      );
      expect(b.length, 13, reason: 'mbSelected (flag 0x1) is not serialized');
    },
  );

  test('block end mismatch names type and member', () {
    final good = MetaWriter(reg)
      ..write(
        'ActorAgentBinding',
        MetaObject('ActorAgentBinding', fields: {'mActorName': 'X'}),
      );
    final bytes = good.takeBytes()..[0] = 99; // corrupt the block size
    expect(
      () => MetaReader(bytes, reg, source: 'f.chore').read('ActorAgentBinding'),
      throwsA(
        isA<TelltaleFormatError>()
            .having(
              (e) => e.message,
              'message',
              contains('ActorAgentBinding.mActorName'),
            )
            .having((e) => e.source, 'source', 'f.chore'),
      ),
    );
  });

  test('bad bool byte is a format error', () {
    expect(
      () => MetaReader(Uint8List.fromList([2]), reg).read('bool'),
      throwsA(isA<TelltaleFormatError>()),
    );
  });

  test('unknown type is a format error', () {
    expect(
      () => MetaReader(Uint8List(8), reg).read('NoSuchClass'),
      throwsA(isA<TelltaleFormatError>()),
    );
  });

  test('EnumBase and KeyframedValueInterface are zero bytes', () {
    expect(roundTrip('EnumBase', null), isEmpty);
    roundTrip(
      'SoundFootsteps::EnumMaterial',
      MetaObject(
        'SoundFootsteps::EnumMaterial',
        fields: {'mVal': 3, 'Baseclass_EnumBase': null},
      ),
    );
  });
}
