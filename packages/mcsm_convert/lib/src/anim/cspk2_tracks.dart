// S2's compressed skeletal keys (CSPK2) into per-channel tracks.
part of 'anim_convert.dart';

/// Stored → local translation for the bone a track belongs to.
typedef _ToLocal = List<double> Function(double x, double y, double z);

/// Adds every bone of [s] to [layer]: translation and rotation keys at their
/// own times, plus, where a channel's last key comes before the clip's end
/// and still moves, the exe's value at the end. The exe never clamps the
/// fraction past a channel's last key, so it extrapolates there, while glTF
/// holds (formats/telltale/visual/animation.md
/// "CompressedSkeletonPoseKeys2 (S2)", playback). [bind] gives the bone's
/// track and its local transform, or null to skip the bone.
void _cspk2Tracks(
  SkeletalTracks s,
  double length,
  _Layer layer,
  (_Track, _ToLocal)? Function(int bone, bool homogeneous) bind,
) {
  final homogeneous = s.flags & 0x200 != 0;
  for (var bi = 0; bi < s.bones.length; bi++) {
    final b = bind(s.bones[bi], homogeneous);
    if (b == null) continue;
    final (tr, toLocal) = b;
    final tTimes = tr.tTimes = <double>[];
    if (s.translations[bi] case final c?) {
      for (var k = 0; k < c.length; k++) {
        tTimes.add(c.times[k]);
        tr.t.addAll(
          toLocal(c.values[k * 3], c.values[k * 3 + 1], c.values[k * 3 + 2]),
        );
      }
      if (_endKey(c, length, 3, evalCspk2Translation) case final v?) {
        tTimes.add(length);
        tr.t.addAll(toLocal(v[0], v[1], v[2]));
      }
    }
    if (s.rotations[bi] case final c?) {
      for (var k = 0; k < c.length; k++) {
        tr.times.add(c.times[k]);
        tr.q.addAll(c.values.sublist(k * 4, k * 4 + 4));
      }
      if (_endKey(c, length, 4, evalCspk2Rotation) case final v?) {
        tr.times.add(length);
        tr.q.addAll(v);
      }
    }
  }
}

/// The exe's value at [length] when the channel ends earlier and its last
/// segment moves; null when glTF's hold already gives it.
List<double>? _endKey(
  ChannelKeys c,
  double length,
  int width,
  List<double> Function(ChannelKeys, double) eval,
) {
  final n = c.length;
  if (n < 2 || !(length > c.times[n - 1])) return null;
  var moves = false;
  for (var j = 0; j < width; j++) {
    if (c.values[(n - 1) * width + j] != c.values[(n - 2) * width + j]) {
      moves = true;
    }
  }
  return moves ? eval(c, length) : null;
}

/// One channel's glTF keys: strictly increasing times (equal times keep the
/// last key); rotations unit length and hemisphere-continuous.
(Float32List, Float32List) _finishChannel(
  List<double> times,
  List<double> values,
  int width,
  String what,
) {
  final ts = <double>[], vs = <double>[];
  for (var k = 0; k < times.length; k++) {
    var key = values.sublist(k * width, k * width + width);
    if (width == 4) {
      final l = sqrt(key.fold(0.0, (a, x) => a + x * x));
      if (!(l > 0)) throw TelltaleFormatError('$what: zero rotation at key $k');
      key = [for (final x in key) x / l];
    }
    if (ts.isNotEmpty && times[k] < ts.last) {
      throw TelltaleFormatError('$what: key times decrease at key $k');
    }
    if (ts.isNotEmpty && times[k] == ts.last) {
      ts.removeLast();
      vs.removeRange(vs.length - width, vs.length);
    }
    ts.add(times[k]);
    vs.addAll(key);
  }
  if (width == 4) {
    for (var k = 1; k < ts.length; k++) {
      var dot = 0.0;
      for (var c = 0; c < 4; c++) {
        dot += vs[k * 4 + c] * vs[(k - 1) * 4 + c];
      }
      if (dot < 0) {
        for (var c = 0; c < 4; c++) {
          vs[k * 4 + c] = -vs[k * 4 + c];
        }
      }
    }
  }
  return (Float32List.fromList(ts), Float32List.fromList(vs));
}
