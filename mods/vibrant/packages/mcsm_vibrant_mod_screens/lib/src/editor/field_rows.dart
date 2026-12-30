// The rows of the look's editor, one for each kind of value.
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:mcsm_vibrant_mod/mcsm_vibrant_mod.dart';

/// What a row reads and does. [value] is the one that the frames have, or
/// null for the standard of the field.
class RowEdit {
  const RowEdit({
    required this.value,
    required this.edited,
    required this.covered,
    required this.begin,
    required this.set,
    required this.reset,
  });
  final Object? value;

  /// Whether the shown target has an edit of the value.
  final bool edited;

  /// Whether the scene has its own value over the mood's that the row edits.
  final bool covered;

  /// Called before the first change of a drag.
  final VoidCallback begin;
  final ValueChanged<Object?> set;
  final VoidCallback reset;
}

const _label = TextStyle(fontSize: 12, color: Color(0xFFD8DCE3));

/// The style of numbers and notes.
const rowDim = TextStyle(fontSize: 11, color: Color(0xFF8D95A3));
const _accent = Color(0xFF7BD88F);

/// The row of [field].
class FieldRow extends StatelessWidget {
  const FieldRow(this.field, this.edit, {this.label, super.key});
  final LookField field;

  /// The label in the place of the field's.
  final String? label;
  final RowEdit edit;

  @override
  Widget build(BuildContext context) {
    final value = edit.value;
    return switch (field) {
      final NumberField f => ValueSlider(
        label: label ?? f.label,
        help: f.help,
        value: value is num ? value.toDouble() : f.standard,
        least: f.least,
        most: f.most,
        curve: f.curve,
        digits: f.digits,
        edit: edit,
      ),
      final ColourField f => ColourRow(f, edit),
      final DirectionField f => DirectionRow(f, edit),
      final SwitchField f => _Titled(
        f.label,
        f.help,
        edit,
        child: Align(
          alignment: Alignment.centerLeft,
          child: SizedBox(
            height: 28,
            child: FittedBox(
              child: Switch(
                value: switch (value) {
                  final bool b => b,
                  final num n => n > 0,
                  _ => f.standard,
                },
                onChanged: edit.covered
                    ? null
                    : (on) {
                        edit.begin();
                        edit.set(f.words ? on : (on ? 1 : 0));
                      },
              ),
            ),
          ),
        ),
      ),
      final ChoiceField f => _Titled(
        f.label,
        f.help,
        edit,
        child: DropdownButton<String>(
          value: f.choices.contains(value) ? '$value' : f.standard,
          isDense: true,
          style: Theme.of(context).textTheme.bodySmall!.merge(_label),
          underline: const SizedBox(),
          items: [
            for (final c in f.choices)
              DropdownMenuItem(value: c, child: Text(c)),
          ],
          onChanged: edit.covered
              ? null
              : (c) {
                  edit.begin();
                  edit.set(c);
                },
        ),
      ),
    };
  }
}

/// A label with its help, a control and the button that takes the edit back.
class _Titled extends StatelessWidget {
  const _Titled(this.label, this.help, this.edit, {required this.child});
  final String label, help;
  final RowEdit edit;
  final Widget child;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 28,
    child: Row(
      children: [
        SizedBox(
          width: 128,
          child: Tooltip(
            message: edit.covered
                ? '$help\nThis scene has its own value. Change it under '
                      'This Scene.'
                : help,
            waitDuration: const Duration(milliseconds: 400),
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: edit.covered
                  ? rowDim
                  : edit.edited
                  ? _label.copyWith(color: _accent)
                  : _label,
            ),
          ),
        ),
        Expanded(child: child),
        SizedBox(
          width: 24,
          child: edit.edited
              ? IconButton(
                  padding: EdgeInsets.zero,
                  iconSize: 15,
                  tooltip: 'Take this change back',
                  onPressed: () {
                    edit.begin();
                    edit.reset();
                  },
                  icon: const Icon(Icons.replay),
                )
              : null,
        ),
      ],
    ),
  );
}

