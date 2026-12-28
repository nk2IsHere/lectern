import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:mcsm_game/mcsm_game.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

/// A hip, a spine on it and a hand on the spine, each a metre further up.
final _skeleton = SkeletonData([
  for (final (i, n) in ['hip', 'spine', 'hand'].indexed)
    SkeletonJoint(
      n,
      i - 1,
      JointValue(Quaternion.identity(), Vector3.zero()),
      const {},
    ),
]);

/// The joints in the character's space when the spine bends by [bend]
/// radians around the third axis.
Float32List _pose(double bend) {
  final z = math.sin(bend / 2), w = math.cos(bend / 2);
  return Float32List.fromList([
    0, 0, 0, 1, 0, 0, 0, //
    0, 0, z, w, 0, 1, 0,
    0, 0, z, w, -math.sin(bend), 1 + math.cos(bend), 0,
  ]);
}

void main() {
  const dt = 1 / 60;
  final owner = Object();

  /// Plays [poses] with the character at the places [at] and returns the
  /// shown poses, null for the session's own.
  List<Float32List?> play(
    PoseEaser e,
    List<Float32List> poses, {
    double Function(int frame)? at,
    double Function(int frame)? turn,
    bool Function(int frame)? cut,
    bool switched = true,
  }) => [
    for (final (i, p) in poses.indexed)
      () {
        e.begin(dt, cut: cut?.call(i) ?? false);
        final half = (turn?.call(i) ?? 0) / 2;
        final place = Float64List.fromList([
          at?.call(i) ?? 0, 0, 0, 0, math.sin(half), 0, math.cos(half), //
        ]);
        return e.ease(1, owner, _skeleton, p, 0, place, () => switched)
            ? Float32List.fromList(e.out)
            : null;
      }(),
  ];

  List<Float32List> jump(int before, int after) => [
    for (var i = 0; i < before; i++) _pose(0),
    for (var i = 0; i < after; i++) _pose(1),
  ];

  /// The hand's place in [p].
  (double, double) hand(Float32List p) => (p[18], p[19]);

  test('a pose that changes in one frame goes over in 0.2 s', () {
    final e = PoseEaser();
    final shown = play(e, jump(5, 20));
    expect(shown.take(5), everyElement(isNull));
    final eased = shown.skip(5).takeWhile((p) => p != null).toList();
    expect(eased.length * dt, closeTo(PoseEaser.time, dt + 1e-9));
    expect(shown.skip(5 + eased.length), everyElement(isNull));
    // The hand stays a metre from the spine on its way.
    var last = 0.0;
    for (final p in eased) {
      final (x, y) = hand(p!);
      expect(x * x + (y - 1) * (y - 1), closeTo(1, 1e-5));
      expect(-x, greaterThanOrEqualTo(last));
      last = -x;
    }
    expect(-hand(eased.first!).$1, lessThan(0.05));
    expect(hand(eased.last!).$1, closeTo(hand(_pose(1)).$1, 1e-6));
    expect(e.eased, 1);
  });

  test('a cut, a new character and a motion of the game stay', () {
    expect(
      play(PoseEaser(), jump(5, 5), cut: (i) => i == 5),
      everyElement(isNull),
    );
    expect(play(PoseEaser(), jump(2, 5)), everyElement(isNull));
    expect(
      play(PoseEaser(), jump(5, 5), switched: false),
      everyElement(isNull),
    );
    final slow = [for (var i = 0; i < 20; i++) _pose(i * 0.06)];
    expect(play(PoseEaser(), slow), everyElement(isNull));
  });

  test('a cut ends what was eased', () {
    final e = PoseEaser();
    final shown = play(e, jump(5, 8), cut: (i) => i == 8);
    expect(shown.sublist(5, 8), everyElement(isNotNull));
    expect(shown.skip(8), everyElement(isNull));
  });

  test('a turn goes over up to 120 degrees', () {
    for (final (degrees, eases) in [(90, true), (130, false)]) {
      final shown = play(
        PoseEaser(),
        // The bent body moves its hand as the character turns.
        [for (var i = 0; i < 20; i++) _pose(1)],
        turn: (i) => i < 5 ? 0 : degrees * math.pi / 180,
      );
      expect(shown[5] != null, eases, reason: '$degrees');
      expect(shown.last, isNull);
    }
  });

  test('a place goes over up to half a metre', () {
    for (final (by, eases) in [(0.3, true), (0.6, false)]) {
      final e = PoseEaser();
      final shown = play(
        e,
        [for (var i = 0; i < 40; i++) _pose(0)],
        // The character walks on over the jump.
        at: (i) => i * 0.02 + (i < 5 ? 0 : by),
      );
      expect(shown[5] != null, eases, reason: '$by');
      if (!eases) continue;
      var last = 4 * 0.02;
      for (var i = 5; i < 40; i++) {
        final x = i * 0.02 + by + (shown[i]?[4] ?? 0);
        expect(x - last, inInclusiveRange(0.0199, 0.06), reason: '$i');
        last = x;
      }
    }
  });
}
