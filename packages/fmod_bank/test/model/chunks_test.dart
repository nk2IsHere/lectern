import 'dart:typed_data';

import 'package:fmod_bank/fmod_bank.dart';
import 'package:test/test.dart';

void main() {
  const g = '01234567-89ab-cdef-0123-456789abcdef';
  Uint8List u32(int v) =>
      Uint8List(4)..buffer.asByteData().setUint32(0, v, Endian.little);
  Uint8List f32(double v) =>
      Uint8List(4)..buffer.asByteData().setFloat32(0, v, Endian.little);
  final gb = guidBytesOf(g);
  Map<String, Object?> read(String id, int v, List<int> b) =>
      RecordReader(Uint8List.fromList(b), v, id).read(chunkLayout(id, v)!);

  test(
    'SNAB entry is {u32 id, GUID target, u32 property, f32 value} (not FBP order)',
    () {
      final r = read('SNAB', 0x3F, [
        ...gb, ...u32(5), // guid, priority
        3,
        0,
        28,
        0,
        ...u32(9),
        ...gb,
        ...u32(1000),
        ...f32(0.5), // one 28-byte entry
        1, ...u32(2), ...f32(1),
      ]);
      expect(r['entries'], [
        {'id': 9, 'target': g, 'propertyIndex': 1000, 'value': 0.5},
      ]);
    },
  );

  test('CURV keeps X as raw bits', () {
    final r = read('CURV', 0x3F, [
      ...gb,
      ...gb,
      3,
      0,
      16,
      0,
      ...u32(48000),
      ...f32(1),
      ...f32(0),
      ...u32(1),
    ]);
    expect((r['points'] as List).single, {
      'xBits': 48000,
      'y': 1.0,
      'shape': 0.0,
      'type': 1,
    });
  });

  test('WAV body is sized; S2 adds loading mode', () {
    expect(read('WAV ', 0x3F, [...gb, 8, 0, ...u32(0), ...u32(699)]), {
      'guid': g,
      'soundBankIndex': 0,
      'subsoundIndex': 699,
    });
    expect(
      read('WAV ', 0x58, [...gb, 12, 0, ...u32(0), ...u32(7), ...u32(2)]),
      {'guid': g, 'soundBankIndex': 0, 'subsoundIndex': 7, 'loadingMode': 2},
    );
  });

  test(
    'MODU pre-0x55: sized body by type; MODB at 0x58: sized header then body',
    () {
      final r = read('MODU', 0x3F, [
        ...gb,
        ...gb,
        ...u32(1),
        ...u32(1),
        8,
        0,
        ...f32(-2),
        ...f32(2),
      ]);
      expect(r['body'], {'minimum': -2.0, 'maximum': 2.0});
      final m = read('MODB', 0x58, [
        44,
        0,
        ...gb,
        ...gb,
        ...u32(1),
        ...u32(1),
        ...u32(0),
        ...f32(0.25),
      ]);
      expect(m['type'], 1);
      expect(m['body'], {'amount': 0.25});
    },
  );

  test('PMEF parameters by type', () {
    final r = read('PMEF', 0x3F, [
      ...u32(3),
      ...u32(0),
      ...f32(1.5),
      ...u32(2),
      1,
      ...u32(3),
      2,
      0,
      0xab,
      0xcd,
    ]);
    expect(r['parameters'], [
      {'type': 0, 'value': 1.5},
      {'type': 2, 'value': true},
      {'type': 3, 'data': 'abcd'},
    ]);
  });

  test('PMEF type 1 is FMOD_DSP_PARAMETER_TYPE_INT, an i32', () {
    final r = read('PMEF', 0x3F, [...u32(1), ...u32(1), ...u32(255)]);
    expect(r['parameters'], [
      {'type': 1, 'value': 255},
    ]);
    expect((r['parameters'] as List).single['value'], isA<int>());
  });

  test('every layout round-trips a zero-filled record of its minimum shape', () {
    // A reader over the writer's output for an all-defaults record is the identity.
    for (final v in supportedBankVersions) {
      for (final id in chunkIds) {
        final layout = chunkLayout(id, v);
        if (layout == null) continue;
        final w = RecordWriter(v, id);
        final rec = defaultRecord(layout, v);
        final b = w.write(layout, rec);
        expect(RecordReader(b, v, id).read(layout), rec, reason: '$id@$v');
      }
    }
  });

  test('unsupported versions have no layouts', () {
    expect(chunkLayout('EVTB', 0x40), isNull);
  });
}
