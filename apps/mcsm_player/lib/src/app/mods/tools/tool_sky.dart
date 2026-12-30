// The fields of a mod's tool for the sky: the clock and the pad of the sun.
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:lectern_mod/host.dart';

import 'tool_colour.dart' show shownColour;
import 'tool_fields.dart';

/// The slider of an hour from midnight to midnight, over a strip with the
/// colours of the sky.
class ToolClockRow extends StatelessWidget {
  const ToolClockRow(this.field, {super.key});
  final ToolClock field;

  /// The steps of the slider in an hour.
  static const _steps = 4;

  static const _night = Color(0xFF1B2350),
      _low = Color(0xFFE08A50),
      _day = Color(0xFF6FA8E8);

  /// The way from the edge of the slider to its track.
  static const _inset = 10.0;

  /// The hour as a clock shows it.
  static String shown(double hour) {
    final minutes = (hour * 60).round();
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
            Tooltip(
              message: field.about.help,
              child: Text(
                field.about.label,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const Spacer(),
            ToolReset(field.about),
            Text(
              shown(field.hour),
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
            value: field.hour.clamp(0, 24),
            max: 24,
            onChangeStart: (_) => field.about.onBegin?.call(),
            // The end of the slider is the last moment of the day, as 24
            // would be its start.
            onChanged: field.about.locked != null
                ? null
                : (h) => field.onChanged(
                    math.min((h * _steps).round() / _steps, 23.99),
                  ),
          ),
        ),
      ),
      const SizedBox(height: 4),
    ],
  );
}

/// A pad with the horizon at its lower edge on which the sun is dragged to its
/// place.
class ToolPadView extends StatelessWidget {
  const ToolPadView(this.field, {super.key});
  final ToolPad field;

  static const _tall = 112.0;

  @override
  Widget build(BuildContext context) {
    final f = field, locked = f.about.locked != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(
          builder: (context, box) {
            final wide = box.maxWidth;
            void place(Offset at) => f.onChanged(
              (1 - at.dy / _tall).clamp(0.0, 1.0) * 89 + 0.5,
              (at.dx / wide).clamp(0.0, 1.0) * 360 - 180,
            );
            return GestureDetector(
              key: ValueKey('pad ${f.id}'),
              onPanDown: locked
                  ? null
                  : (d) {
                      f.about.onBegin?.call();
                      place(d.localPosition);
                    },
              onPanUpdate: locked ? null : (d) => place(d.localPosition),
              child: MouseRegion(
                cursor: SystemMouseCursors.precise,
                child: CustomPaint(
                  size: Size(wide, _tall),
                  painter: _PadPainter(
                    turn: f.turn,
                    height: f.height,
                    sun: shownColour(f.sun),
                    above: shownColour(f.above),
                    horizon: shownColour(f.horizon),
                    faint: locked,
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
              Expanded(child: Text(f.text, style: toolDim)),
              ToolReset(f.about),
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
