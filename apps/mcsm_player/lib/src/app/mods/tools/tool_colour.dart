// The colour of a mod's tool, a swatch that opens sliders.
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:lectern_mod/host.dart';

import 'tool_fields.dart';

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
class ToolColourRow extends StatefulWidget {
  const ToolColourRow(this.field, {super.key});
  final ToolColour field;

  @override
  State<ToolColourRow> createState() => _ToolColourRowState();
}

class _ToolColourRowState extends State<ToolColourRow> {
  bool _open = false;

  /// The last hue and strength, which black and grey do not have.
  double _hue = 0, _strength = 0;

  /// A slider of the open colour from 0 to [most], with more room for small
  /// numbers when [curve] is over 1.
  Widget _part(
    String label,
    String help,
    double value,
    String text,
    ValueChanged<double> onChanged, {
    double most = 1,
    double curve = 1,
  }) {
    final about = widget.field.about;
    return ToolSliderRow(
      ToolValue(
        '    $label',
        help: help,
        locked: about.locked,
        onBegin: about.onBegin,
      ),
      value: math.pow((value / most).clamp(0.0, 1.0), 1 / curve).toDouble(),
      text: text,
      onChanged: (t) => onChanged(most * math.pow(t, curve)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final f = widget.field, colour = f.colour;
    final (h, s, bright) = hsvOf(colour);
    if (bright > 0) {
      _strength = s;
      if (s > 0) _hue = h;
    }
    void set({double? hue, double? strength, double? to}) => f.onChanged(
      colourOf(
        _hue = hue ?? _hue,
        _strength = strength ?? _strength,
        // A hue of black shows only with some light.
        to ?? (bright > 0 ? bright : f.most * 0.05),
      ),
    );
    return Column(
      children: [
        ToolRow(
          f.about,
          child: Row(
            children: [
              InkWell(
                key: ValueKey('swatch ${f.id}'),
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
                  style: toolDim,
                ),
              ),
            ],
          ),
        ),
        if (_open) ...[
          _part(
            'Hue',
            'The hue in degrees.',
            _hue,
            '${_hue.round()}°',
            (v) => set(hue: v, strength: _strength < 0.05 ? 0.5 : _strength),
            most: 360,
          ),
          _part(
            'Colour',
            'The strength of the colour, 0 for grey.',
            _strength,
            _strength.toStringAsFixed(2),
            (v) => set(strength: v),
          ),
          _part(
            'Brightness',
            'The brightness, where 1 is white.',
            bright,
            bright.toStringAsFixed(f.most < 1 ? 3 : 2),
            (v) => set(to: v),
            most: f.most,
            curve: 2,
          ),
        ],
      ],
    );
  }
}
