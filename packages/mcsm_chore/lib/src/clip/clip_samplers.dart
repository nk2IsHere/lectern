// The clips' samplers as the pose store's asset tables copy them.
part of 'clip.dart';

/// One track's keys: [n] key times from [t0] and their values of [width]
/// floats from [v0] in [data].
abstract interface class KeySampler {
  Float32List get data;
  int get t0;
  int get n;
  int get v0;
  int get width;

  /// The value of the earlier key holds until the next one.
  bool get step;

  /// The key times never decrease and none is NaN.
  bool get sorted;

  /// The value of a track with one key.
  Float32List get oneValue;
}

/// The address of [data] in native memory, null for a list on the heap.
int? keyPoolAddress(Float32List data) => _nativeAddress[data];

extension ClipSamplers on Clip {
  /// The rotation sampler of [j], null without a rotation track.
  KeySampler? rotationOf(ClipJoint j) => j._rotation;

  /// The translation sampler of [j], null without a translation track.
  KeySampler? translationOf(ClipJoint j) => j._translation;

  // alloc-cold: a clip's first plan
  /// Moves the key pools that are on the heap into native memory. The
  /// values stay the same.
  void nativePools() {
    _movePools(pose, heapOnly: true);
    _movePools(additive, heapOnly: true);
  }

  /// The animation translation scale of clip node [i] of a joint without
  /// flag 0x200, null for any other joint.
  Vector3? animScaleOf(String name, int i) => _animScaleOf(name, i);
}
