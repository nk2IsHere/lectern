// A replica's reads of the values of its named sets from the sim's
// published store, in place of its own records.
part of 'property_store.dart';

/// With `-DMCSM_PROPS_READ_CHECK=true` each value read in place is compared
/// with the replica's own, which a run of the routes proves the reads with.
const _checkReads = bool.fromEnvironment('MCSM_PROPS_READ_CHECK');

/// Added to the deep versions read in place, which keeps them apart from a
/// replica's own.
const _backedVersions = 1 << 40;

extension PropSetBacked on PropSet {
  /// The entity of this set in [b]'s bound frame, found by the set's store
  /// key or by its id in the published store, or 0 when the published store
  /// has no such set.
  int _backedIn(PropsReader b) {
    if (_backAt != b.serial) {
      _backAt = b.serial;
      final k = storeKey;
      _backE = k != null
          ? b.setOf(k)
          : _simId > 0
          ? b.setOfId(_simId)
          : 0;
    }
    return _backE > 0 && b.live(_backE) ? _backE : 0;
  }

  /// [crc]'s value from [b]'s bound frame, of set [e] or with its parents.
  /// A value of the object form is the replica's own, which the delta still
  /// brings whole.
  PropValue? _backedGet(PropsReader b, int e, int crc, {required bool own}) {
    b.inPlace++;
    final rec = own ? b.own(e, crc) : b.get(e, crc);
    final PropValue? v;
    if (rec < 0) {
      v = null;
    } else if (b.formAt(rec) == _formObject && store.appliesDelta) {
      v = own ? _ownValue(crc) : _localGet(crc);
    } else {
      v = b.recordValue(rec, crc);
    }
    if (_checkReads && store.appliesDelta) {
      final mine = own ? _ownValue(crc) : _localGet(crc);
      if (!_sameRead(v, mine)) {
        throw StateError(
          '$name: key $crc reads ${v?.type} ${v?.value} in place, '
          '${mine?.type} ${mine?.value} in the replica',
        );
      }
    }
    return v;
  }
}

extension PropSetBackedOwn on PropSet {
  /// [crc]'s own value in set [e] of [b]'s bound frame, the replica's own for
  /// a value of the object form.
  PropValue? _backedOwn(PropsReader b, int e, int crc) {
    final rec = b.own(e, crc);
    if (rec < 0) return null;
    if (b.formAt(rec) == _formObject && store.appliesDelta) {
      return _ownValue(crc);
    }
    return b.recordValue(rec, crc);
  }
}

bool _sameRead(PropValue? a, PropValue? b) {
  if (a == null || b == null) return a == null && b == null;
  return a.type == b.type && _sameJson(a.value, b.value);
}
