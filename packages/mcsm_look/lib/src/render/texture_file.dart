import 'dart:convert';
import 'dart:typed_data';
import 'package:mcsm_paths/mcsm_paths.dart';

/// A slice texture's description from its KTX2 file (`textures/<stem>.ktx2`):
/// size, levels, layers, layout and stored format from the header, the rest
/// from its `telltale.` key-value data. A texture pack's file gives the size
/// of the texture it replaces, which the layouts are made for. Only the
/// file's head is read. Null when the slice has no such texture.
Map<String, Object?>? sliceTextureInfo(String dir, String stem) {
  final ktx = sliceGameFile(dir, 'textures/$stem.ktx2');
  if (ktx == null) return null;
  final info = textureFileInfo(ktx);
  if (info[originalWidth] == null) return info;
  // alloc: a texture pack's texture, once for each reader that keeps it.
  return {
    ...info,
    'width': info[originalWidth],
    'height': info[originalHeight],
  };
}

/// The keys of a texture pack's prepared file, after `telltale.`, with the
/// size of the texture that it replaces.
const originalWidth = 'originalWidth', originalHeight = 'originalHeight';

/// The description of the KTX2 file [ktx] as [sliceTextureInfo] gives it,
/// with the file's own size.
Map<String, Object?> textureFileInfo(GameFile ktx) {
  final head = ktx.range(0, 80);
  final kvdEnd = _u32(head, 56) + _u32(head, 60);
  return Ktx2._parse(ktx.range(0, kvdEnd)).info;
}

int _u32(Uint8List b, int at) =>
    ByteData.sublistView(b).getUint32(at, Endian.little);

/// A slice texture's KTX2 file (prismarine_assets' encodeKtx2).
class Ktx2 {
  Ktx2._(this._bytes, this.info);

  /// The whole file of texture [stem], null when the slice lacks one.
  static Ktx2? open(String dir, String stem) {
    final f = sliceGameFile(dir, 'textures/$stem.ktx2');
    return f != null ? _parse(f.bytes()) : null;
  }

  /// A texture file's bytes read elsewhere (a read ahead off the isolate).
  static Ktx2 fromBytes(Uint8List bytes) => _parse(bytes);

  static const _formats = {
    37: 'rgba8',
    43: 'rgba8',
    44: 'argb8',
    50: 'argb8',
    9: 'l8',
    16: 'rg8',
    1000470001: 'a8',
    97: 'rgba16f',
    98: 'unknown32',
    133: 'dxt1',
    134: 'dxt1',
    137: 'dxt5',
    138: 'dxt5',
    145: 'bc7',
    146: 'bc7',
  };

  /// The keys of [info] that come from the file's header. The others are its
  /// key-value data.
  static const headerKeys = {
    'width',
    'height',
    'mipCount',
    'layout',
    'depth',
    'arraySize',
    'layers',
    'rawFormat',
  };

  static Ktx2 _parse(Uint8List b) {
    final d = ByteData.sublistView(b);
    int u32(int at) => d.getUint32(at, Endian.little);
    final vk = u32(12), width = u32(20), height = u32(24);
    final depth = u32(28), layers = u32(32), faces = u32(36);
    final levels = u32(40);
    final values = <String, Object?>{};
    final kvdAt = u32(56), kvdEnd = kvdAt + u32(60);
    for (var at = kvdAt; at + 4 <= kvdEnd;) {
      final n = u32(at);
      final pair = Uint8List.sublistView(b, at + 4, at + 4 + n);
      final split = pair.indexOf(0);
      final key = utf8.decode(pair.sublist(0, split));
      if (key.startsWith('telltale.')) {
        final text = utf8.decode(pair.sublist(split + 1, n - 1));
        values[key.substring('telltale.'.length)] = jsonDecode(text);
      }
      at += 4 + ((n + 3) & ~3);
    }
    final slices = (layers == 0 ? 1 : layers) * faces;
    return Ktx2._(b, {
      ...values,
      'width': width,
      'height': height,
      'mipCount': levels,
      'layout': faces == 6
          ? 'cube'
          : layers > 0
          ? '2dArray'
          : depth > 0
          ? '3d'
          : '2d',
      'depth': 1,
      'arraySize': layers == 0 ? 1 : layers,
      'layers': slices,
      'rawFormat': _formats[vk] ?? (throw FormatException('KTX2 format $vk')),
    });
  }

  final Uint8List _bytes;

  /// The file's size.
  int get byteLength => _bytes.length;

  /// The texture's description (sliceTextureInfo) with the file's own size.
  final Map<String, Object?> info;

  int get _levels => info['mipCount'] as int;
  int get _slices => info['layers'] as int;

  /// Level [level]'s image of layer, face or slice [slice], as stored.
  Uint8List image(int level, int slice) {
    if (level >= _levels) throw RangeError.range(level, 0, _levels - 1);
    final d = ByteData.sublistView(_bytes);
    final e = 80 + 24 * level;
    final at = d.getUint64(e, Endian.little);
    final n = d.getUint64(e + 8, Endian.little) ~/ _slices;
    return Uint8List.sublistView(_bytes, at + n * slice, at + n * (slice + 1));
  }
}