/// A slider with its number.
class ValueSlider extends StatelessWidget {
  const ValueSlider({
    super.key,
    required this.label,
    required this.help,
    required this.value,
    required this.least,
    required this.most,
    this.curve = 1,
    this.digits = 2,
    this.unit = '',
    this.text,
    this.onChanged,
    required this.edit,
  });
  final String label, help, unit;
  final double value, least, most, curve;
  final int digits;
  final RowEdit edit;

  /// The number as the row shows it, or null for [value] with [digits].
  final String? text;

  /// Takes the number in the place of [RowEdit.set].
  final ValueChanged<double>? onChanged;

  @override
  Widget build(BuildContext context) {
    final span = most - least;
    final at = math
        .pow(((value - least) / span).clamp(0.0, 1.0), 1 / curve)
        .toDouble();
    return _Titled(
      label,
      help,
      edit,
      child: Row(
        children: [
          Expanded(
            child: SliderTheme(
              data: const SliderThemeData(
                trackHeight: 2,
                thumbShape: RoundSliderThumbShape(enabledThumbRadius: 6),
                overlayShape: RoundSliderOverlayShape(overlayRadius: 10),
              ),
              child: Slider(
                value: at,
                onChangeStart: (_) => edit.begin(),
                onChanged: edit.covered
                    ? null
                    : (t) => (onChanged ?? edit.set)(
                        least + span * math.pow(t, curve),
                      ),
              ),
            ),
          ),
          SizedBox(
            width: 46,
            child: Text(
              text ?? '${value.toStringAsFixed(digits)}$unit',
              textAlign: TextAlign.right,
              style: rowDim,
            ),
          ),
        ],
      ),
    );
  }
}

List<double> _three(Object? value, List<double> standard) =>
    value is List && value.length == 3
    ? [for (final v in value) (v as num).toDouble()]
    : standard;

/// The hue in degrees, the strength of the colour and the brightness of the
/// linear colour [c].
(double, double, double) hsvOf(List<double> c) {
  final [r, g, b] = c;
  final most = math.max(r, math.max(g, b)), least = math.min(r, math.min(g, b));
  final d = most - least;
  final hue = d <= 0
      ? 0.0
      : most == r
      ? 60 * (((g - b) / d) % 6)
      : most == g
      ? 60 * ((b - r) / d + 2)
      : 60 * ((r - g) / d + 4);
  return (hue, most <= 0 ? 0 : d / most, most);
}

/// The linear colour of a hue, a strength and a brightness.
List<double> colourOf(double hue, double strength, double bright) => [
  for (final n in const [5, 3, 1])
    () {
      final k = (n + hue / 60) % 6;
      final share = math.max(0.0, math.min(1.0, math.min(k, 4 - k)));
      return bright * (1 - strength * share);
    }(),
];

/// The linear colour [c] for the screen, with its hue kept where it is
/// brighter than white.
Color shownColour(List<double> c) {
  final most = math.max(1.0, c.reduce(math.max));
  double s(double v) {
    final x = math.max(0.0, v / most);
    return x <= 0.0031308 ? 12.92 * x : 1.055 * math.pow(x, 1 / 2.4) - 0.055;
  }

  return Color.from(alpha: 1, red: s(c[0]), green: s(c[1]), blue: s(c[2]));
}

/// A colour as a swatch that opens the sliders of its hue, strength and
/// brightness.
class ColourRow extends StatefulWidget {
  const ColourRow(this.field, this.edit, {super.key});
  final ColourField field;
  final RowEdit edit;

  @override
  State<ColourRow> createState() => _ColourRowState();
}

class _ColourRowState extends State<ColourRow> {
  bool _open = false;

  /// The last hue and strength, which black and grey do not have.
  double _hue = 0, _strength = 0;

