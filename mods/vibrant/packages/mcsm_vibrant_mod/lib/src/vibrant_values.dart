// The values of the look for one scene, read from the mod's look/scenes.yml.
import 'dart:math' as math;

import 'package:mcsm_look/mcsm_look.dart' show middleGrey;
import 'package:yaml/yaml.dart';

import 'fog_values.dart';

/// The values of the look for a scene. A new object changes nothing.
class VibrantValues {
  double strength = 0, threshold = 1, knee = 0, glow = 0;
  double bright = 0, bloomHighlights = 0;
  double sun = 1, lamps = 1, emissive = 1, sky = 1, gleam = 1;
  double bloomFrom = 2, through = 1, reflectance = 0.04;
  double skyline = 0, relief = 1, occlusion = 1;
  List<double> ambient = const [1, 1, 1], zenith = const [1, 1, 1];
  List<double> water = const [1, 1, 1];
  double waterDepth = 1, causticsBelow = 0;
  double caustics = 1, causticCells = 2, causticSpeed = 1;
  List<double> horizon = const [1, 1, 1], ground = const [0.5, 0.5, 0.5];

  /// The style of the sun's shadows, `soft`, `crisp` or `blocky`.
  String shadowStyle = 'soft';
  double shadowContrast = 1, shadowTexels = 16;
  double compensation = 0, key = 0, adaptation = 0, lowest = 0, highest = 0;
  double brighter = 0, darker = 0;

  /// The share of the filmic curve and its shape.
  double curveStrength = 0, contrast = 1, start = 0.22, length = 0.4, toe = 1;
  final fog = FogValues();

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
      case 'bloom.bright':
        bright = number();
      case 'bloom.highlights':
        bloomHighlights = number();
      case 'light.sun':
        sun = number();
      case 'light.lamps':
        lamps = number();
      case 'light.emissive':
        emissive = number();
      case 'light.sky':
        sky = number();
      case 'light.highlights':
        gleam = number();
      case 'light.bloom_from':
        bloomFrom = number();
      case 'light.through':
        through = number();
      case 'light.reflectance':
        reflectance = number();
      case 'light.occlusion':
        occlusion = number();
      case 'light.skyline':
        skyline = number();
      case 'light.relief':
        relief = number();
      case 'light.ambient':
        ambient = tint();
      case 'light.zenith':
        zenith = tint();
      case 'light.horizon':
        horizon = tint();
      case 'light.ground':
        ground = tint();
      case 'water.tint':
        water = tint();
      case 'water.depth':
        waterDepth = number();
      case 'water.caustics':
        caustics = number();
      case 'water.caustic_cells':
        causticCells = number();
      case 'water.caustic_speed':
        causticSpeed = number();
      case 'water.caustics_below':
        causticsBelow = number();
      case 'shadow.style':
        shadowStyle = const {'soft', 'crisp', 'blocky'}.contains(value)
            ? '$value'
            : throw FormatException(
                'scenes.yml: $where is not soft, crisp or blocky.',
              );
      case 'shadow.contrast':
        shadowContrast = number();
      case 'shadow.texels':
        shadowTexels = number();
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
      case 'curve.strength':
        curveStrength = number();
      case 'curve.contrast':
        contrast = number();
      case 'curve.start':
        start = number();
      case 'curve.length':
        length = number();
      case 'curve.toe':
        toe = number();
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

  /// Returns the filmic curve at [x], as compose.frag computes it.
  double curve(double x) {
    if (x >= lineEnd) {
      final room = 1 - lineTop;
      return 1 - room * math.exp(-contrast * (x - lineEnd) / room);
    }
    final t = (x / start).clamp(0.0, 1.0);
    final line = start + contrast * (x - start);
    final low = start * math.pow(x / start, toe);
    return low + (line - low) * t * t * (3 - 2 * t);
  }

  /// The factor after the curve that keeps the brightness of a middle grey.
  double get greyScale => middleGrey / curve(middleGrey);
}
