// The player's mouse sensitivity, a factor on the mouse's travel while the
// game turns the camera or moves its reticle by the mouse's relative motion.
// Both seasons' ReticleController reads that motion as the cursor's offset
// from the place that the game re-centred it to [SRC ReticleController.lua
// of both seasons, UpdateMouse]. Neither season has a pref for its speed
// [SRC Menu_Options.lua and Assets.lua of both seasons].
import 'dart:math' as math;

/// The option in the player's render options, in percent of the exe's own
/// speed from 25 to 400. Without it the mouse turns as in the exe.
const mouseSensitivityKey = 'Player - Mouse Sensitivity';

/// The lowest and the highest sensitivity in percent.
const mouseSensitivityMin = 25, mouseSensitivityMax = 400;

/// The sensitivity of [prefs] in percent, 100 by default.
int mouseSensitivityOf(Map<String, String> prefs) =>
    (int.tryParse(prefs[mouseSensitivityKey] ?? '') ?? 100).clamp(
      mouseSensitivityMin,
      mouseSensitivityMax,
    );

/// The slider's share for the sensitivity [percent]. The slider is
/// logarithmic with 25 % at the left end, 100 % in the middle and 400 % at
/// the right end.
double mouseSensitivityShare(int percent) =>
    (math.log(percent / 100) / math.log(4) + 1) / 2;

/// The option's value for the slider's share [v].
String mouseSensitivityValue(double v) =>
    '${(100 * math.pow(4, 2 * v.clamp(0.0, 1.0) - 1)).round()}';

/// The step of the slider. A step multiplies the sensitivity by the fourth
/// root of 2, and 50 %, 100 % and 200 % are steps.
const mouseSensitivityStep = 1 / 16;

/// Returns true when the sensitivity applies to the game's cursor. It does
/// while the game hides its cursor and re-centres it every frame and no
/// screen shows the platform's pointer. The menus' pointer keeps its speed.
bool scalesLook({
  required bool hidden,
  required bool recentred,
  required bool platformPointer,
}) => hidden && recentred && !platformPointer;

/// The game's cursor [c] with its travel from the place ([ax], [ay]) that
/// the game set last multiplied by [scale] and kept on the render area. At
/// a scale of 1 it is [c] itself.
(double, double) lookCursor(
  (double, double) c,
  double ax,
  double ay,
  double scale,
) => scale == 1
    ? c
    : (
        (ax + (c.$1 - ax) * scale).clamp(0.0, 1.0),
        (ay + (c.$2 - ay) * scale).clamp(0.0, 1.0),
      );

/// The sensitivity over the game's cursor of every platform's mouse, before
/// the cursor is posted to the game. It keeps the place that the game set
/// last and the scale of the player's options.
final class LookScale {
  double _ax = 0.5, _ay = 0.5;
  bool _anchored = false;
  Map<String, String>? _prefs;
  double _scale = 1;

  /// The game set its cursor to ([x], [y]), normalised over the render area.
  void set(double x, double y) {
    _ax = x;
    _ay = y;
    _anchored = true;
  }

  /// The scale of [prefs], read again only when the options change.
  double scaleOf(Map<String, String> prefs) {
    if (!identical(prefs, _prefs)) {
      _prefs = prefs;
      _scale = mouseSensitivityOf(prefs) / 100;
    }
    return _scale;
  }

  /// The game's cursor for [c] with the sensitivity of [prefs], which
  /// applies while [look] holds ([scalesLook]) after the game set its
  /// cursor once.
  (double, double) apply(
    (double, double) c,
    Map<String, String> prefs, {
    required bool look,
  }) => look && _anchored ? lookCursor(c, _ax, _ay, scaleOf(prefs)) : c;
}
