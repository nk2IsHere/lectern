// The key pools of clips in native memory.
part of 'clip.dart';

// alloc-cold: a clip's load.
/// [n] floats of native memory that are freed with the list.
Float32List _nativeFloats(int n) {
  if (n == 0) return Float32List(0);
  final p = malloc<Float>(n);
  final out = p.asTypedList(n, finalizer: malloc.nativeFree);
  _nativeAddress[out] = p.address;
  return out;
}

/// The address of each key pool in native memory.
final _nativeAddress = Expando<int>('native key pool');

// alloc-cold: once per clip that a worker parsed.
/// Moves the pools of [layer]'s samplers into native memory, each pool once
/// for all the samplers that share it. With [heapOnly] a pool that is in
/// native memory already stays where it is.
void _movePools(Map<String, JointTrack> layer, {bool heapOnly = false}) {
  final moved = Map<Float32List, Float32List>.identity();
  void move(_Sampler? s) {
    if (s == null) return;
    final from = s.data;
    if (heapOnly && (from.isEmpty || _nativeAddress[from] != null)) return;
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
