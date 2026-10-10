import 'dart:convert';
import 'dart:typed_data';

/// A GUID's text form from its 16 Windows-layout bytes (u32 LE, u16 LE, u16 LE, 8 bytes).
String guidText(List<int> b) {
  final d = ByteData.sublistView(Uint8List.fromList(b.sublist(0, 16)));
  String hex(int v, int width) => v.toRadixString(16).padLeft(width, '0');
  final tail = [for (final x in b.sublist(8, 16)) hex(x, 2)].join();
  return '${hex(d.getUint32(0, Endian.little), 8)}-'
      '${hex(d.getUint16(4, Endian.little), 4)}-'
      '${hex(d.getUint16(6, Endian.little), 4)}-'
      '${tail.substring(0, 4)}-${tail.substring(4)}';
}

class StringEntry {
  StringEntry(this.index, this.guid, this.path);
  final int index;
  final String guid, path;
}

/// The strings bank's `STDT`: a serialized 24-bit radix tree (docs/formats/audio.md
/// "Strings bank STDT"). Parsed exactly; anything left over is a [FormatException].
class StringTable {
  StringTable._(this.entries)
    : _byGuid = {for (final e in entries) e.guid: e.path};

  factory StringTable.parse(Uint8List stdt) {
    Never bad(String m) => throw FormatException('STDT: $m');
    final d = ByteData.sublistView(stdt);
    var p = 0;
    int u16() {
      if (p + 2 > stdt.length) bad('truncated at $p');
      return d.getUint16((p += 2) - 2, Endian.little);
    }

    int u32() {
      if (p + 4 > stdt.length) bad('truncated at $p');
      return d.getUint32((p += 4) - 4, Endian.little);
    }

    int x16() {
      final v = u16();
      return v & 0x8000 == 0 ? v : (v & 0x7FFF) | u16() << 15;
    }

    // Element list header: X16 (count << 1) | 1, then one u16 element size.
    int list(int elementSize, String what) {
      final h = x16();
      if (h & 1 != 1) bad('$what list without a shared element size');
      final size = u16();
      if (size != elementSize) {
        bad('$what element size $size, expected $elementSize');
      }
      return h >> 1;
    }

    List<int> u24s(String what) {
      final n = x16();
      if (p + 3 * n > stdt.length) bad('$what overruns');
      final out = [
        for (var i = 0; i < n; i++)
          stdt[p + 3 * i] |
              stdt[p + 3 * i + 1] << 8 |
              stdt[p + 3 * i + 2] << 16,
      ];
      p += 3 * n;
      return out;
    }

    final type = u32();
    if (type != 1) bad('type $type (only 1 = 24-bit radix tree is known)');
    final nodeCount = list(8, 'node');
    final keys = <int>[], children = <int>[];
    for (var i = 0; i < nodeCount; i++) {
      keys.add(u32());
      children.add(u32());
    }
    final stringCount = list(16, 'GUID');
    if (p + 16 * stringCount > stdt.length) bad('GUIDs overrun');
    final guids = [
      for (var i = 0; i < stringCount; i++)
        guidText(stdt.sublist(p + 16 * i, p + 16 * i + 16)),
    ];
    p += 16 * stringCount;
    final poolSize = x16();
    if (p + poolSize > stdt.length) bad('label pool overruns');
    final pool = Uint8List.sublistView(stdt, p, p + poolSize);
    p += poolSize;
    final leaf = u24s('leaf');
    final parent = u24s('parent');
    if (p != stdt.length) bad('${stdt.length - p} bytes left over');
    if (leaf.length != stringCount || parent.length != nodeCount) {
      bad(
        'leaf/parent counts ${leaf.length}/${parent.length} '
        'vs strings/nodes $stringCount/$nodeCount',
      );
    }

    String label(int node) {
      final off = keys[node] & 0xFFFFFF;
      if (off == 0xFFFFFF) return '';
      if (off >= pool.length) bad('node $node label at $off is past the pool');
      var e = off;
      while (e < pool.length && pool[e] != 0) {
        e++;
      }
      return latin1.decode(pool.sublist(off, e));
    }

    final entries = <StringEntry>[];
    for (var i = 0; i < stringCount; i++) {
      final parts = <String>[];
      var n = leaf[i];
      if (n >= nodeCount || children[n] != i) {
        bad('leaf node $n does not point back to string $i');
      }
      for (var steps = 0; n != 0xFFFFFF; steps++) {
        if (n >= nodeCount || steps > nodeCount) {
          bad('broken parent chain for string $i');
        }
        parts.add(label(n));
        n = parent[n];
      }
      entries.add(StringEntry(i, guids[i], parts.reversed.join()));
    }
    return StringTable._(entries);
  }

  final List<StringEntry> entries;
  final Map<String, String> _byGuid;

  /// The path for a GUID (lowercase text, no braces), or null.
  String? pathOf(String guid) => _byGuid[guid.toLowerCase()];
}
