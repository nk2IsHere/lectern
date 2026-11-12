part of 's2_frame_runner.dart';

/// A growable byte buffer reused from frame to frame.
class _Bytes {
  Uint8List bytes = Uint8List(4096);
  int length = 0;
  late ByteData _data = ByteData.sublistView(bytes);

  void reset() => length = 0;

  void _room(int n) {
    if (length + n <= bytes.length) return;
    var size = bytes.length * 2;
    while (size < length + n) {
      size *= 2;
    }
    bytes = Uint8List(size)..setRange(0, length, bytes);
    _data = ByteData.sublistView(bytes);
  }

  /// Appends [b] at the end, then zeros up to a 16-byte boundary.
  void add(Uint8List b, [int? count]) {
    final n = count ?? b.length;
    _room(n + 16);
    bytes.setRange(length, length + n, b);
    length += n;
    while (length % 16 != 0) {
      bytes[length++] = 0;
    }
  }

  void setUint32(int at, int v) => _data.setUint32(at, v, Endian.little);

  void addUint32Pair(int a, int b) {
    _room(8);
    _data
      ..setUint32(length, a, Endian.little)
      ..setUint32(length + 4, b, Endian.little);
    length += 8;
  }
}

/// A list compared by the identity of its items (a draw's frame blocks:
/// the builder's roles and kept objects), its strings by value.
class _IdentityKey {
  _IdentityKey(this.items)
    : hashCode = Object.hashAll([
        for (final i in items) i is String ? i.hashCode : identityHashCode(i),
      ]);
  final List<Object?> items;
  @override
  final int hashCode;
  @override
  bool operator ==(Object other) {
    if (other is! _IdentityKey || other.items.length != items.length) {
      return false;
    }
    for (var i = 0; i < items.length; i++) {
      final (a, b) = (items[i], other.items[i]);
      if (a is String ? a != b : !identical(a, b)) return false;
    }
    return true;
  }
}

/// `MCSM_S2_PULLED_STATS=1`: every 120 prepares, their time (p50, p90)
/// and how many draws' pulled forms were made new.
class _PulledStats {
  static final on = Platform.environment['MCSM_S2_PULLED_STATS'] == '1';
  final _us = <int>[];
  int made = 0;

  void add(int us, void Function(String)? warn) {
    if (!on) return;
    _us.add(us);
    if (_us.length < 120) return;
    _us.sort();
    warn?.call(
      's2 pulled stats: prepare p50 ${_us[60] / 1000} ms p90 '
      '${_us[108] / 1000} ms max ${_us.last / 1000} ms; $made forms made',
    );
    _us.clear();
    made = 0;
  }
}

final _pulledStats = _PulledStats();
