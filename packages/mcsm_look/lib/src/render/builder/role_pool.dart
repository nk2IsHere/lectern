import 'dart:typed_data';

import 'package:prismarine_frame/prismarine_frame.dart';

/// Sets of frame roles for draws that a builder keeps from frame to frame
/// while their bytes change, such as the vertices of an emitter's
/// particles. Each set has one role per part, named by [prefix], the number
/// of the set and the part. A set given back is taken again first. An
/// isolate then has as many sets as draws held them at once.
final class RolePool {
  RolePool(this.prefix, this.parts);
  final String prefix;
  final List<String> parts;
  final _made = <List<FrameRole>>[];
  final _free = <List<FrameRole>>[];

  /// Returns a set of roles that no kept draw holds.
  List<FrameRole> take() =>
      _free.isNotEmpty ? _free.removeLast() : _newSet(_made.length);

  // alloc-cold: more kept draws at once than before.
  List<FrameRole> _newSet(int n) {
    final set = [for (final p in parts) FrameRole('$prefix $n $p')];
    _made.add(set);
    return set;
  }

  /// Gives back [set] once its draw is gone.
  void give(List<FrameRole> set) => _free.add(set);
}

/// The bytes that a kept draw gives a role in each frame, copied into three
/// buffers that take turns and grow as the bytes need. A plan that holds the
/// bytes of a frame keeps them while two more frames write the others.
final class RoleBytes {
  // alloc: once per kept draw
  final _all = List<Uint8List>.filled(3, _empty);
  int _at = 0;

  static final _empty = Uint8List(0);

  /// Returns a copy of [bytes] in the next buffer.
  Uint8List copy(Uint8List bytes) {
    _at = (_at + 1) % 3;
    final n = bytes.length;
    if (_all[_at].length < n) _grow(n);
    // alloc: a view of a kept buffer a frame
    return Uint8List.sublistView(_all[_at], 0, n)..setAll(0, bytes);
  }

  // alloc-cold: more bytes than in any frame before.
  void _grow(int n) => _all[_at] = Uint8List(n + (n >> 1));
}
