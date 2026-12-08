import 'dart:typed_data';

/// A session's frame gaps as counts per tenth of a millisecond up to 1 s.
/// Its memory stays the same however long the session runs.
final class GapStats {
  static const _buckets = 10000;
  final _counts = Int32List(_buckets + 1);

  /// The gaps added so far.
  int count = 0;

  /// The gaps over 40 ms.
  int over40 = 0;

  /// The longest gap in ms.
  double max = 0;

  /// Adds a gap of [ms].
  void add(double ms) {
    count++;
    if (ms > 40) over40++;
    if (ms > max) max = ms;
    final i = (ms * 10).round();
    _counts[i < 0
        ? 0
        : i > _buckets
        ? _buckets
        : i]++;
  }

  /// Returns the gap at the fraction [p] of the sorted gaps, to a tenth of
  /// a millisecond. A gap over 1 s reads as [max].
  double percentile(double p) {
    final target = ((count - 1) * p).round();
    var seen = 0;
    for (var i = 0; i < _buckets; i++) {
      seen += _counts[i];
      if (seen > target) return i / 10;
    }
    return max;
  }
}
