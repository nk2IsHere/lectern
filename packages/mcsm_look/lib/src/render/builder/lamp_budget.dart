// The budget of the lights of glowing blocks, for the light list of
// block_lights.dart and for the lamps of the relit scenes (look_lamps.dart).
import 'dart:math' as math;

/// The seconds in which a lamp comes and goes at the border of the budget.
const _fade = 0.4;

/// What the budget keeps of a glowing block's light from frame to frame.
mixin LampShare {
  /// The share of its strength, 0 to 1, and the one it goes to.
  double level = 0, goal = 0;

  /// How much it lights of the view, 0 for a light out of it.
  double score = 0;

  /// Whether it has a shadow and was in the view of the last frame.
  bool shadows = false, seen = false;

  /// Whether its light has no shadow in any case.
  bool get open => false;

  /// Sets the score of a light of [reach] and [strength] in the view whose
  /// distance from the camera has the square [distance2].
  void rate(double reach, double strength, double distance2) {
    score = reach * reach * strength / (distance2 + 4);
    // One that is chosen already stays before one of the same size.
    if (goal > 0) score *= 1.3;
  }
}

/// Gives the [most] lights of [all] with the highest scores their goal and the
/// first [shadows] of them a shadow. A light keeps the shadow that it has while
/// it is among twice that number.
void chooseLamps(List<LampShare> all, int most, int shadows) {
  var given = 0;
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
    best.goal = 1;
    best.shadows =
        !best.open &&
        given < shadows &&
        (n < shadows || best.shadows && n < shadows * 2);
    if (best.shadows) given++;
  }
  for (var i = 0; i < all.length; i++) {
    if (all[i].goal == 0) all[i].shadows = false;
  }
}

/// Moves the level of [l] towards its goal in a frame of [step] seconds.
/// [snap] shows it at once, as after a cut. Returns whether it gives light.
bool fadeLamp(LampShare l, double step, {required bool snap}) {
  final seen = l.score > 0, by = step / _fade;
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
  return l.shadows = false;
}
