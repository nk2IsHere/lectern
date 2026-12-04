// Lists the meshes that an overlay reads through its dependencies whose
// stored streams have names other than `_STORED_<SEMANTIC>_<set>`, with
// the overlay that holds each. Run as
// `dart run stale_streams.dart <overlay dir> [<other overlay dir>...]`; a
// mesh that one of the other overlays holds in the new form is marked.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:mcsm_paths/mcsm_paths.dart';

bool? _stored(GameFile f) {
  final head = f.range(0, 20);
  final n = ByteData.sublistView(head).getUint32(12, Endian.little);
  final json = jsonDecode(utf8.decode(f.range(20, n))) as Map;
  for (final m in (json['meshes'] as List? ?? const []).cast<Map>()) {
    if (!(m['name'] as String? ?? '').endsWith(' streams')) continue;
    final p = (m['primitives'] as List).cast<Map>();
    if (p.isEmpty) return null;
    final names = (p.first['attributes'] as Map).keys.cast<String>();
    return names.every((k) => k == 'POSITION' || k.startsWith('_STORED_'));
  }
  return null;
}

void main(List<String> args) {
  final overlay = args[0];
  var stale = 0, n = 0;
  for (final e in sliceEntries(overlay, 'meshes')) {
    final f = e.file;
    if (f == null || !e.rel.endsWith('.glb')) continue;
    final s = _stored(f);
    if (s == null) continue;
    n++;
    if (s) continue;
    stale++;
    final newer = [
      for (final o in args.skip(1))
        if (overlayGameFile(o, e.rel) case final g? when _stored(g) == true)
          o.split('/').last,
    ];
    print(
      '${e.rel} ${f.path.split('/').reversed.skip(1).first}'
      '${newer.isEmpty ? '' : ' new in ${newer.join(', ')}'}',
    );
  }
  print('$n meshes with stored streams, $stale with other names');
  exit(0);
}
