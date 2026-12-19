// A census of the pages of the property store's pools that each frame
// changes, which the begin of the next frame's slot copies forward.
part of 'property_store.dart';

/// The pools by their number in the schema, as the census names them.
const _poolNames = ['crc', 'info', 'words', 'index', 'parents', 'bytes'];

/// Per pool, the pages that differ from the frame before, summed over the
/// frames. Only a store whose [PropertyStore.censusPages] is on keeps it,
/// as it copies every pool once a frame.
final class _PageCensus {
  final changed = List<int>.filled(_poolNames.length, 0);
  final kept = <Uint8List?>[for (final _ in _poolNames) null];
  final last = <Int32List?>[for (final _ in _poolNames) null];

  /// Per pool, the 64-byte lines that differ from the frame before and the
  /// pages that changed in the last five frames, summed over the frames.
  final lines = List<int>.filled(_poolNames.length, 0);
  final behind = List<int>.filled(_poolNames.length, 0);

  /// The ranges of value words stamped, the sets made, let go and given
  /// records, and the bytes that the writer's begins and the logged ranges
  /// copied, summed over the frames.
  int wordWrites = 0, spawns = 0, releases = 0, recordsAdded = 0;
  int bytesAdded = 0;
  int writerCopied = 0, rangesCopied = 0;

  /// The sets made by their name, without digits.
  final made = <String, int>{};
  final arena = _ArenaCensus();

  /// The bytes that the writer's begins copied by region, the entities'
  /// tables, the chunk and archetype tables, the pools and the chunks.
  final probed = List<int>.filled(4, 0);
  int probes = 0, probeMisses = 0, probedWriter = 0;
  int frames = 0, structMoves = 0, snapMoves = 0, foundClears = 0;
  int _struct = 0, _snaps = 0;

  /// The store's structure clock and snapshot reads at the publish.
  int struct = 0, snaps = 0;

  // alloc-cold: a census, which route_bench asks for
  void take(List<Uint8List> pools) {
    frames++;
    if (frames == 1) {
      // The counts start with the first frame published.
      spawns = releases = recordsAdded = bytesAdded = 0;
      made.clear();
    }
    if (struct != _struct) structMoves++;
    if (snaps != _snaps) snapMoves++;
    _struct = struct;
    _snaps = snaps;
    for (var p = 0; p < pools.length; p++) {
      final now = pools[p], was = kept[p];
      if (was == null || was.length != now.length) {
        kept[p] = Uint8List.fromList(now);
        last[p] = Int32List((now.length + chunkBytes - 1) >> chunkShift);
        continue;
      }
      final seen = last[p]!;
      for (var at = 0; at < now.length; at += chunkBytes) {
        final end = at + chunkBytes < now.length ? at + chunkBytes : now.length;
        var page = false;
        for (var line = at; line < end; line += 64) {
          final e = line + 64 < end ? line + 64 : end;
          for (var i = line; i < e; i++) {
            if (now[i] != was[i]) {
              lines[p]++;
              page = true;
              break;
            }
          }
        }
        if (page) {
          changed[p]++;
          seen[at >> chunkShift] = frames;
        }
        // The pages that a begin five frames behind copies.
        if (seen[at >> chunkShift] > frames - 5 && seen[at >> chunkShift] > 0) {
          behind[p]++;
        }
      }
      was.setAll(0, now);
    }
  }

  // alloc-cold: a report
  String describe() {
    if (frames == 0) return 'no pages counted';
    String per(int n) => (n / frames).toStringAsFixed(1);
    String on(int n) => probes == 0 ? '-' : (n / probes).toStringAsFixed(1);
    return 'pages changed a frame of ${chunkBytes >> 10} KB: '
        '${[for (var p = 0; p < changed.length; p++) '${_poolNames[p]} ${per(changed[p])}'].join(', ')}; '
        'lines of 64 bytes changed a frame: '
        '${[for (var p = 0; p < lines.length; p++) '${_poolNames[p]} ${per(lines[p])}'].join(', ')}; '
        'pages changed in the last five frames: '
        '${[for (var p = 0; p < behind.length; p++) '${_poolNames[p]} ${per(behind[p])}'].join(', ')}; '
        'value word writes ${per(wordWrites)} a frame; '
        'sets made ${per(spawns)}, let go ${per(releases)} and given records '
        '${per(recordsAdded)} and bytes ${per(bytesAdded)} a frame; bytes copied a frame by the writer '
        '${per(writerCopied)} and as ranges ${per(rangesCopied)}; '
        '${arena.describe(frames)}; bytes a probed begin copied: '
        'entities ${on(probed[0])}, tables ${on(probed[1])}, pools '
        '${on(probed[2])}, chunks ${on(probed[3])} in $probes begins, '
        '$probeMisses missed, the writer counting ${on(probedWriter)}; '
        'sets made by name ${(made.entries.toList()..sort((x, y) => y.value - x.value)).take(8).map((e) => '${e.key} ${e.value}').join(', ')}; '
        'frames with a structure move $structMoves, with a snapshot read '
        '$snapMoves, answers emptied ${per(foundClears)} a frame, of $frames';
  }

