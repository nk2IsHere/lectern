import 'package:flutter/painting.dart';
import 'package:mcsm_game/mcsm_game.dart' show OverlayModel, OverlayText;

/// Where an overlay text sits in the viewport [vp]: its Selectable box when
/// it has one, else a point at its position.
Rect overlayTextRect(OverlayText t, Rect vp) {
  Offset at(double x, double y) =>
      Offset(vp.left + x * vp.width, vp.top + y * vp.height);
  final b = t.box;
  if (b == null) {
    return Rect.fromCenter(center: at(t.sx, t.sy), width: 0, height: 0);
  }
  return Rect.fromPoints(at(b.left, b.top), at(b.right, b.bottom));
}

Color _color(List<double>? c, Color fallback) => c == null
    ? fallback
    : Color.from(
        alpha: c[3].clamp(0.0, 1.0),
        red: c[0].clamp(0.0, 1.0),
        green: c[1].clamp(0.0, 1.0),
        blue: c[2].clamp(0.0, 1.0),
      );

/// Paints the overlay model over the rendered scene in [vp] as plain
/// widgets-in-canvas (spec "Overlay model"): the fade, each text (buttons on
/// a backing, the rollover highlighted), the dialog timer bar, "Paused" and
/// the session cursor.
void paintOverlay(
  Canvas canvas,
  Rect vp,
  OverlayModel m, {
  ({double x, double y})? cursor,
}) {
  final fade = m.fade;
  if (fade != null) {
    canvas.drawRect(vp, Paint()..color = _color(fade, const Color(0x00000000)));
  }
  final scale = vp.height / 720;
  Rect? buttons;
  for (final t in m.texts) {
    final r = overlayTextRect(t, vp);
    if (t.box != null) {
      // The dialog's choice buttons carry the timer bar above them.
      if (t.scene.toLowerCase().startsWith('ui_dialog')) {
        buttons = buttons == null ? r : buttons.expandToInclude(r);
      }
      canvas.drawRRect(
        RRect.fromRectAndRadius(r, Radius.circular(6 * scale)),
        Paint()
          ..color = t.selected
              ? const Color(0xC0806020)
              : const Color(0x90000000),
      );
    }
    final tp = TextPainter(
      text: TextSpan(
        text: t.text,
        style: TextStyle(
          color: t.selected
              ? const Color(0xFFFFE070)
              : _color(t.color, const Color(0xFFFFFFFF)),
          fontSize: 22 * scale,
          shadows: const [Shadow(blurRadius: 3, color: Color(0xFF000000))],
        ),
      ),
      textAlign: TextAlign.center,
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: vp.width * 0.8);
    tp.paint(canvas, r.center - Offset(tp.width / 2, tp.height / 2));
  }
  final timer = m.timer;
  if (timer != null && buttons != null) {
    final bar = Rect.fromLTWH(
      buttons.left,
      buttons.top - 14 * scale,
      buttons.width,
      6 * scale,
    );
    canvas.drawRect(bar, Paint()..color = const Color(0x60000000));
    canvas.drawRect(
      Rect.fromLTWH(bar.left, bar.top, bar.width * timer, bar.height),
      Paint()
        ..color = Color.lerp(
          const Color(0xFFE03020),
          const Color(0xFF4AE300),
          timer,
        )!,
    );
  }
  if (m.paused) {
    final tp = TextPainter(
      text: TextSpan(
        text: 'Paused',
        style: TextStyle(color: const Color(0xFFFFFFFF), fontSize: 40 * scale),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, vp.center - Offset(tp.width / 2, tp.height / 2));
  }
  if (cursor != null) {
    final c = Offset(
      vp.left + cursor.x * vp.width,
      vp.top + cursor.y * vp.height,
    );
    canvas.drawCircle(c, 6 * scale, Paint()..color = const Color(0xFFFFFFFF));
    canvas.drawCircle(
      c,
      6 * scale,
      Paint()
        ..color = const Color(0xFF000000)
        ..style = PaintingStyle.stroke,
    );
  }
}
