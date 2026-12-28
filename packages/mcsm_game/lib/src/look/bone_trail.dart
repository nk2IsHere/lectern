import 'dart:typed_data';

import 'package:vector_math/vector_math.dart';

/// The places of an emitter on a bone in the last frames, each relative to
/// the root of its parent.
///
/// The game draws such an emitter at the bone's place of the frame before,
/// and the streaks behind a fast blade are one frame long. That length
/// shrinks as the frame rate grows. This class gives the place of a fixed
/// time ago, which is that of the frame before at 30 frames per second.
final class BoneTrail {
  /// The age of the place that [add] returns, in seconds.
  static const lag = 1 / 30;

  /// Enough places for [lag] at 420 frames per second.
  static const _length = 15;

  // alloc: once per emitter on a bone
  final _places = [for (var i = 0; i < _length; i++) Matrix4.zero()];
  final _times = Float64List(_length);
  int _newest = 0, _count = 0;
  double _clock = 0;

  /// The matrix for the place of the frame that [add] takes next.
  Matrix4 next(double dt) {
    // A frame without time replaces the last one.
    if (_count == 0 || dt > 0) {
      _newest = (_newest + 1) % _length;
      if (_count < _length) _count++;
      _clock += dt;
    }
    _times[_newest] = _clock;
    return _places[_newest];
  }

  /// Writes the place of [lag] ago into [out], after [next] took that of now.
  /// A younger trail gives its oldest place.
  void at(Matrix4 out) {
    final time = _clock - lag;
    var after = _newest;
    for (var i = 1; i < _count; i++) {
      final before = (_newest - i + _length) % _length;
      // The clock's sum can miss a frame's time by a few bits.
      if (_times[before] > time + 1e-6) {
        after = before;
        continue;
      }
      final span = _times[after] - _times[before];
      final t = span <= 0 ? 0.0 : (time - _times[before]) / span;
      final a = _places[before].storage, b = _places[after].storage;
      final o = out.storage;
      if (t <= 1e-4) {
        o.setAll(0, a);
      } else {
        for (var k = 0; k < 16; k++) {
          o[k] = a[k] + (b[k] - a[k]) * t;
        }
      }
      return;
    }
    out.setFrom(_places[after]);
  }

  /// Forgets the places, as the emitter leaves the bone.
  void clear() {
    _count = 0;
    _clock = 0;
  }
}