  // alloc-cold: a census, which route_bench asks for
  /// The writer's begin of [frame], which tells the census what it copied
  /// by region. The slot that it takes is filled with a pattern first, and
  /// each byte that no longer holds it was copied. The bytes that it did
  /// not copy get those of the slot published last, which they held.
  bool probedBegin(_PropRows r, int frame) {
    final c = this, l = r._w.layout, n = r._w.slots;
    final held = r._w.describeHolds();
    var pred = -1;
    for (var k = 1; k <= n; k++) {
      final s = (r._log.latest + k) % n;
      if (s == r._log.latest) continue;
      if (RegExp('reader [0-9]+:[0-9 ]* $s( |,|\$)').hasMatch(held)) continue;
      pred = s;
      break;
    }
    if (pred < 0 || r._log.slotFrames[pred] < 0) {
      c.probeMisses++;
      return r._w.begin(frame);
    }
    final arena = Pointer<Uint8>.fromAddress(
      r._w.describe().addresses[pred],
    ).asTypedList(l.size);
    final from = l.persistent;
    final saved = Uint8List.fromList(Uint8List.sublistView(arena, from));
    arena.fillRange(from, arena.length, 0xA5);
    final ok = r._w.begin(frame);
    if (!ok || r._w.slot != pred) {
      c.probeMisses++;
      arena.setRange(from, arena.length, saved);
      return ok;
    }
    c.probes++;
    c.probedWriter += r._w.copiedBytes;
    // A byte that the begin did not copy held what the slot published last
    // holds, and gets it from there.
    final last = Pointer<Uint8>.fromAddress(
      r._w.describe().addresses[r._log.latest],
    ).asTypedList(l.size);
    for (var at = from; at < arena.length; at += chunkBytes) {
      var copied = 0;
      for (var i = at; i < at + chunkBytes; i++) {
        if (arena[i] != 0xA5) {
          copied++;
        } else {
          arena[i] = last[i];
        }
      }
      final r = at < l.chunkTable
          ? 0
          : at < l.poolData.first
          ? 1
          : at < l.chunkStart
          ? 2
          : 3;
      c.probed[r] += copied;
    }
    return ok;
  }

  // alloc-cold: a census, which route_bench asks for
  /// Counts the pages of the published slot [s] of [r] that changed.
  void pages(_PropRows r, int s) {
    final c = this;
    Uint8List u8(TypedData v) =>
        v.buffer.asUint8List(v.offsetInBytes, v.lengthInBytes);
    c.arena.take(
      Pointer<Uint8>.fromAddress(
        r._w.describe().addresses[s],
      ).asTypedList(r._w.layout.size),
      r._w.layout,
      c.frames + 1,
    );
    c.take([
      u8(r._crcs[s]),
      u8(r._infos[s]),
      u8(r._bits[s]),
      u8(r._indexes[s]),
      u8(r._parents[s]),
      r._byteViews[s],
    ]);
  }
}

/// The whole arena of the published slot by region, as the writer's
/// begin copies it. The pages that differ from the frame before and those
/// that changed in the last five frames, and the 64-byte lines changed.
final class _ArenaCensus {
  static const names = ['head', 'entities', 'tables', 'pools', 'chunks'];
  Uint8List? kept;
  Int32List seen = Int32List(0);
  final changed = List<int>.filled(names.length, 0);
  final behind = List<int>.filled(names.length, 0);
  final lines = List<int>.filled(names.length, 0);

  /// The frame that last stamped each page through [_PropRows.stamped], by
  /// page, and per pool the pages stamped a frame and in the last five.
  Int32List stampAt = Int32List(0);
  final stampPool = Int32List(0x10000);

  /// Per component, the entities that its change log held, summed.
  final logs = List<int>.filled(8, 0);
  final stamped = List<int>.filled(16, 0),
      stampedBehind = List<int>.filled(16, 0);

  void stamp(int pool, int page, int frame) {
    if (page >= stampAt.length) return;
    stampPool[page] = pool;
    if (stampAt[page] == frame) return;
    stampAt[page] = frame;
    stamped[pool]++;
  }

  // alloc-cold: a census, which route_bench asks for
  void take(Uint8List now, Layout l, int frame) {
    final was = kept;
    if (was == null || was.length != now.length) {
      kept = Uint8List.fromList(now);
      seen = Int32List(now.length >> chunkShift);
      stampAt = Int32List(now.length >> chunkShift);
      return;
    }
    final head = Uint32List.sublistView(now, 0, 256);
    for (var c = 0; c < l.slots.components && c < logs.length; c++) {
      logs[c] += head[Header.logLengths + c];
    }
    for (var p = 0; p < stampAt.length; p++) {
      if (stampAt[p] > 0 && stampAt[p] > frame - 5) {
        stampedBehind[stampPool[p]]++;
      }
    }
    for (var at = 0; at < now.length; at += chunkBytes) {
      final page = at >> chunkShift;
      final r = at < l.persistent
          ? 0
          : at < l.chunkTable
          ? 1
          : at < l.poolData.first
          ? 2
          : at < l.chunkStart
          ? 3
          : 4;
      var hit = false;
      for (var line = at; line < at + chunkBytes; line += 64) {
        for (var i = line; i < line + 64; i++) {
          if (now[i] != was[i]) {
            lines[r]++;
            hit = true;
            break;
          }
        }
      }
      if (hit) {
        changed[r]++;
        seen[page] = frame;
      }
      if (seen[page] > 0 && seen[page] > frame - 5) behind[r]++;
    }
    was.setAll(0, now);
  }

  // alloc-cold: a report
  String describe(int frames) {
    String per(List<int> n) => [
      for (var r = 0; r < names.length; r++)
        '${names[r]} ${(n[r] / frames).toStringAsFixed(1)}',
    ].join(', ');
    String pools(List<int> n) => [
      for (var p = 0; p < 6; p++) '$p ${(n[p] / frames).toStringAsFixed(1)}',
    ].join(', ');
    return 'arena pages changed a frame: ${per(changed)}; in the last five '
        'frames: ${per(behind)}; lines: ${per(lines)}; pool pages stamped '
        'a frame: ${pools(stamped)}; in the last five: '
        '${pools(stampedBehind)}; change logs a frame by component: '
        '${pools(logs)}';
  }
}
