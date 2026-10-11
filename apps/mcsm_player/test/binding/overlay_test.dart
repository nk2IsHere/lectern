import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_player/src/binding/overlay.dart';

void main() {
  test('the overlay is Text Background Color while Runtime: Visible; alpha '
      'clamped to [0, 1]; hidden or absent → null', () {
    Object? Function(String) props(bool visible, List<double>? color) =>
        (k) => switch (k) {
          'Runtime: Visible' => visible,
          'Text Background Color' => color,
          _ => null,
        };
    expect(overlayColor(props(true, [0.0, 0.0, 0.0, 1.0]))!.a, 1.0);
    expect(overlayColor(props(true, [0.0, 0.0, 0.0, 0.25]))!.a, 0.25);
    expect(overlayColor(props(true, [0.0, 0.0, 0.0, 1.4]))!.a, 1.0);
    expect(overlayColor(props(true, [0.0, 0.0, 0.0, -0.2]))!.a, 0.0);
    expect(overlayColor(props(false, [0.0, 0.0, 0.0, 1.0])), isNull);
    expect(overlayColor((_) => null), isNull);
  });
}