  @override
  Widget build(BuildContext context) {
    final f = widget.field, edit = widget.edit;
    final colour = _three(edit.value, f.standard);
    final (h, s, bright) = hsvOf(colour);
    if (bright > 0) {
      _strength = s;
      if (s > 0) _hue = h;
    }
    void set({double? hue, double? strength, double? to}) => edit.set(
      colourOf(
        _hue = hue ?? _hue,
        _strength = strength ?? _strength,
        // A hue of black shows only with some light.
        to ?? (bright > 0 ? bright : f.most * 0.05),
      ),
    );
    final part = RowEdit(
      value: null,
      edited: false,
      covered: edit.covered,
      begin: edit.begin,
      set: (_) {},
      reset: () {},
    );
    return Column(
      children: [
        _Titled(
          f.label,
          f.help,
          edit,
          child: Row(
            children: [
              InkWell(
                key: ValueKey('swatch ${f.key}'),
                onTap: () => setState(() => _open = !_open),
                child: Container(
                  width: 64,
                  height: 18,
                  decoration: BoxDecoration(
                    color: shownColour(colour),
                    border: Border.all(color: const Color(0xFF596170)),
                  ),
                ),
              ),
              Icon(
                _open ? Icons.expand_less : Icons.expand_more,
                size: 16,
                color: const Color(0xFF8D95A3),
              ),
              Expanded(
                child: Text(
                  colour.map((c) => c.toStringAsFixed(2)).join(' '),
                  textAlign: TextAlign.right,
                  style: rowDim,
                ),
              ),
            ],
          ),
        ),
        if (_open) ...[
          ValueSlider(
            label: '    Hue',
            help: 'The hue in degrees.',
            value: _hue,
            least: 0,
            most: 360,
            digits: 0,
            unit: '°',
            edit: part,
            onChanged: (v) =>
                set(hue: v, strength: _strength < 0.05 ? 0.5 : _strength),
          ),
          ValueSlider(
            label: '    Colour',
            help: 'The strength of the colour, 0 for grey.',
            value: _strength,
            least: 0,
            most: 1,
            edit: part,
            onChanged: (v) => set(strength: v),
          ),
          ValueSlider(
            label: '    Brightness',
            help: 'The brightness, where 1 is white.',
            value: bright,
            least: 0,
            most: f.most,
            curve: 2,
            digits: f.most < 1 ? 3 : 2,
            edit: part,
            onChanged: (v) => set(to: v),
          ),
        ],
      ],
    );
  }
}

/// The height over the horizon and the direction in degrees of the vector
/// [v].
(double, double) anglesOf(List<double> v) {
  final [x, y, z] = v;
  const degrees = 180 / math.pi;
  return (
    math.atan2(y, math.sqrt(x * x + z * z)) * degrees,
    math.atan2(x, z) * degrees,
  );
}

/// The vector of the length 1 for a height and a direction in degrees.
List<double> towardOf(double height, double turn) {
  const radians = math.pi / 180;
  final flat = math.cos(height * radians);
  return [
    flat * math.sin(turn * radians),
    math.sin(height * radians),
    flat * math.cos(turn * radians),
  ];
}

/// A direction as its height and its turn.
class DirectionRow extends StatelessWidget {
  const DirectionRow(this.field, this.edit, {super.key});
  final DirectionField field;
  final RowEdit edit;

  @override
  Widget build(BuildContext context) {
    final (height, turn) = anglesOf(_three(edit.value, const [0.5, 0.6, 0.6]));
    return Column(
      children: [
        ValueSlider(
          label: 'Height',
          help: 'The degrees of the sun over the horizon. ${field.help}',
          value: height,
          least: 0,
          most: 90,
          digits: 0,
          unit: '°',
          edit: edit,
          onChanged: (v) => edit.set(towardOf(math.min(v, 89.5), turn)),
        ),
        ValueSlider(
          label: 'Direction',
          help: 'The compass direction of the sun in degrees. ${field.help}',
          value: turn,
          least: -180,
          most: 180,
          digits: 0,
          unit: '°',
          edit: edit,
          onChanged: (v) => edit.set(towardOf(height, v)),
        ),
      ],
    );
  }
}
