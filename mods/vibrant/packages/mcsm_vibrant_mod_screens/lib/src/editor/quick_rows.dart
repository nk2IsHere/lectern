// The rows of the editor's first level, the pad of the sun and the sliders that
// change several values at once.
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:mcsm_vibrant_mod/mcsm_vibrant_mod.dart' show LookTime;

import 'field_rows.dart';
import 'look_fields.dart';
import 'look_topics.dart';

/// The values of a place in the editor and how it changes them.
abstract class EditValues {
  /// The value that the frames have, or the field's standard.
  Object now(String key);

  /// The value without the edits of the shown target.
  Object base(String key);

  /// Whether the shown target has an edit of [key].
  bool edited(String key);

  /// Whether the scene covers the mood's value that the editor shows.
  bool covered(String key);
  bool get baked;
  void begin();
  void setAll(Map<String, Object?> values);
  void resetAll(Iterable<String> keys);
}

/// The standard of [f] as the look's files write it.
Object standardOf(LookField f) => switch (f) {
  NumberField(:final standard) => standard,
  ColourField(:final standard) => standard,
  SwitchField(:final words, :final standard) =>
    words ? standard : (standard ? 1 : 0),
  ChoiceField(:final standard) => standard,
  DirectionField() => const [0.5, 0.6, 0.6],
};

List<double> _colour(Object v) => [
  for (final c in v as List) (c as num).toDouble(),
];

/// The slider of a [QuickScale]. A value that was tuned alone keeps its
/// distance to the others.
class ScaleRow extends StatefulWidget {
  const ScaleRow(this.scale, this.values, {super.key});
  final QuickScale scale;
  final EditValues values;

  @override
  State<ScaleRow> createState() => _ScaleRowState();
}

class _ScaleRowState extends State<ScaleRow> {
  /// The values and the factor at the start of a drag.
  Map<String, Object> _start = const {};
  double _from = 1;

  Map<String, double> get _parts =>
      widget.scale.partsFor(baked: widget.values.baked);

  static double _bright(Object v) =>
      v is List ? _colour(v).reduce(math.max) : (v as num).toDouble();

  double get _factor {
    final MapEntry(:key, value: gain) = _parts.entries.first;
    final v = widget.values;
    return QuickScale.factorOf(_bright(v.base(key)), gain, _bright(v.now(key)));
  }

  void _begin() {
    widget.values.begin();
    _from = _factor;
    _start = {for (final k in _parts.keys) k: widget.values.now(k)};
  }

  void _set(double place) {
    final f = QuickScale.factorAt(place), v = widget.values;
    v.setAll({
      for (final MapEntry(:key, value: gain) in _parts.entries)
        key: _scaled(key, v.base(key), _start[key] ?? v.now(key), gain, f),
    });
  }

  Object _scaled(String key, Object base, Object from, double gain, double f) {
    final field = fieldOf(key);
    if (field is ColourField) {
      final b = _colour(base), s = _colour(from);
      final most = b.reduce(math.max);
      return [
        for (var i = 0; i < 3; i++)
          _one(
            b[i],
            s[i],
            most <= 0 ? gain : gain * b[i] / most,
            f,
          ).clamp(0.0, field.most),
      ];
    }
    final n = field as NumberField;
    return _one(
      (base as num).toDouble(),
      (from as num).toDouble(),
      gain,
      f,
    ).clamp(n.least, n.most);
  }

  double _one(double base, double from, double gain, double f) {
    final tuned =
        (from - QuickScale.value(base, gain, _from)).abs() >
        1e-6 + 1e-3 * from.abs();
    // A factor near 0 says nothing of what the tuned value was.
    return tuned && _from > 0.05
        ? from * f / _from
        : QuickScale.value(base, gain, f);
  }

  @override
  Widget build(BuildContext context) {
    final v = widget.values, keys = _parts.keys;
    final f = _factor;
    return ValueSlider(
      label: widget.scale.label,
      help: widget.scale.help,
      value: QuickScale.placeOf(f),
      least: 0,
      most: 1,
      text: '${(f * 100).round()} %',
      edit: RowEdit(
        value: null,
        edited: keys.any(v.edited),
        covered: keys.every(v.covered),
        begin: _begin,
        set: (_) {},
        reset: () => v.resetAll(keys),
      ),
      onChanged: _set,
    );
  }
}

