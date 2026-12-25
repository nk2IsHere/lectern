// The presets of the look for machines of different speed. Each one sets the
// options of the look that cost time and the scale of the 3D scenes.
import 'vibrant_bounce.dart';
import 'vibrant_fog.dart';
import 'vibrant_look.dart';

/// The option of the scale of the 3D scenes in percent, 100 by default.
const renderScaleKey = 'Render - Scale';

/// A preset, from the fastest to the best looking one.
enum VibrantPreset {
  low('Low', {
    renderScaleKey: '67',
    vibrantShaftsKey: 'off',
    vibrantReflectionsKey: 'off',
    vibrantBounceKey: 'off',
    vibrantContactKey: 'off',
  }),
  medium('Medium', {renderScaleKey: '75', vibrantReflectionsKey: 'off'}),
  high('High', {}),
  ultra('Ultra', {
    vibrantShaftsKey: 'high',
    vibrantBlocksKey: 'high',
    vibrantReflectionsKey: 'high',
    vibrantBounceKey: 'high',
  });

  const VibrantPreset(this.label, this._values);
  final String label;

  /// The options that differ from their defaults.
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

  /// The value of the option [key], or null for its default.
  String? operator [](String key) => _values[key];

  /// Returns the preset whose values [prefs] has, or null for other ones.
  static VibrantPreset? of(Map<String, String> prefs) {
    for (final p in values) {
      if (keys.every((k) => prefs[k] == p[k])) return p;
    }
    return null;
  }
}
