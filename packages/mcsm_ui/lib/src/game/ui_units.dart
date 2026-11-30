import 'dart:ui';

/// S2's UI coordinates in the game's screen: the screen is
/// [screenHeight] units high with y up and 0 at its centre, as the UI
/// scenes place their agents [LOCAL Ep201 cooked agents].
final class UiUnits {
  const UiUnits(this.screen);

  /// The height of the screen in UI units: the UI camera's view at the
  /// scenes' plane.
  static const screenHeight = 10.795;

  /// The game's screen, local to the screen's widget.
  final Rect screen;

  /// Logical pixels per UI unit.
  double get scale => screen.height / screenHeight;

  /// The point at ([x], [y]) in UI units, in the screen widget's pixels.
  Offset at(double x, double y) =>
      Offset(screen.width / 2 + x * scale, screen.height / 2 - y * scale);

  /// [units] in logical pixels.
  double px(double units) => units * scale;
}
