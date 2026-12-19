// The records' info and value words written in place, which the begin of
// the next frame's slot copies as ranges in place of pages.
part of 'property_store.dart';

/// A frame writes about a thousand values over a few dozen records, spread
/// over the pages of the info and the words. A stamp of each page would make
/// the begin of the next slot copy every page that the last five frames
/// wrote, about 200 KB a frame in Beacon Town, for a few KB of records. The writes
/// in place of the info and the words stamp no page. Each frame logs the
/// records that they wrote, each once, and a begin copies the info or the
/// words of each record that the frames since its slot's last frame logged,
/// once, from the slot just published. A slot further behind than the log
/// gets both pools and every set's stamp whole.
const _logFrames = 8;

/// A log entry's kind above its record or entity, the words, the info or
/// a set's version, its stamp in the published store's rows. A write of the
/// stamp in place marks no row changed, which spares the begin a copy of
/// the rows or columns of the chunks of the sets written.
const _logInfo = 1 << 30, _logStamp = 1 << 29;

/// The words and the info words of a record.
const _recordWords = 4;

final class _RecordLog {
  /// Per frame of the last [_logFrames], the records that it wrote.
  final entries = [for (var i = 0; i < _logFrames; i++) Int32List(256)];
  final counts = Int32List(_logFrames);

  /// The last frame that wrote each record's words and info, which logs a
  /// record once a frame and copies it once a begin.
  var wordsAt = Int32List(0), infoAt = Int32List(0), stampAt = Int32List(0);

  /// The frame that each slot of the store last held, -1 for none.
  var slotFrames = Int32List(0);

  /// The slot that the store published last, -1 for none.
  int latest = -1;

  /// The begins so far of a slot further behind than the log.
  int wholes = 0;

  /// Makes the next begin of each slot copy both pools and the stamps
  /// whole, as one further behind than the log does, for a test.
  void forgetAll() {
    for (var s = 0; s < slotFrames.length; s++) {
      if (slotFrames[s] >= 0) slotFrames[s] = 0;
    }
  }

  /// Whether the log holds the frames after [since] up to [frame].
  bool holds(int since, int frame) => frame - since < _logFrames - 1;

  @pragma('vm:prefer-inline')
  void add(int frame, int entry) {
    final f = frame & (_logFrames - 1);
    var e = entries[f];
    final c = counts[f];
    if (c == e.length) {
      // alloc: a frame that writes more records than any before it
      e = entries[f] = Int32List(c * 2)..setRange(0, c, e);
    }
    e[c] = entry;
    counts[f] = c + 1;
  }
}

extension _PropRowsLog on _PropRows {
  // alloc-cold: once per store
  /// A new store's slots, which their first begins copy whole.
  void _newLog(int slots) {
    final log = _log, records = _pools['PropRecords.words']!;
    log.slotFrames = Int32List(slots)..fillRange(0, slots, -1);
    log.counts.fillRange(0, _logFrames, 0);
    log.wordsAt = Int32List(records);
    log.infoAt = Int32List(records);
    log.stampAt = Int32List(_capacity);
    log.latest = -1;
  }

  /// Logs the records of the value words [from] to [to] of the open frame.
  @pragma('vm:prefer-inline')
  void _logWords(int from, int to) {
    final log = _log, at = log.wordsAt, f = frame;
    for (var r = from ~/ _recordWords; r * _recordWords < to; r++) {
      if (at[r] == f) continue;
      at[r] = f;
      log.add(f, r);
    }
  }

  /// Writes info word [k] of the info at [at] and logs its record.
  @pragma('vm:prefer-inline')
  void _setInfo(int at, int k, int v) {
    final i = at + k;
    if (info[i] == v) return;
    info[i] = v;
    final log = _log, r = i ~/ _recordWords, f = frame;
    if (log.infoAt[r] == f) return;
    log.infoAt[r] = f;
    log.add(f, _logInfo | r);
  }

  /// Sets [id]'s stamp to [v] in place and logs it.
  @pragma('vm:prefer-inline')
  void setStamp(int id, double v) {
    final t = _t.props, l = t.locations[id];
    final c = t.archetypeInfo[(l >>> 32) * _entryWords + _stampSlot];
    final i = ((l & 0xFFFFF000) >>> 1) + c + (l & 0xFFF);
    final raw = t.rawF64;
    if (raw[i] == v) return;
    raw[i] = v;
    final log = _log, f = frame;
    if (log.stampAt[id] == f) return;
    log.stampAt[id] = f;
    log.add(f, _logStamp | id);
  }

  /// After a begin of [frame], copies into the open slot the records that
  /// the frames since the slot's last frame wrote in the slot published
  /// last, and starts the frame's log. Returns the bytes copied.
  int _replayLog() {
    final log = _log, s = _w.slot, from = log.latest;
    final since = log.slotFrames[s];
    log.slotFrames[s] = frame;
    var copied = 0;
    if (since >= 0 && from >= 0 && from != s) {
      final si = _infos[from], di = _infos[s];
      final sw = _bits[from], dw = _bits[s];
      if (!log.holds(since, frame)) {
        di.setAll(0, si);
        dw.setAll(0, sw);
        copied = si.lengthInBytes + sw.lengthInBytes;
        log.wholes++;
        // Every set's stamp as well, which the log also no longer holds.
        final t = _t.props, sa = _arenas[from], da = _arenas[s];
        for (var id = 1; id < _w.highWater; id++) {
          if (!_w.isAlive(id) || !t.has(id)) continue;
          final l = t.locations[id];
          final c = t.archetypeInfo[(l >>> 32) * _entryWords + _stampSlot];
          final i = ((l & 0xFFFFF000) >>> 1) + c + (l & 0xFFF);
          da[i] = sa[i];
          copied += 8;
        }
      } else {
        final wordsAt = log.wordsAt, infoAt = log.infoAt;
        final stampAt = log.stampAt, t = _t.props;
        final sa = _arenas[from], da = _arenas[s];
        for (var f = since + 1; f < frame; f++) {
          final k = f & (_logFrames - 1);
          final e = log.entries[k], n = log.counts[k];
          for (var i = 0; i < n; i++) {
            final entry = e[i];
            // A record that a later frame wrote again is copied there.
            if (entry & _logStamp != 0) {
              final id = entry & (_logStamp - 1);
              if (stampAt[id] != f || !_w.isAlive(id) || !t.has(id)) continue;
              final l = t.locations[id];
              final c = t.archetypeInfo[(l >>> 32) * _entryWords + _stampSlot];
              final i = ((l & 0xFFFFF000) >>> 1) + c + (l & 0xFFF);
              da[i] = sa[i];
              copied += 8;
            } else if (entry & _logInfo != 0) {
              final r = entry & (_logStamp - 1);
              if (infoAt[r] != f) continue;
              final a = r * _recordWords;
              di[a] = si[a];
              di[a + 1] = si[a + 1];
              di[a + 2] = si[a + 2];
              di[a + 3] = si[a + 3];
              copied += 16;
            } else {
              if (wordsAt[entry] != f) continue;
              final a = entry * _recordWords;
              dw[a] = sw[a];
              dw[a + 1] = sw[a + 1];
              dw[a + 2] = sw[a + 2];
              dw[a + 3] = sw[a + 3];
              copied += 32;
            }
          }
        }
      }
    }
    log.counts[frame & (_logFrames - 1)] = 0;
    return copied;
  }
}
