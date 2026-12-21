import 'package:yaml/yaml.dart';

import 'player_mods.dart';

enum ModOptionKind { toggle, choice, slider }

/// A mistake in a mod's `options.yml`, in plain words.
final class ModOptionError implements Exception {
  const ModOptionError(this.message);
  final String message;
  @override
  String toString() => message;
}

/// An option of a player's mod, a record of its `options.yml`.
final class ModOption {
  const ModOption({
    required this.id,
    required this.label,
    required this.kind,
    required this.defaultValue,
    this.description = '',
    this.values = const [],
    this.min = 0,
    this.max = 1,
    this.step = 0,
  });

  final String id, label, description;
  final ModOptionKind kind;

  /// A bool of a toggle, a String of a choice or a double of a slider.
  final Object defaultValue;

  /// The values of a choice in their order.
  final List<String> values;

  /// The range of a slider and the distance between its values. 0 allows
  /// every value of the range.
  final double min, max, step;

  /// Returns [value] in the form of [defaultValue], a number within the
  /// range and on a step. Returns null for a value that does not fit.
  Object? accept(Object? value) => switch ((kind, value)) {
    (ModOptionKind.toggle, final bool b) => b,
    (ModOptionKind.choice, final Object v) when values.contains('$v') => '$v',
    (ModOptionKind.slider, final num n) when n.isFinite => _onStep(
      n.toDouble(),
    ),
    _ => null,
  };

  double _onStep(double v) {
    if (step > 0) {
      v = min + ((v - min) / step).round() * step;
      // Rounds off the error of the sum, as in 0.30000000000000004.
      v = double.parse(v.toStringAsPrecision(12));
    }
    return v < min
        ? min
        : v > max
        ? max
        : v;
  }
}

/// Reads the text of an `options.yml`. Throws a [ModOptionError] or a
/// [YamlException] for a mistake.
List<ModOption> readModOptions(String text) {
  const file = PlayerMods.optionsFile;
  final y = loadYaml(text);
  if (y == null) return const [];
  if (y is! List) {
    throw const ModOptionError('Its $file is not a list of options.');
  }
  final out = <ModOption>[];
  final ids = <String>{};
  for (final (i, r) in y.indexed) {
    Never fail(String what) => throw ModOptionError(
      'Its $file has a mistake in '
      '${r is Map && r['id'] != null ? 'the option ${r['id']}' : 'option '
                '${i + 1}'}: $what',
    );
    if (r is! Map) fail('it is not a record.');
    final id = r['id'];
    if (id is! String || id.isEmpty) fail('it has no "id".');
    if (!ids.add(id)) fail('another option has the same "id".');
    final label = r['label'];
    if (label == null || '$label'.isEmpty) fail('it has no "label".');
    double number(String key, [double? fallback]) => switch (r[key]) {
      final num n when n.isFinite => n.toDouble(),
      null when fallback != null => fallback,
      _ => fail('its "$key" is not a number.'),
    };
    final kind = ModOptionKind.values.asNameMap()['${r['kind']}'];
    final values = switch (r['values']) {
      final List l => [for (final v in l) '$v'],
      _ => const <String>[],
    };
    final slider = kind == ModOptionKind.slider;
    final o = ModOption(
      id: id,
      label: '$label',
      description: '${r['description'] ?? ''}',
      kind: kind ?? fail('its "kind" is not toggle, choice or slider.'),
      defaultValue: r['default'] ?? fail('it has no "default".'),
      values: List.unmodifiable(values),
      min: slider ? number('min') : 0,
      max: slider ? number('max') : 1,
      step: slider ? number('step', 0) : 0,
    );
    if (kind == ModOptionKind.choice && values.isEmpty) {
      fail('it has no "values".');
    }
    if (slider && o.max <= o.min) fail('its "max" is not above its "min".');
    if (slider && o.step < 0) fail('its "step" is below 0.');
    final start = o.accept(o.defaultValue);
    if (start == null) fail('its "default" does not fit its "kind".');
    out.add(
      ModOption(
        id: o.id,
        label: o.label,
        description: o.description,
        kind: o.kind,
        defaultValue: start,
        values: o.values,
        min: o.min,
        max: o.max,
        step: o.step,
      ),
    );
  }
  return List.unmodifiable(out);
}
