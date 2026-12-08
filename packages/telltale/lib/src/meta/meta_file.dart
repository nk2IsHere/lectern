import 'dart:typed_data';

import '../container/container.dart';
import '../errors.dart';
import '../hash/crc64.dart';
import '../io/byte_source.dart';
import 'meta_header.dart';
import 'meta_reader.dart';
import 'meta_writer.dart';
import 'registry.dart';

/// A whole MSV5/MSV6 file: header, class table, the root value of the default
/// section, and the raw debug/async sections. [toBytes] re-serializes it.
class MetaFile {
  MetaFile._(
    this.header,
    this.rootType,
    this.root,
    this.debug,
    this.async,
    this._reg, {
    Uint8List? defaultStored,
    Uint8List? defaultInflated,
  }) : _defaultStored = defaultStored,
       _defaultInflated = defaultInflated;

  /// Why GameApp.exe can't load this file: a class in its table the exe has
  /// no description for (unnamed_types.dart); null when it can.
  String? get exeLoadFailure {
    // game-name: the exe of the table [LOCAL unnamed_types.dart]
    const exe = 'GameApp.exe';
    for (final c in header.classes) {
      if (!_reg.exeKnows(c.typeCrc)) {
        return 'class ${_reg.typeNameOf(c.typeCrc) ?? hex64(c.typeCrc)} '
            'is unknown to $exe';
      }
    }
    return null;
  }

  static MetaFile parse(ByteSource src, MetaTypeRegistry reg) {
    final h = parseMetaHeader(src);
    final names = <String, int>{};
    String? rootType;
    for (final c in h.classes) {
      final n = reg.typeNameOf(c.typeCrc);
      if (n != null) names[n] = c.versionCrc;
      final want = n == null ? null : reg.versionOf(n);
      if (want != null &&
          c.versionCrc != want &&
          c.versionCrc != 0xffffffff &&
          reg.alternateMembers(n!, c.versionCrc) == null) {
        throw TelltaleFormatError(
          'version mismatch for $n: file 0x${c.versionCrc.toRadixString(16)}, '
          'descriptor 0x${want.toRadixString(16)}',
          source: src.name,
          offset: 20,
        );
      }
      rootType ??=
          n ??
          (throw TelltaleFormatError(
            'root class ${hex64(c.typeCrc)} unknown',
            source: src.name,
          ));
    }
    if (rootType == null) {
      throw TelltaleFormatError('empty class table', source: src.name);
    }
    final base = h.headerSize;
    final stored = src.read(base, h.defaultSize);
    // A compressed default section (size flag 0x80000000; one shipped page,
    // generatedLog105A_Page1546.epage) is a ZCTT container like a compressed
    // debug section. Its last chunk is zero-padded, so the value ends before
    // the inflated bytes do.
    var def = stored;
    if (h.compressed[0]) {
      final c = openContainer(MemoryByteSource(stored, name: src.name));
      def = c.read(0, c.length);
    }
    final r = MetaReader(def, reg, source: src.name, fileVersions: names);
    final root = r.read(rootType);
    if (r.pos != def.length) {
      final padding = h.compressed[0] && def.skip(r.pos).every((b) => b == 0);
      if (!padding) {
        throw TelltaleFormatError(
          '${def.length - r.pos} trailing bytes in default section',
          source: src.name,
          offset: base + r.pos,
        );
      }
    }
    return MetaFile._(
      h,
      rootType,
      root,
      src.read(base + h.defaultSize, h.debugSize),
      src.read(base + h.defaultSize + h.debugSize, h.asyncSize),
      reg,
      defaultStored: h.compressed[0] ? stored : null,
      defaultInflated: h.compressed[0]
          ? Uint8List.sublistView(def, 0, r.pos)
          : null,
    );
  }

  final MetaHeader header;
  final String rootType;
  final Object? root;
  final Uint8List debug;
  final Uint8List async;
  MetaTypeRegistry get registry => _reg;
  final MetaTypeRegistry _reg;

  /// A compressed default section as stored and its value's inflated bytes:
  /// [toBytes] writes the stored container back while the value still
  /// serializes to those bytes (deflate output isn't reproducible), and the
  /// value uncompressed (flag cleared) once it has changed.
  final Uint8List? _defaultStored, _defaultInflated;

  /// The debug section as a list of length-prefixed strings (symbol and handle
  /// names, e.g. LanguageDB `<id>.lang`/anm/wav), or null if it isn't that shape.
  ///
  /// A compressed section (header debug size flag 0x80000000, e.g. event
  /// pages) is a ZCTT container: its chunks are inflated first and the
  /// final chunk's zero padding (empty strings at the end) is dropped.
  List<String>? get debugStrings {
    if (debug.isEmpty) return const [];
    var bytes = debug;
    final zctt =
        bytes.length > 4 &&
        bytes[0] == 0x5a &&
        bytes[1] == 0x43 &&
        bytes[2] == 0x54 &&
        bytes[3] == 0x54;
    if (zctt) {
      try {
        final c = openContainer(MemoryByteSource(bytes, name: 'debug'));
        bytes = c.read(0, c.length);
      } on TelltaleFormatError {
        return null;
      }
    }
    final r = MetaReader(bytes, _reg, source: 'debug');
    final out = <String>[];
    try {
      while (r.pos < r.end) {
        out.add(r.string());
      }
    } on TelltaleFormatError {
      return null;
    }
    if (zctt) {
      while (out.isNotEmpty && out.last.isEmpty) {
        out.removeLast();
      }
    }
    return out;
  }

  Uint8List toBytes() {
    var body = (MetaWriter(_reg)..write(rootType, root)).takeBytes();
    final compressed = [...header.compressed];
    if (compressed[0]) {
      final inflated = _defaultInflated;
      if (inflated != null && _sameBytes(body, inflated)) {
        body = _defaultStored!;
      } else {
        compressed[0] = false;
      }
    }
    final w = MetaWriter(_reg)
      ..bytes(
        Uint8List.fromList(header.version.split('').reversed.join().codeUnits),
      );
    final sizes = [body.length, debug.length, async.length];
    for (var i = 0; i < 3; i++) {
      w.u32(sizes[i] | (compressed[i] ? 0x80000000 : 0));
    }
    w.u32(header.classes.length);
    for (final c in header.classes) {
      w
        ..u64(c.typeCrc)
        ..u32(c.versionCrc);
    }
    w
      ..bytes(body)
      ..bytes(debug)
      ..bytes(async);
    return w.takeBytes();
  }
}

bool _sameBytes(Uint8List a, Uint8List b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
