import 'dart:typed_data';

import 'package:mcsm_chore/mcsm_chore.dart' show JsonScan, jsonFromBytes;
import 'package:mcsm_paths/mcsm_paths.dart';

import '../materials/t3_material.dart' show symbolHex;

/// A prop file's own keys (16 hex digits) with their values and its parents'
/// files. The value of [rawKey], a material prop's compiled material, is
/// kept as its JSON text and decoded at each read.
final class PropFile {
  PropFile._(this._own, this.parents);

  /// The prop in [f] (`json/prop/<file>.json`), walked in place.
  // alloc-cold: a prop's first read.
  factory PropFile.read(GameFile f, String rawKey) {
    final scan = JsonScan(f.view());
    final top = scan.skipWs(0);
    var root = -1;
    scan.members(top, (key, s, e) {
      if (key == 'root') root = s;
    });
    if (root < 0 || scan.isNull(root)) {
      throw FormatException('$f: no root');
    }
    var props = -1, parents = -1;
    scan.members(root, (key, s, e) {
      if (key == 'props') props = s;
      if (key == 'parents') parents = scan.isNull(s) ? -1 : s;
    });
    if (props < 0 || scan.isNull(props)) {
      throw FormatException('$f: no props');
    }
    final own = <String, Object?>{};
    scan.elements(props, (s, e) {
      Map? key;
      var vs = -1, ve = -1;
      scan.members(s, (k, a, b) {
        if (k == 'key') key = scan.decode(a, b) as Map;
        if (k == 'value') (vs, ve) = (a, b);
      });
      final hex = symbolHex(key![r'$sym'] as String);
      if (own.containsKey(hex)) return;
      own[hex] = vs < 0
          ? null
          : hex == rawKey
          ? _Raw(Uint8List.fromList(Uint8List.sublistView(scan.bytes, vs, ve)))
          : scan.decode(vs, ve);
    });
    return PropFile._(own, [
      if (parents >= 0)
        for (final par
            in (scan.decode(parents, scan.skipValue(parents)) as List)
                .cast<Map>())
          par['file'] as String,
    ]);
  }

  /// The prop of a record's [root], as the reader of a slice being written
  /// gives it.
  factory PropFile.ofRoot(Map<String, Object?> root) {
    final own = <String, Object?>{};
    for (final e in (root['props'] as List).cast<Map>()) {
      own.putIfAbsent(
        symbolHex((e['key'] as Map)[r'$sym'] as String),
        () => e['value'],
      );
    }
    return PropFile._(own, [
      for (final par in (root['parents'] as List? ?? const []).cast<Map>())
        par['file'] as String,
    ]);
  }

  final Map<String, Object?> _own;
  final List<String> parents;

  /// Whether the prop's own keys hold [key].
  bool has(String key) => _own.containsKey(key);

  /// [key]'s value among the prop's own keys.
  Object? operator [](String key) => switch (_own[key]) {
    final _Raw r => jsonFromBytes(r.text),
    final v => v,
  };
}

/// A value kept as its JSON text.
final class _Raw {
  const _Raw(this.text);
  final Uint8List text;
}
