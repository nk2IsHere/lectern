import 'dart:typed_data';

import 'package:telltale/telltale.dart';

/// One file of a scene's Enlighten slice directory: its name and bytes.
typedef EnlightenBlob = ({String name, Uint8List bytes});

/// A scene's `.enl` as the slice carries it (formats/port/slice.md
/// "Enlighten"): the Enlighten objects' blobs as shipped, which the solver
/// reads in place, and a typed-JSON mirror of what their headers hold
/// (formats/s2/enlighten.md "Enlighten objects").
class EnlightenSlice {
  EnlightenSlice(this.manifest, this.blobs);

  /// The `manifest.json` value: the file's signature and name, then per
  /// system and probe set its counts, block table and blob file names.
  final Map<String, Object?> manifest;

  /// The blobs in manifest order (`sys<n>.{core,iw,caw,vis}.bin`,
  /// `probe<n>.bin`).
  final List<EnlightenBlob> blobs;
}

/// The four system blobs: (member, file suffix, header size, block record
/// offsets) as the exe's loader walks them (formats/s2/enlighten.md
/// "Enlighten objects"); visibility has no blocks.
const _systemBlobs = [
  ('mRadSystemCore', 'core', 0x70, [0x30, 0x40, 0x50, 0x60]),
  ('mInputWorkspace', 'iw', 0x50, [0x10, 0x20, 0x30, 0x40]),
  ('mClusterAlbedoWorkspaceMaterial', 'caw', 0x30, [0x10, 0x20]),
  ('mPrecomputedVisibility', 'vis', 0, <int>[]),
];

/// RadProbeSetCore's header and block records (formats/s2/enlighten.md
/// "RadProbeSetCore").
const _probeHeader = 0xd0;
const _probeRecords = [0x80, 0x90, 0xa0, 0xb0, 0xc0];

/// Reads an `EnlightenData` root (the `.enl` file's MetaStream value) into
/// its slice form. Throws [TelltaleFormatError] where the exe's loader would
/// reject the file (formats/s2/enlighten.md "Pointer fixing at load").
EnlightenSlice enlightenSlice(MetaObject root) {
  final sig = root['mSignature'] as MetaObject;
  if (sig['mMagicNumber'] != 0x29384756) {
    throw TelltaleFormatError('EnlightenData: signature magic');
  }
  final blobs = <EnlightenBlob>[];
  final systems = <Map<String, Object?>>[];
  for (final (i, s)
      in (root['mSystemData'] as List).cast<MetaObject>().indexed) {
    final files = <String, String>{};
    final objects = <String, Object?>{};
    final bytesOf = <String, Uint8List>{};
    for (final (member, suffix, header, recs) in _systemBlobs) {
      final b = _blob(s[member]);
      final name = 'sys$i.$suffix.bin';
      blobs.add((name: name, bytes: b));
      files[suffix] = name;
      bytesOf[suffix] = b;
      objects[suffix] = {
        'length': b.length,
        if (recs.isNotEmpty) 'blocks': _blocks(b, header, recs, name),
      };
    }
    final core = bytesOf['core']!, iw = bytesOf['iw']!, vis = bytesOf['vis']!;
    final iwBlocks = _blockData(iw, 0x50, const [0x10, 0x20, 0x30, 0x40]);
    final precomp = iwBlocks[0];
    if (precomp == null || _u32(precomp, 0x20) != 0x57494547) {
      throw TelltaleFormatError('sys$i: no InputWorkspacePrecomp');
    }
    final gedg = _u32(precomp, 0x44);
    final guid = _guid(core, 0);
    for (final (k, b, o) in [('iw', iw, 0), ('caw', bytesOf['caw']!, 0)]) {
      if (_guid(b, o) != guid) {
        throw TelltaleFormatError('sys$i: $k GUID differs');
      }
    }
    if (_u32(vis, 0) != 0x53564547 || _guid(vis, 8) != guid) {
      throw TelltaleFormatError('sys$i: visibility magic or GUID');
    }
    systems.add({
      'name': hex64((s['mName'] as MetaSymbol).crc),
      'envTileName': hex64((s['mEnvTileName'] as MetaSymbol).crc),
      'guid': guid,
      'width': _u32(core, 0x10),
      'height': _u32(core, 0x14),
      'validPixels': _u32(core, 0x20),
      'directional': core[0x28] != 0,
      'clusters': _u32(precomp, 0x28),
      'inputPoints': _u32(precomp, 0x24),
      'groups': _u32(precomp, gedg + 0xc),
      'files': files,
      'objects': objects,
    });
  }
  final probes = <Map<String, Object?>>[];
  for (final (i, p)
      in (root['mProbeData'] as List).cast<MetaObject>().indexed) {
    final b = _blob(p['mRadProbeSetCore']);
    final name = 'probe$i.bin';
    blobs.add((name: name, bytes: b));
    final bd = ByteData.sublistView(b);
    probes.add({
      'envTileName': hex64((p['mEnvTileName'] as MetaSymbol).crc),
      'guid': _guid(b, 0),
      'probes': _u32(b, 0x10),
      'probesOutput': _u32(b, 0x14),
      'box': [
        for (var r = 0; r < 4; r++)
          [
            for (var c = 0; c < 4; c++)
              bd.getFloat32(0x40 + 16 * r + 4 * c, Endian.little),
          ],
      ],
      'file': name,
      'length': b.length,
      'blocks': _blocks(b, _probeHeader, _probeRecords, name),
    });
  }
  return EnlightenSlice({
    'signature': {
      'signature': hex64((sig['mSignature'] as MetaU64).value),
      'magic': sig['mMagicNumber'],
      'version': sig['mVersion'],
    },
    'name': root['mName'],
    'systems': systems,
    'probeSets': probes,
  }, blobs);
}