/// The slider of a [QuickWarmth].
class WarmthRow extends StatefulWidget {
  const WarmthRow(this.quick, this.values, {super.key});
  final QuickWarmth quick;
  final EditValues values;

  @override
  State<WarmthRow> createState() => _WarmthRowState();
}

class _WarmthRowState extends State<WarmthRow> {
  List<double> _start = const [1, 1, 1];
  double _from = 0;

  @override
  Widget build(BuildContext context) {
    final v = widget.values, q = widget.quick;
    final key = v.baked ? q.baked : q.key;
    final now = _colour(v.now(key));
    final warmth = QuickWarmth.warmthOf(_colour(v.base(key)), now);
    final most = (fieldOf(key) as ColourField).most;
    return ValueSlider(
      label: q.label,
      help: q.help,
      value: warmth,
      least: -1,
      most: 1,
      text: warmth.abs() < 0.005
          ? '0'
          : '${warmth > 0 ? '+' : ''}${(warmth * 100).round()}',
      edit: RowEdit(
        value: null,
        edited: v.edited(key),
        covered: v.covered(key),
        begin: () {
          v.begin();
          _start = now;
          _from = warmth;
        },
        set: (_) {},
        reset: () => v.resetAll([key]),
      ),
      onChanged: (w) => v.setAll({
        key: [
          for (final c in QuickWarmth.value(_start, w - _from))
            c.clamp(0.0, most),
        ],
      }),
    );
  }
}

/// The slider of the time of day from midnight to midnight, over a strip with
/// the colours of the sky.
class ClockRow extends StatelessWidget {
  const ClockRow({
    super.key,
    required this.time,
    required this.edit,
    required this.onChanged,
  });
  final LookTime time;
  final RowEdit edit;
  final ValueChanged<LookTime> onChanged;

  /// The steps of the slider in an hour.
  static const _steps = 4;

  static const _night = Color(0xFF1B2350),
      _low = Color(0xFFE08A50),
      _day = Color(0xFF6FA8E8);

  /// The hour as a clock shows it.
  static String shown(LookTime t) {
    final minutes = (t.hour * 60).round();
    return '${minutes ~/ 60}:${'${minutes % 60}'.padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SizedBox(
        height: 24,
        child: Row(
          children: [
            const Tooltip(
              message:
                  'Changes the light, the sky and the fog of the mood\nand the '
                  'height of the sun. The sun stays on its side.',
              child: Text(
                'Time of Day',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
              ),
            ),
            const Spacer(),
            if (edit.edited)
              IconButton(
                padding: EdgeInsets.zero,
                iconSize: 15,
                tooltip: 'Take this change back',
                onPressed: edit.reset,
                icon: const Icon(Icons.replay),
              ),
            Text(
              shown(time),
              style: const TextStyle(fontSize: 13, color: Color(0xFFD8DCE3)),
            ),
          ],
        ),
      ),
      Container(
        height: 6,
        margin: const EdgeInsets.symmetric(horizontal: _inset),
        decoration: const BoxDecoration(
          borderRadius: BorderRadius.all(Radius.circular(3)),
          gradient: LinearGradient(
            colors: [_night, _night, _low, _day, _day, _low, _night, _night],
            stops: [0, 0.19, 0.27, 0.375, 0.67, 0.77, 0.875, 1],
          ),
        ),
      ),
      SizedBox(
        height: 22,
        child: SliderTheme(
          data: const SliderThemeData(
            trackHeight: 2,
            thumbShape: RoundSliderThumbShape(enabledThumbRadius: 6),
            overlayShape: RoundSliderOverlayShape(overlayRadius: _inset),
          ),
          child: Slider(
            value: time.hour,
            max: 24,
            onChangeStart: (_) => edit.begin(),
            // The end of the slider is the last moment of the day, as 24
            // would be its start.
            onChanged: (h) => onChanged(
              LookTime(math.min((h * _steps).round() / _steps, 23.99)),
            ),
          ),
        ),
      ),
      const SizedBox(height: 4),
    ],
  );

  /// The way from the edge of the slider to its track
  static const _inset = 10.0;
}

/// A pad with the horizon at its lower edge on which the sun is dragged to its
/// place.
class SunPad extends StatelessWidget {
  const SunPad(this.values, {super.key});
  final EditValues values;

