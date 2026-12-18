// A census of the pages of the property store's pools that each frame
// changes, which the begin of the next frame's slot copies forward.
part of 'property_store.dart';

/// The pools by their number in the schema, as the census names them.
const _poolNames = [
  'crc',
  'info',
  'words',
  'index',
  'parents',
  'found crc',
  'found owner',
  'found hash',
  'bytes',
];

/// Per pool, the pages that differ from the frame before, summed over the
/// frames. Only a store whose [PropertyStore.censusPages] is on keeps it,
/// as it copies every pool once a frame.
final class _PageCensus {
  final changed = List<int>.filled(_poolNames.length, 0);
  final kept = <Uint8List?>[for (final _ in _poolNames) null];
  int frames = 0, structMoves = 0, snapMoves = 0, foundClears = 0;
  int _struct = 0, _snaps = 0;

  /// The store's structure clock and snapshot reads at the publish.
  int struct = 0, snaps = 0;

  // alloc-cold: a census, which route_bench asks for
  void take(List<Uint8List> pools) {
    frames++;
    if (struct != _struct) structMoves++;
    if (snaps != _snaps) snapMoves++;
    _struct = struct;
    _snaps = snaps;
    for (var p = 0; p < pools.length; p++) {
      final now = pools[p], was = kept[p];
      if (was == null || was.length != now.length) {
        kept[p] = Uint8List.fromList(now);
        continue;
      }
      for (var at = 0; at < now.length; at += chunkBytes) {
        final end = at + chunkBytes < now.length ? at + chunkBytes : now.length;
        for (var i = at; i < end; i++) {
          if (now[i] != was[i]) {
            changed[p]++;
            break;
          }
        }
      }
      was.setAll(0, now);
    }
  }

  // alloc-cold: a report
  String describe() {
    if (frames == 0) return 'no pages counted';
    String per(int n) => (n / frames).toStringAsFixed(1);
    return 'pages changed a frame of ${chunkBytes >> 10} KB: '
        '${[for (var p = 0; p < changed.length; p++) '${_poolNames[p]} ${per(changed[p])}'].join(', ')}; '
        'frames with a structure move $structMoves, with a snapshot read '
        '$snapMoves, answers emptied ${per(foundClears)} a frame, of $frames';
  }
}

extension _PropRowsCensus on _PropRows {
  /// Counts the pages of the published slot [s] that changed.
  void _censusPages(int s) {
    final c = census;
    if (c == null) return;
    Uint8List u8(TypedData v) =>
        v.buffer.asUint8List(v.offsetInBytes, v.lengthInBytes);
    c.take([
      u8(_crcs[s]),
      u8(_infos[s]),
      u8(_bits[s]),
      u8(_indexes[s]),
      u8(_parents[s]),
      u8(_foundCrcs[s]),
      u8(_owners[s]),
      u8(_hashes[s]),
      _byteViews[s],
    ]);
  }
}
