import 'package:prismarine_frame/prismarine_frame.dart';

/// Sets of frame roles for draws that a builder keeps from frame to frame
/// while their bytes change, such as the vertices of an emitter's
/// particles. Each set has one role per part, named by [prefix], the number
/// of the set and the part. A set given back is taken again first, so an
/// isolate has as many sets as draws held them at once.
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