  static const _tall = 112.0;

  @override
  Widget build(BuildContext context) {
    final v = values;
    final keys = v.baked
        ? const ['relight.toward']
        : const ['light.sun_height', 'light.sun_turn'];
    final double height, turn;
    if (v.baked) {
      (height, turn) = anglesOf(_colour(v.now('relight.toward')));
    } else {
      height = (v.now('light.sun_height') as num).toDouble();
      turn = (v.now('light.sun_turn') as num).toDouble();
    }
    final covered = keys.any(v.covered);
    final own = !v.baked && height <= 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(
          builder: (context, box) {
            final wide = box.maxWidth;
            void place(Offset at) {
              final t = (at.dx / wide).clamp(0.0, 1.0) * 360 - 180;
              final h = (1 - at.dy / _tall).clamp(0.0, 1.0) * 89 + 0.5;
              v.setAll(
                v.baked
                    ? {'relight.toward': towardOf(h, t)}
                    : {'light.sun_height': h, 'light.sun_turn': t},
              );
            }

            return GestureDetector(
              key: const ValueKey('sun pad'),
              onPanDown: covered
                  ? null
                  : (d) {
                      v.begin();
                      place(d.localPosition);
                    },
              onPanUpdate: covered ? null : (d) => place(d.localPosition),
              child: MouseRegion(
                cursor: SystemMouseCursors.precise,
                child: CustomPaint(
                  size: Size(wide, _tall),
                  painter: _PadPainter(
                    turn: turn,
                    height: height,
                    sun: shownColour(
                      _colour(v.now(v.baked ? 'relight.sun' : 'sky.disc')),
                    ),
                    above: shownColour(_colour(v.now('sky.zenith'))),
                    horizon: shownColour(_colour(v.now('sky.horizon'))),
                    faint: covered,
                  ),
                ),
              ),
            );
          },
        ),
        SizedBox(
          height: 26,
          child: Row(
            children: [
              Expanded(
                child: Text(
                  covered
                      ? 'This scene has its own sun. Change it under This '
                            'Scene.'
                      : own
                      ? 'The sun stands where the scene has it. Drag it to '
                            'move it.'
                      : 'Height ${height.round()}°, '
                            '${v.baked ? 'direction' : 'turned by'} '
                            '${turn.round()}°',
                  style: rowDim,
                ),
              ),
              if (keys.any(v.edited))
                IconButton(
                  padding: EdgeInsets.zero,
                  iconSize: 15,
                  tooltip: 'Take this change back',
                  onPressed: () {
                    v.begin();
                    v.resetAll(keys);
                  },
                  icon: const Icon(Icons.replay),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _PadPainter extends CustomPainter {
  const _PadPainter({
    required this.turn,
    required this.height,
    required this.sun,
    required this.above,
    required this.horizon,
    required this.faint,
  });
  final double turn, height;
  final Color sun, above, horizon;
  final bool faint;

  @override
  void paint(Canvas canvas, Size size) {
    final all = Offset.zero & size;
    canvas.drawRect(
      all,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [above, horizon],
        ).createShader(all),
    );
    final line = Paint()..color = const Color(0x30FFFFFF);
    for (final h in const [30, 60]) {
      final y = size.height * (1 - h / 90);
      canvas.drawLine(Offset(0, y), Offset(size.width, y), line);
    }
    for (final t in const [-90, 0, 90]) {
      final x = size.width * (t + 180) / 360;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), line);
    }
    // The sun of Minecraft is a square.
    final at = Offset(
      size.width * (turn.clamp(-180, 180) + 180) / 360,
      size.height * (1 - height.clamp(0, 90) / 90),
    );
    final square = Rect.fromCenter(center: at, width: 16, height: 16);
    canvas
      ..save()
      ..clipRect(all.inflate(8))
      ..drawRect(
        square,
        Paint()..color = faint ? sun.withValues(alpha: 0.4) : sun,
      )
      ..drawRect(
        square.inflate(1),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = const Color(0xFF181A1F),
      )
      ..restore();
  }

  @override
  bool shouldRepaint(_PadPainter o) =>
      turn != o.turn ||
      height != o.height ||
      sun != o.sun ||
      above != o.above ||
      horizon != o.horizon ||
      faint != o.faint;
}
