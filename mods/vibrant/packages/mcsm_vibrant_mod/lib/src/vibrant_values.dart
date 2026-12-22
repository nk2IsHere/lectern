// The values of the look for one scene, read from the mod's look/scenes.yml.
import 'dart:math' as math;

import 'package:yaml/yaml.dart';

import 'fog_values.dart';

/// The values of the look for a scene. A new object changes nothing but the
/// shoulder of the curve.
class VibrantValues {
  double strength = 0, threshold = 1, knee = 0, glow = 0;
  double compensation = 0, key = 0, adaptation = 0, lowest = 0, highest = 0;
  double brighter = 0, darker = 0;
  double contrast = 1, start = 0.22, length = 0.4, toe = 1;
  double white = 4, peak = 8;
  double saturation = 1, vibrance = 0;
  final fog = FogValues();
  List<double> shadows = const [1, 1, 1], highlights = const [1, 1, 1];

  /// Reads the values of [scene] from the text [yaml] of a scenes.yml. The
  /// section `display_values` applies when [displayValues] is true and a
  /// section of `groups` for the scenes that it lists. Throws a
  /// [FormatException] for a text of another form.
  factory VibrantValues.read(
    String yaml,
    String scene, {
    required bool displayValues,
  }) {
    final doc = loadYaml(yaml);
    if (doc is! Map) {
      throw const FormatException('scenes.yml is not a map of sections.');
    }
    final out = VibrantValues().._apply(doc['defaults'], 'defaults');
    if (displayValues) out._apply(doc['display_values'], 'display_values');
    final name = scene.toLowerCase();
    if (doc['groups'] case final Map groups) {
      for (final MapEntry(:key, :value) in groups.entries) {
        if (value is! Map || value['scenes'] is! List) {
          throw FormatException('scenes.yml: groups.$key has no scenes.');
        }
        final of = (value['scenes'] as List).map((s) => '$s'.toLowerCase());
        if (of.contains(name)) {
          out._apply({...value}..remove('scenes'), 'groups.$key');
        }
      }
    }
    final scenes = doc['scenes'];
    if (scenes is Map) {
      for (final MapEntry(:key, :value) in scenes.entries) {
        if ('$key'.toLowerCase() == name) out._apply(value, '$key');
      }
    }
    return out;
  }

  VibrantValues();

  void _apply(Object? sections, String where) {
    if (sections == null) return;
    if (sections is! Map) {
      throw FormatException('scenes.yml: $where is not a map.');
    }
    for (final MapEntry(key: section, value: values) in sections.entries) {
      if (values is! Map) {
        throw FormatException('scenes.yml: $where.$section is not a map.');
      }
      for (final MapEntry(:key, :value) in values.entries) {
        _set('$section.$key', value, '$where.$section.$key');
      }
    }
  }

  void _set(String name, Object? value, String where) {
    double number() => value is num
        ? value.toDouble()
        : throw FormatException('scenes.yml: $where is not a number.');
    List<double> tint() =>
        value is List && value.length == 3 && value.every((v) => v is num)
        ? [for (final v in value) (v as num).toDouble()]
        : throw FormatException('scenes.yml: $where is not three numbers.');
    switch (name) {
      case 'bloom.strength':
        strength = number();
      case 'bloom.threshold':
        threshold = number();
      case 'bloom.knee':
        knee = number();
      case 'bloom.glow':
        glow = number();
      case 'exposure.compensation':
        compensation = number();
      case 'exposure.key':
        key = number();
      case 'exposure.adaptation':
        adaptation = number();
      case 'exposure.lowest':
        lowest = number();
      case 'exposure.highest':
        highest = number();
      case 'exposure.brighter':
        brighter = number();
      case 'exposure.darker':
        darker = number();
      case 'curve.contrast':
        contrast = number();
      case 'curve.start':
        start = number();
      case 'curve.length':
        length = number();
      case 'curve.toe':
        toe = number();
      case 'curve.white':
        white = number();
      case 'curve.peak':
        peak = number();
      case 'colour.saturation':
        saturation = number();
      case 'colour.vibrance':
        vibrance = number();
      case 'colour.shadows':
        shadows = tint();
      case 'colour.highlights':
        highlights = tint();
      default:
        if (name.startsWith('fog.') && fog.set(name.substring(4), number())) {
          return;
        }
        throw FormatException('scenes.yml: $where is no value of the look.');
    }
  }

  /// The end of the curve's linear part and the curve there.
  double get lineEnd => start + (1 - start) * length / contrast;
  double get lineTop => start + (1 - start) * length;

  /// Returns the filmic curve at [x] with the brightest value [peak], before
  /// [whiteScale], as grade.frag computes it.
  double curve(double x, {double peak = 1}) {
    if (x >= lineEnd) {
      final room = peak - lineTop;
      return peak - room * math.exp(-contrast * (x - lineEnd) / room);
    }
    final t = (x / start).clamp(0.0, 1.0);
    final line = start + contrast * (x - start);
    final low = start * math.pow(x / start, toe);
    return low + (line - low) * t * t * (3 - 2 * t);
  }

  /// The factor that brings the curve at [white] to 1.
  double get whiteScale => 1 / curve(white);
}
