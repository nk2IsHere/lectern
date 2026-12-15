// The key pools of clips in native memory.
part of 'clip.dart';

// alloc-cold: a clip's load.
/// [n] floats of native memory that are freed with the list.
Float32List _nativeFloats(int n) => n == 0
    ? Float32List(0)
    : malloc<Float>(n).asTypedList(n, finalizer: malloc.nativeFree);

// alloc-cold: once per clip that a worker parsed.
/// Moves the pools of [layer]'s samplers into native memory, each pool once
/// for all the samplers that share it.
void _movePools(Map<String, JointTrack> layer) {
  final moved = Map<Float32List, Float32List>.identity();
  void move(_Sampler? s) {
    if (s == null) return;
    final from = s.data;
    var to = moved[from];
    if (to == null) {
      to = _nativeFloats(from.length)..setAll(0, from);
      moved[from] = to;
    }
    s.data = to;
  }

  for (final t in layer.values) {
    move(t._translation);
    move(t._rotation);
  }
}
