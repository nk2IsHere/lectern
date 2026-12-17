import 'dart:ffi';
import 'dart:typed_data';

/// A store that the pose mix also writes each placed agent's pose into, in
/// the pose pool of its slot that is open for writes. Each joint has seven
/// floats there, as in `PoseWorld`.
abstract interface class PoseTarget {
  /// The address of the pose pool's first float in each slot.
  List<int> get poolAddresses;

  /// The floats of the pose pool in each slot.
  int get poolFloats;

  /// The slot open for writes, -1 while none is.
  int get openSlot;

  /// The frame of the open slot.
  int get openFrame;
}

/// The pose pool of each slot of a [PoseTarget] as bits, on one isolate.
final class PoseTargetViews {
  // alloc-cold: once per target and isolate
  PoseTargetViews(List<int> addresses, int floats)
    : bits = [
        for (final a in addresses)
          Pointer<Uint32>.fromAddress(a).asTypedList(floats),
      ];

  final List<Uint32List> bits;

  /// The values that a worker isolate makes the views from.
  static (List<int>, int)? describe(PoseTarget? t) =>
      t == null ? null : (List.of(t.poolAddresses), t.poolFloats);

  static PoseTargetViews? attach((List<int>, int)? d) =>
      d == null ? null : PoseTargetViews(d.$1, d.$2);
}
