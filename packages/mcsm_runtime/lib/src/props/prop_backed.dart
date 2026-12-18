// A replica's reads of the values of its sets from the sim's published
// store, in place of its own records.
part of 'property_store.dart';

/// Added to the deep versions read in place, which keeps them apart from a
/// replica's own.
const _backedVersions = 1 << 40;

extension PropSetBacked on PropSet {
  /// The entity of this set in [b]'s bound frame, found by the set's store
  /// key, or 0 when the published store has no such set.
  int _backedIn(PropsReader b) {
    if (_backAt != b.serial) {
      _backAt = b.serial;
      final k = storeKey;
      _backE = k == null ? 0 : b.setOf(k);
    }
    return _backE > 0 && b.live(_backE) ? _backE : 0;
  }

  /// [crc]'s value from [b]'s bound frame, of set [e] or with its parents.
  PropValue? _backedGet(PropsReader b, int e, int crc, {required bool own}) {
    b.inPlace++;
    final rec = own ? b.own(e, crc) : b.get(e, crc);
    return rec < 0 ? null : b.recordValue(rec, crc);
  }

  /// [crc]'s own value in set [e] of [b]'s bound frame.
  PropValue? _backedOwn(PropsReader b, int e, int crc) {
    final rec = b.own(e, crc);
    return rec < 0 ? null : b.recordValue(rec, crc);
  }
}
