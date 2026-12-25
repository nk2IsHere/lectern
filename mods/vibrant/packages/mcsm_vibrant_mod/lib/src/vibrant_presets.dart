// The presets of the look for machines of different speed. Each one sets the
// options of the look that cost time and the scale of the 3D scenes.
import 'vibrant_bounce.dart';
import 'vibrant_fog.dart';
import 'vibrant_look.dart';

/// The option of the scale of the 3D scenes in percent, 100 by default.
const renderScaleKey = 'Render - Scale';

/// A preset, from the fastest to the best looking one.
enum VibrantPreset {
  low('Low', 1080, {
    vibrantShaftsKey: 'off',
    vibrantReflectionsKey: 'off',
    vibrantBounceKey: 'off',
    vibrantContactKey: 'off',
  }),
  medium('Medium', 1440, {vibrantReflectionsKey: 'off'}),
  high('High', 1800, {}),
  ultra('Ultra', 1 << 20, {
    vibrantShaftsKey: 'high',
    vibrantBlocksKey: 'high',
    vibrantReflectionsKey: 'high',
    vibrantBounceKey: 'high',
  });

  const VibrantPreset(this.label, this.lines, this._values);
  final String label;

  /// The lines that the 3D scenes of a preset have at about the most. A share of
  /// the screen alone would mean four times as many pixels on one screen as on
  /// another.
  final int lines;

  /// The options that differ from their defaults, without the scale.
  final Map<String, String> _values;

  /// The options that a preset sets.
  static const keys = [
    renderScaleKey,
    vibrantShaftsKey,
    vibrantBlocksKey,
    vibrantReflectionsKey,
    vibrantBounceKey,
    vibrantContactKey,
  ];

  /// The scales that the settings offer, in percent.
  static const scales = [50, 67, 75, 85, 100];

  /// The value of the option [key] on a screen of [height] lines, or null for
  /// its default.
  String? valueOf(String key, int height) {
    if (key != renderScaleKey) return _values[key];
    final wanted = 100 * lines / height;
    var best = scales.last;
    for (final s in scales) {
      if ((s - wanted).abs() < (best - wanted).abs()) best = s;
    }
    return best == 100 ? null : '$best';
  }

  /// Returns the preset whose values [prefs] has on a screen of [height] lines,
  /// or null for other ones. Options that nobody has set are [high], also at the
  /// full scale of a large screen.
  static VibrantPreset? of(Map<String, String> prefs, int height) {
    if (!keys.any(prefs.containsKey)) return high;
    for (final p in values) {
      if (keys.every((k) => prefs[k] == p.valueOf(k, height))) return p;
    }
    return null;
  }
}
