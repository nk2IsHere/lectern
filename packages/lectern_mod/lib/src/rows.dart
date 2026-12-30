/// A row that a mod adds to a page of Lectern's settings.
sealed class SettingRow {
  const SettingRow(this.id, this.label, {this.description = ''});

  /// The row's id, which no other row of the page has.
  final String id;
  final String label;

  /// The text of the panel beside the rows.
  final String description;

  /// Takes the row's new value.
  void set(double value);

  Map<String, Object?> toJson();

  Map<String, Object?> _json(String kind, Map<String, Object?> more) => {
    'kind': kind,
    'id': id,
    'label': label,
    'description': description,
    ...more,
  };

  /// The row that [toJson] wrote, whose change goes to [changed].
  static SettingRow fromJson(
    Map<String, Object?> j,
    void Function(String id, double value) changed,
  ) {
    final id = j['id']! as String, label = j['label']! as String;
    final description = j['description']! as String;
    return switch (j['kind']) {
      'choice' => ChoiceRow(
        id,
        label,
        description: description,
        values: (j['values']! as List).cast(),
        index: j['index']! as int,
        defaultIndex: j['default'] as int?,
        onChanged: (i) => changed(id, i.toDouble()),
      ),
      'slider' => SliderRow(
        id,
        label,
        description: description,
        value: (j['value']! as num).toDouble(),
        step: (j['step']! as num).toDouble(),
        text: j['text']! as String,
        defaultValue: (j['default'] as num?)?.toDouble(),
        onChanged: (v) => changed(id, v),
      ),
      'button' => ButtonRow(
        id,
        label,
        description: description,
        action: j['action']! as String,
        onPressed: () => changed(id, 0),
      ),
      final kind => throw FormatException('A row of the kind $kind'),
    };
  }
}

/// A row with a few [values], of which the one at [index] is chosen.
final class ChoiceRow extends SettingRow {
  const ChoiceRow(
    super.id,
    super.label, {
    super.description,
    required this.values,
    required this.index,
    this.defaultIndex,
    required this.onChanged,
  });

  final List<String> values;
  final int index;

  /// The place of the value without a choice of the player, to which the row
  /// goes back, or null.
  final int? defaultIndex;
  final void Function(int index) onChanged;

  @override
  void set(double value) => onChanged(value.round());

  @override
  Map<String, Object?> toJson() => _json('choice', {
    'values': values,
    'index': index,
    'default': defaultIndex,
  });
}

/// A row with a slider from 0 to 1 in steps of [step], with [text] beside it.
final class SliderRow extends SettingRow {
  const SliderRow(
    super.id,
    super.label, {
    super.description,
    required this.value,
    this.step = 0.1,
    required this.text,
    this.defaultValue,
    required this.onChanged,
  });

  final double value, step;
  final String text;

  /// The value without a choice of the player, to which the row goes back, or
  /// null.
  final double? defaultValue;
  final void Function(double value) onChanged;

  @override
  void set(double value) => onChanged(value);

  @override
  Map<String, Object?> toJson() => _json('slider', {
    'value': value,
    'step': step,
    'text': text,
    'default': defaultValue,
  });
}

/// A row with a button that has the text [action].
final class ButtonRow extends SettingRow {
  const ButtonRow(
    super.id,
    super.label, {
    super.description,
    required this.action,
    required this.onPressed,
  });

  final String action;
  final void Function() onPressed;

  @override
  void set(double value) => onPressed();

  @override
  Map<String, Object?> toJson() => _json('button', {'action': action});
}
