// The budget of the lights of glowing blocks, for the light list of
// block_lights.dart and for the lamps of the relit scenes (look_lamps.dart).
import 'dart:math' as math;
import 'dart:typed_data';

import '../frame_source.dart' show SceneAgent;

/// The seconds in which a lamp comes and goes at the border of the budget.
const _fade = 0.4;

/// The goal of a light without a place in the list while the others are chosen.
const _waits = -1.0;

/// What the budget keeps of a glowing block's light from frame to frame.
mixin LampShare {
  /// The share of its strength, 0 to 1, and the one it goes to.
  double level = 0, goal = 0;

  /// The share of its shadow that shows, 0 to 1. A shadow that came or went at
  /// once in the middle of a shot would change the room.
  double dark = 0;

  /// How much it lights of the view, 0 for a light out of it.
  double score = 0;

  /// Whether it has a shadow and was in the view of the last frame.
  bool shadows = false, seen = false;

  /// Whether its light has no shadow in any case.
  bool get open => false;

  /// Whether it is on a thing that moves. The maps around it are then new in
  /// every frame, which costs as much as those of the whole scene once.
  bool moves = false;

  /// Sets the score of a light of [reach] and [strength] in the view whose
  /// distance from the camera has the square [distance2].
  void rate(double reach, double strength, double distance2) {
    score = reach * reach * strength / (distance2 + 4);
    // One that is chosen already stays before one of the same size.
    if (goal > 0) score *= 1.3;
  }
}

/// The characters of a shot that are nearest to the camera. A lamp beside them
/// needs its shadow more than a large one at the end of a street.
final class LampPeople {
  static const _most = 8;

  /// How much more a lamp counts that is right beside one of them.
  static const _weight = 8.0;

  /// The place of each at the height of the chest and the square of its
  /// distance from the camera.
  // alloc: once per list of lamps
  final _at = Float64List(4 * _most);
  int count = 0;

  /// The camera's place and its forward axis.
  // alloc: as above
  final _eye = Float64List(6);

  /// Starts the list of a frame whose camera is at [ex], [ey] and [ez] and
  /// looks along [fx], [fy] and [fz].
  void begin(double ex, double ey, double ez, double fx, double fy, double fz) {
    count = 0;
    _eye
      ..[0] = ex
      ..[1] = ey
      ..[2] = ez
      ..[3] = fx
      ..[4] = fy
      ..[5] = fz;
  }

  /// Takes [a] when it is a character in front of the camera and nearer than
  /// the farthest of a full list.
  void add(SceneAgent a) {
    if (a.bones == null || !a.visible) return;
    final at = _at, e = _eye, w = a.world;
    final x = w[12], y = w[13] + 1, z = w[14];
    final dx = x - e[0], dy = y - e[1], dz = z - e[2];
    if (dx * e[3] + dy * e[4] + dz * e[5] < 0) return;
    final far = dx * dx + dy * dy + dz * dz;
    // The place in the list, which the farther ones leave.
    var k = count < _most ? count++ : _most;
    while (k > 0 && at[4 * k - 1] > far) {
      k--;
      if (k + 1 < _most) at.setRange(4 * k + 4, 4 * k + 8, at, 4 * k);
    }
    if (k == _most) return;
    at
      ..[4 * k] = x
      ..[4 * k + 1] = y
      ..[4 * k + 2] = z
      ..[4 * k + 3] = far;
  }

  /// The score that the light on them adds to a lamp of [reach] and [strength]
  /// at [x], [y] and [z].
  double scoreOf(double x, double y, double z, double reach, double strength) {
    var sum = 0.0;
    for (var k = 0; k < count; k++) {
      final dx = _at[4 * k] - x, dy = _at[4 * k + 1] - y;
      final dz = _at[4 * k + 2] - z;
      final near = 1 - (dx * dx + dy * dy + dz * dz) / (reach * reach);
      if (near > 0) sum += near * near / (_at[4 * k + 3] + 4);
    }
    return _weight * reach * reach * strength * sum;
  }
}

/// Gives the [most] lights of [all] with the highest scores their goal and the
/// first [shadows] of them a shadow. A light keeps the shadow that it has while
/// it is among twice that number. Of those that move only the first has one.
/// With a list of [room] lights a new one waits until those that fade leave it a
/// place, as the last one of a full list would go out at once.
void chooseLamps(List<LampShare> all, int most, int shadows, {int? room}) {
  var given = 0, moving = 0, places = room ?? all.length;
  if (room != null) {
    for (var i = 0; i < all.length; i++) {
      if (all[i].level > 0 && all[i].score > 0) places--;
    }
  }
  for (var n = 0; n < most; n++) {
    LampShare? best;
    for (var i = 0; i < all.length; i++) {
      final l = all[i];
      if (l.goal == 0 &&
          l.score > 0 &&
          (best == null || l.score > best.score)) {
        best = l;
      }
    }
    if (best == null) break;
    if (best.level <= 0 && --places < 0) {
      best.goal = _waits;
      continue;
    }
    best.goal = 1;
    best.shadows =
        !best.open &&
        given < shadows &&
        (!best.moves || moving == 0) &&
        (n < shadows || best.shadows && n < shadows * 2);
    if (best.shadows) given++;
    if (best.shadows && best.moves) moving++;
  }
  for (var i = 0; i < all.length; i++) {
    final l = all[i];
    if (l.goal > 0) continue;
    l
      ..goal = 0
      ..shadows = false;
  }
}

/// Moves the level of [l] towards its goal and its shadow towards all or none
/// of it in a frame of [step] seconds. [snap] shows them at once, as after a
/// cut. Returns whether it gives light.
bool fadeLamp(LampShare l, double step, {required bool snap}) {
  final seen = l.score > 0, by = step / _fade;
  final whole = l.shadows ? 1.0 : 0.0;
  if (snap || !l.seen || (whole - l.dark).abs() <= by) {
    l.dark = whole;
  } else {
    l.dark += whole > l.dark ? by : -by;
  }
  if (!seen) {
    l.level = 0;
  } else if (snap || !l.seen) {
    // The sphere of a light that comes into the view touches its border.
    l.level = l.goal;
  } else if (l.level < l.goal) {
    l.level = math.min(l.goal, l.level + by);
  } else {
    l.level = math.max(l.goal, l.level - by);
  }
  l.seen = seen;
  if (l.level > 0) return true;
  l.dark = 0;
  return l.shadows = false;
}
