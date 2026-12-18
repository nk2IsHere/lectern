// The records' info and value words written in place, which the begin of
// the next frame's slot copies as ranges in place of pages.
part of 'property_store.dart';

/// A frame writes about a thousand values over a few dozen records, spread
/// over the pages of the info and the words. A stamp of each page made the
/// begin of the next slot copy every page that the last five frames wrote,
/// about 200 KB a frame in Beacon Town, for a few KB of records. The writes
/// in place of the info and the words stamp no page. Each frame logs their
/// ranges instead, and a begin copies the ranges that the frames since its
/// slot's last frame logged from the slot just published. A slot further
/// behind than the log gets both pools whole.
const _logFrames = 8;

/// A log entry's pool, in the entry's first word above its length.
const _logInfo = 1 << 30;

final class _RecordLog {
  /// Per frame of the last [_logFrames], its entries as pairs of the pool
  /// and length, then the first element.
  final entries = [for (var i = 0; i < _logFrames; i++) Int32List(256)];
  final counts = Int32List(_logFrames);

  /// The frame that each slot of the store last held, -1 for none.
  var slotFrames = Int32List(0);

  /// The slot that the store published last, -1 for none.
  int latest = -1;

  /// Whether the log holds the frames after [since] up to [frame].
  bool holds(int since, int frame) => frame - since < _logFrames - 1;

  @pragma('vm:prefer-inline')
  void add(int frame, int pool, int from, int n) {
    final f = frame & (_logFrames - 1);
    var e = entries[f];
    final c = counts[f];
    if (c + 2 > e.length) {
      // alloc: a frame that writes more ranges than any before it
      e = entries[f] = Int32List(e.length * 2)..setRange(0, c, e);
    }
    e[c] = pool | n;
    e[c + 1] = from;
    counts[f] = c + 2;
  }
}

extension _PropRowsLog on _PropRows {
  /// A new store's slots, which their first begins copy whole.
  void _newLog(int slots) {
    final log = _log;
    log.slotFrames = Int32List(slots)..fillRange(0, slots, -1);
    log.counts.fillRange(0, _logFrames, 0);
    log.latest = -1;
  }

  /// Logs the value words [from] to [to] of the open frame.
  @pragma('vm:prefer-inline')
  void _logWords(int from, int to) {
    if (to > from) _log.add(frame, 0, from, to - from);
  }

  /// Writes info word [k] of the info at [at] and logs it.
  @pragma('vm:prefer-inline')
  void _setInfo(int at, int k, int v) {
    final i = at + k;
    if (info[i] == v) return;
    info[i] = v;
    _log.add(frame, _logInfo, i, 1);
  }

  /// After a begin of [frame]: copies into the open slot the ranges that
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
      } else {
        for (var f = since + 1; f < frame; f++) {
          final k = f & (_logFrames - 1);
          final e = log.entries[k], n = log.counts[k];
          for (var i = 0; i < n; i += 2) {
            final head = e[i], at = e[i + 1];
            final len = head & (_logInfo - 1);
            if (head & _logInfo != 0) {
              di.setRange(at, at + len, si, at);
              copied += 4 * len;
            } else {
              dw.setRange(at, at + len, sw, at);
              copied += 8 * len;
            }
          }
        }
      }
    }
    log.counts[frame & (_logFrames - 1)] = 0;
    return copied;
  }
}
