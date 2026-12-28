import 'package:mcsm_game/src/look/bone_trail.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

/// The place of an emitter on a bone at different frame rates.
void main() {
  /// A bone that moves by 6 units a second along x, at [fps] frames a second.
  /// Returns how far the trail is behind it in each of [frames].
  List<double> behind(double fps, int frames) {
    final trail = BoneTrail(), out = Matrix4.zero();
    return [
      for (var i = 0; i < frames; i++)
        () {
          final x = 6 * i / fps;
          trail.next(1 / fps).setFrom(Matrix4.translationValues(x, 0, 0));
          trail.at(out);
          return x - out.getTranslation().x;
        }(),
    ];
  }

  test('the trail is as long at every frame rate', () {
    for (final fps in [30.0, 60.0, 72.0, 120.0, 144.0, 240.0]) {
      final all = behind(fps, 60);
      expect(all.first, 0);
      expect(all.last, closeTo(0.2, 1e-3), reason: '$fps');
    }
  });

  test('at 30 frames a second it is the place of the frame before', () {
    final trail = BoneTrail(), out = Matrix4.zero();
    for (var i = 0; i < 40; i++) {
      final place = Matrix4.rotationY(i * 0.7)
        ..setTranslationRaw(i * 1.1, 2, 3);
      trail.next(1 / 30).setFrom(place);
      final before = i == 0
          ? place
          : (Matrix4.rotationY((i - 1) * 0.7)
              ..setTranslationRaw((i - 1) * 1.1, 2, 3));
      trail.at(out);
      expect(out.storage, before.storage);
    }
  });

  test('a frame without time and a new bone', () {
    final trail = BoneTrail(), out = Matrix4.zero();
    void step(double dt, double x) {
      trail.next(dt).setFrom(Matrix4.translationValues(x, 0, 0));
      trail.at(out);
    }

    step(1 / 30, 1);
    step(1 / 30, 2);
    for (var i = 0; i < 30; i++) {
      step(0, 3);
    }
    expect(out.getTranslation().x, closeTo(1, 1e-6));
    trail.clear();
    step(1 / 30, 9);
    expect(out.getTranslation().x, 9);
  });
}
