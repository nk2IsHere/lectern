// A replica's reads of the values of its named sets from the sim's
// published store, in place of its own records.
part of 'property_store.dart';

/// With `-DMCSM_PROPS_READ_CHECK=true` each value read in place is compared
/// with the replica's own, which a run of the routes proves the reads with.
const _checkReads = bool.fromEnvironment('MCSM_PROPS_READ_CHECK');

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
  PropValue? _backedGet(PropsReader b, int e, int crc, {required bool own}) {
    b.inPlace++;
    final v = own ? b.ownPropValue(e, crc) : b.propValue(e, crc);
    if (_checkReads) {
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

bool _sameRead(PropValue? a, PropValue? b) {
  if (a == null || b == null) return a == null && b == null;
  return a.type == b.type && _sameJson(a.value, b.value);
}