/// The mesh instances (their agents' name Symbols) the slice's systems
/// name in their MaterialGuids (formats/s2/enlighten.md "Materials").
Set<int> enlightenInstances(EnlightenSlice s) {
  final out = <int>{};
  for (final b in s.blobs.where((b) => b.name.endsWith('.caw.bin'))) {
    final mg = _blockData(b.bytes, 0x30, const [0x10, 0x20])[1];
    if (mg == null) continue;
    final (n, o) = (_u32(mg, 4), _u32(mg, 8));
    for (var i = 0; i < n; i++) {
      out.add(_u64(mg, o + 24 * i + 8));
    }
  }
  return out;
}

Uint8List _blob(Object? v) {
  if (v case MetaObject(extra: {'data': final Uint8List b})) return b;
  throw TelltaleFormatError('EnlightenData: blob missing');
}

int _u32(Uint8List b, int o) =>
    ByteData.sublistView(b).getUint32(o, Endian.little);

int _u64(Uint8List b, int o) =>
    ByteData.sublistView(b).getUint64(o, Endian.little);

/// A GUID as the two u64 halves the exe compares, low then high.
String _guid(Uint8List b, int o) =>
    '${hex64(_u64(b, o))}${hex64(_u64(b, o + 8))}';

int _align16(int x) => (x + 15) & ~15;

/// Each block's data (null when empty), placed as the exe's loader places
/// it: a non-empty block starts at the next 16-byte boundary after the
/// previous end, the first after the header; the blob ends there or at the
/// next boundary.
List<Uint8List?> _blockData(
  Uint8List b,
  int header,
  List<int> recs, [
  String name = '',
  List<Map<String, Object?>>? table,
]) {
  var pos = header;
  final out = <Uint8List?>[];
  for (final o in recs) {
    final len = _u32(b, o + 8);
    int? at;
    if (len > 0) {
      pos = _align16(pos);
      if (pos + len > b.length) {
        throw TelltaleFormatError('$name: block at +0x${o.toRadixString(16)}');
      }
      at = pos;
      pos += len;
    }
    final data = at == null ? null : Uint8List.sublistView(b, at, at + len);
    out.add(data);
    table?.add({
      'record': o,
      'type': b[o + 12] | (b[o + 13] << 8),
      'flag': b[o + 14] | (b[o + 15] << 8),
      'offset': ?at,
      'length': len,
      if (data != null && data.length >= 8 && _isMagic(data)) ...{
        'magic': String.fromCharCodes(data.sublist(0, 4)),
        'version': _u32(data, 4),
      },
    });
  }
  if (pos != b.length && _align16(pos) != b.length) {
    throw TelltaleFormatError('$name: blob length ${b.length} != $pos');
  }
  return out;
}

List<Map<String, Object?>> _blocks(
  Uint8List b,
  int header,
  List<int> recs,
  String name,
) {
  final table = <Map<String, Object?>>[];
  _blockData(b, header, recs, name, table);
  return table;
}

/// Enlighten's block magics are `GE` and two capitals (`GESG`, `GERD`,
/// `GESH`, …).
bool _isMagic(Uint8List d) =>
    d[0] == 0x47 &&
    d[1] == 0x45 &&
    d[2] >= 0x41 &&
    d[2] <= 0x5a &&
    d[3] >= 0x41 &&
    d[3] <= 0x5a;
