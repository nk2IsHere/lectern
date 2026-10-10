import 'dart:convert';
import 'dart:typed_data';

import 'package:fmod_bank/fmod_bank.dart';

Uint8List u32(int v) =>
    Uint8List(4)..buffer.asByteData().setUint32(0, v, Endian.little);
Uint8List u16(int v) =>
    Uint8List(2)..buffer.asByteData().setUint16(0, v, Endian.little);

/// X16 varint: short form below 0x8000, else (v & 0x7FFF) | 0x8000 then v >> 15.
List<int> x16(int v) =>
    v < 0x8000 ? u16(v) : [...u16((v & 0x7FFF) | 0x8000), ...u16(v >> 15)];

Uint8List u24(int v) =>
    Uint8List.fromList([v & 0xff, v >> 8 & 0xff, v >> 16 & 0xff]);

/// GUID {d1-d2-d3-d4d4-d5…} in Windows byte layout.
Uint8List guidBytes(int d1, int d2, int d3, List<int> tail) =>
    Uint8List.fromList([...u32(d1), ...u16(d2), ...u16(d3), ...tail]);

/// A RIFF chunk (padded to even size) or a LIST of chunks.
Uint8List chunk(String id, List<int> body) => Uint8List.fromList([
  ...ascii.encode(id),
  ...u32(body.length),
  ...body,
  if (body.length.isOdd) 0,
]);
Uint8List list(String type, List<Uint8List> children) =>
    chunk('LIST', [...ascii.encode(type), for (final c in children) ...c]);
Uint8List riff(List<Uint8List> children) {
  final body = [...ascii.encode('FEV '), for (final c in children) ...c];
  return Uint8List.fromList([
    ...ascii.encode('RIFF'),
    ...u32(body.length),
    ...body,
  ]);
}

/// A small STDT: strings 0 'bank:/101', 1 'bank:/101 Music', 2 'event:/a/b'.
/// Tree (blocks depth-first): 0 root → [1 'bank:/101', 2 'event:/a/b']; 1 → [3 '' (str 0), 4 ' Music' (str 1)].
/// The label pool is padded beyond 0x7FFF so its size uses the long X16 form.
Uint8List smallStdt(List<Uint8List> guids, {int type = 1}) {
  final pool = BytesBuilder();
  int label(String s) {
    final o = pool.length;
    pool
      ..add(ascii.encode(s))
      ..addByte(0);
    return o;
  }

  final bank = label('bank:/101'), event = label('event:/a/b');
  final music = label(' Music');
  pool.add(Uint8List(0x8000));
  int key(int off, String first) => first.codeUnitAt(0) << 24 | off;
  final nodes = [
    (0xFFFFFF, 2 << 24 | 1), // root → nodes 1..2
    (key(bank, 'b'), 2 << 24 | 3), // → nodes 3..4
    (key(event, 'e'), 2), // leaf: string 2
    (0xFFFFFF, 0), // leaf: string 0 (prefix leaf, no label)
    (key(music, ' '), 1), // leaf: string 1
  ];
  final p = pool.takeBytes();
  return Uint8List.fromList([
    ...u32(type),
    ...x16(nodes.length << 1 | 1),
    ...u16(8),
    for (final (k, c) in nodes) ...[...u32(k), ...u32(c)],
    ...x16(guids.length << 1 | 1),
    ...u16(16),
    for (final g in guids) ...g,
    ...x16(p.length),
    ...p,
    ...x16(3),
    for (final n in [3, 4, 2]) ...u24(n),
    ...x16(nodes.length),
    for (final n in [0xFFFFFF, 0, 0, 1, 1]) ...u24(n),
  ]);
}

/// A record chunk [id] at [version]: the layout's defaults with [fields] over them.
Uint8List record(
  String id,
  int version, [
  Map<String, Object?> fields = const {},
]) {
  final layout = chunkLayout(id, version)!;
  return chunk(
    id,
    RecordWriter(
      version,
      id,
    ).write(layout, {...defaultRecord(layout, version), ...fields}),
  );
}

/// A collection LIST: LCNT, then [items]; no LCNT when empty.
Uint8List collection(String type, List<Uint8List> items) => list(type, [
  if (items.isNotEmpty) record('LCNT', 0x3F, {'count': items.length}),
  ...items,
]);

/// A bank: RIFF FEV {FMT, LIST(PROJ){[proj]…, SNDH}, SND}. With [fsb], SNDH points at
/// it inside SND, after zero padding to a 32-byte boundary; without, SNDH is empty.
Uint8List bankBytes(
  List<Uint8List> proj, {
  int version = 0x3F,
  Uint8List? fsb,
}) {
  final fmt = record('FMT ', version, {
    'fileVersion': version,
    'compatVersion': 0x3B,
  });
  Uint8List sndh(int offset) => fsb == null
      ? chunk('SNDH', const [])
      : record('SNDH', version, {
          'sounds': [
            {'offset': offset, 'size': fsb.length},
          ],
        });
  final before = 12 + fmt.length + list('PROJ', [...proj, sndh(0)]).length;
  final body = before + 8;
  final pad = (32 - body % 32) % 32;
  return riff([
    fmt,
    list('PROJ', [...proj, sndh(body + pad)]),
    if (fsb != null) chunk('SND ', [...Uint8List(pad), ...fsb]),
  ]);
}
