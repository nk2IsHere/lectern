// The values of the bounce light for one scene, read from the mod's
// look/bounce.yml.
import 'package:yaml/yaml.dart';

/// The values of the section `bounce`.
class BounceValues {
  double strength = 1, mood = 0;
  double ambient = 0, sun = 1, whiten = 0, lamps = 1, baked = 1, day = 0;
  List<double> zenith = const [0, 0, 0], horizon = const [0, 0, 0];
  List<double> ground = const [0, 0, 0];

  /// The lowest and the highest corner of the voxel copy, or null for the
  /// whole scene.
  List<double>? box;

  /// The factor of the light that blocks emit.
  double glow = 1;

  /// The updates in a frame until a new scene has a light, or null for the
  /// look's own count.
  int? rush;

  /// 1 to show the probes, 2 to show the cells by the light of their sides.
  int view = 0;

  BounceValues();

  // alloc-cold: a change of the scene or of an option.
  /// Reads the values of [scene] from the text [yaml]. Throws a
  /// [FormatException] for a text of another form.
  factory BounceValues.read(String yaml, String scene) {
    final doc = loadYaml(yaml);
    if (doc is! Map) {
      throw const FormatException('bounce.yml is not a map of sections.');
    }
    final out = BounceValues().._apply(doc['defaults'], 'defaults');
    final scenes = doc['scenes'];
    if (scenes is! Map?) {
      throw const FormatException('bounce.yml: scenes is not a map.');
    }
    return out.._apply(scenes?[scene], 'scenes.$scene');
  }

  void _apply(Object? sections, String where) {
    if (sections == null) return;
    final values = sections is Map ? sections['bounce'] : null;
    if (sections is! Map || sections.length != 1 || values is! Map) {
      throw FormatException('bounce.yml: $where has one section, bounce.');
    }
    for (final MapEntry(:key, :value) in values.entries) {
      _set('$key', value, '$where.bounce.$key');
    }
  }

  void _set(String name, Object? value, String where) {
    double number() => value is num
        ? value.toDouble()
        : throw FormatException('bounce.yml: $where is not a number.');
    List<double> numbers(int n) =>
        value is List && value.length == n && value.every((v) => v is num)
        ? [for (final v in value) (v as num).toDouble()]
        : throw FormatException('bounce.yml: $where is not $n numbers.');
    switch (name) {
      case 'strength':
        strength = number();
      case 'mood':
        mood = number().clamp(0, 1);
      case 'ambient':
        ambient = number();
      case 'whiten':
        whiten = number();
      case 'sun':
        sun = number();
      case 'lamps':
        lamps = number();
      case 'baked':
        baked = number();
      case 'day':
        day = number();
      case 'zenith':
        zenith = numbers(3);
      case 'horizon':
        horizon = numbers(3);
      case 'ground':
        ground = numbers(3);
      case 'box':
        final b = numbers(6);
        box = b.every((v) => v == 0) ? null : b;
      case 'glow':
        glow = number();
      case 'view':
        view = number().round();
      default:
        throw FormatException('bounce.yml: $where is no value of the light.');
    }
  }
}
