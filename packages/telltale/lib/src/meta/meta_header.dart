import '../errors.dart';
import '../io/byte_source.dart';

class MetaClassRef {
  const MetaClassRef(this.typeCrc, this.versionCrc);
  final int typeCrc;
  final int versionCrc;
}

/// MSV5/MSV6 header + class table (docs/formats/metastream-and-files.md).
/// Bodies are not parsed here.
class MetaHeader {
  const MetaHeader(
    this.version,
    this.defaultSize,
    this.debugSize,
    this.asyncSize,
    this.compressed,
    this.classes,
  );
  final String version;
  final int defaultSize, debugSize, asyncSize;
  final List<bool> compressed;
  final List<MetaClassRef> classes;
  int get headerSize => 20 + 12 * classes.length;
}

MetaHeader parseMetaHeader(ByteSource file) {
  final src = file.name;
  if (file.length < 20) {
    throw TelltaleFormatError('meta header truncated', source: src, offset: 0);
  }
  final r = ByteReader(file.read(0, 20), source: src);
  final version = String.fromCharCodes(r.bytes(4)).split('').reversed.join();
  if (version != 'MSV5' && version != 'MSV6') {
    throw TelltaleFormatError(
      'unsupported meta stream version "$version"',
      source: src,
      offset: 0,
    );
  }
  final raw = [r.u32(), r.u32(), r.u32()];
  final sizes = [for (final s in raw) s & 0x7FFFFFFF];
  final n = r.u32();
  if (20 + 12 * n > file.length) {
    throw TelltaleFormatError(
      'class table ($n) runs past end',
      source: src,
      offset: 16,
    );
  }
  final t = ByteReader(file.read(20, 12 * n), source: src, baseOffset: 20);
  final classes = [for (var i = 0; i < n; i++) MetaClassRef(t.u64(), t.u32())];
  final total = 20 + 12 * n + sizes[0] + sizes[1] + sizes[2];
  if (total != file.length) {
    throw TelltaleFormatError(
      'meta sections sum to $total, file is ${file.length}',
      source: src,
      offset: 4,
    );
  }
  return MetaHeader(version, sizes[0], sizes[1], sizes[2], [
    for (final s in raw) s & 0x80000000 != 0,
  ], classes);
}
