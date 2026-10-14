import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:mcsm_game/mcsm_game.dart'
    show CursorLook, OverlayMark, OverlayModel, OverlayPrompt, OverlayText;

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

/// Where a text of [size] paints (its top-left) in [vp]: centred on its box,
/// else its left edge, centre or right edge on its position by
/// [OverlayText.align], vertically centred.
Offset overlayTextOrigin(OverlayText t, Rect vp, Size size) {
  final r = overlayTextRect(t, vp);
  final y = r.center.dy - size.height / 2;
  if (t.box != null) return Offset(r.center.dx - size.width / 2, y);
  return switch (t.align) {
    1 => Offset(r.center.dx, y),
    3 => Offset(r.center.dx - size.width, y),
    _ => Offset(r.center.dx - size.width / 2, y),
  };
}

/// A text's backing: its box grown to cover the laid-out [text] with a
/// margin (a wrapped subtitle is taller than its agent's box).
Rect overlayBacking(Rect box, Rect text, double scale) =>
    box.expandToInclude(text.inflate(6 * scale));

Color _color(List<double>? c, Color fallback) => c == null
    ? fallback
    : Color.from(
        alpha: c[3].clamp(0.0, 1.0),
        red: c[0].clamp(0.0, 1.0),
        green: c[1].clamp(0.0, 1.0),
        blue: c[2].clamp(0.0, 1.0),
      );

/// Paints the overlay model over the rendered scene in [vp] as plain
/// widgets-in-canvas (spec "Overlay model"): the fade, the reticle's marks,
/// each text (buttons on a backing, the rollover highlighted), the dialog
/// timer bar, "Paused" and the session cursor. [meshes]: the UI scenes'
/// own meshes are drawn (REPORT-ui-from-assets P1), so the stand-ins for
/// them (reticle marks, prompts, text backings, the timer bar) are not.
void paintOverlay(
  Canvas canvas,
  Rect vp,
  OverlayModel m, {
  ({double x, double y})? cursor,
  bool meshes = false,
  bool texts = true,
}) {
  final fade = m.fade;
  // With the UI's own Text2, ui_overlay's background box is the fade.
  if (fade != null && texts) {
    canvas.drawRect(vp, Paint()..color = _color(fade, const Color(0x00000000)));
  }
  final scale = vp.height / 720;
  if (!meshes) {
    _paintReticle(canvas, vp, m.marks, scale);
    _paintPrompts(canvas, vp, m.prompts, scale);
  }
  Rect? buttons;
  // [texts] false: the UI scenes draw their own Text2 (P2).
  for (final t in texts ? m.texts : const <OverlayText>[]) {
    final r = overlayTextRect(t, vp);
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
      textAlign: switch (t.align) {
        1 => TextAlign.left,
        3 => TextAlign.right,
        _ => TextAlign.center,
      },
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: vp.width * 0.8);
    final at = overlayTextOrigin(t, vp, tp.size);
    if (t.box != null && !meshes) {
      final back = overlayBacking(r, at & Size(tp.width, tp.height), scale);
      // The dialog's choice buttons carry the timer bar above them.
      if (t.scene.toLowerCase().startsWith('ui_dialog')) {
        buttons = buttons == null ? back : buttons.expandToInclude(back);
      }
      canvas.drawRRect(
        RRect.fromRectAndRadius(back, Radius.circular(6 * scale)),
        Paint()
          ..color = t.selected
              ? const Color(0xC0806020)
              : const Color(0x90000000),
      );
    }
    tp.paint(canvas, at);
  }
  final timer = m.timer;
  if (timer != null && buttons != null && !meshes) {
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
  // With the UI's own Text2, ui_overlay_textPaused draws "Paused" itself.
  if (m.paused && texts) {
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

/// The reticle's meshes stand in as marks: a verb backing (it has a box) as
/// a rounded outline, anything else (the cursor, the expand ring) as a ring.
/// Only ui_reticle's: other UI meshes sit behind their texts' backings.
void _paintReticle(
  Canvas canvas,
  Rect vp,
  List<OverlayMark> marks,
  double scale,
) {
  final stroke = Paint()
    ..color = const Color(0xE0FFFFFF)
    ..style = PaintingStyle.stroke
    ..strokeWidth = 2 * scale;
  final shade = Paint()
    ..color = const Color(0x80000000)
    ..style = PaintingStyle.stroke
    ..strokeWidth = 4 * scale;
  for (final k in marks) {
    if (k.scene.toLowerCase() != 'ui_reticle.scene') continue;
    final b = k.box;
    if (b != null) {
      final r = RRect.fromRectAndRadius(
        Rect.fromLTRB(
          vp.left + b.left * vp.width,
          vp.top + b.top * vp.height,
          vp.left + b.right * vp.width,
          vp.top + b.bottom * vp.height,
        ),
        Radius.circular(4 * scale),
      );
      canvas
        ..drawRRect(r, shade)
        ..drawRRect(r, stroke);
      continue;
    }
    final c = Offset(vp.left + k.sx * vp.width, vp.top + k.sy * vp.height);
    final ring = k.agent.toLowerCase().contains('cursor') ? 10.0 : 22.0;
    canvas
      ..drawCircle(c, ring * scale, shade)
      ..drawCircle(c, ring * scale, stroke);
  }
}

/// Struggle and QTE prompts (REPORT-sp4f-montage Q4; placeholder art): a key
/// cap with the key, the mash fill under it, the finishing move in amber.
void _paintPrompts(
  Canvas canvas,
  Rect vp,
  List<OverlayPrompt> prompts,
  double scale,
) {
  for (final p in prompts) {
    // In-world icons render their own key mesh in the scene.
    if (p.inWorld) continue;
    final c = Offset(vp.left + p.sx * vp.width, vp.top + p.sy * vp.height);
    final side = 44 * scale;
    final cap = RRect.fromRectAndRadius(
      Rect.fromCenter(center: c, width: side, height: side),
      Radius.circular(8 * scale),
    );
    final accent = p.emphasis
        ? const Color(0xFFFFC040)
        : const Color(0xFFFFFFFF);
    canvas
      ..drawRRect(cap, Paint()..color = const Color(0xC0101010))
      ..drawRRect(
        cap,
        Paint()
          ..color = accent
          ..style = PaintingStyle.stroke
          ..strokeWidth = (p.emphasis ? 4 : 2) * scale,
      );
    final tp = TextPainter(
      text: TextSpan(
        text: p.label,
        style: TextStyle(
          color: accent,
          fontSize: 26 * scale,
          fontWeight: FontWeight.bold,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, c - Offset(tp.width / 2, tp.height / 2));
    final progress = p.progress;
    if (progress != null) {
      final bar = Rect.fromCenter(
        center: c + Offset(0, side * 0.9),
        width: 140 * scale,
        height: 10 * scale,
      );
      canvas
        ..drawRect(bar, Paint()..color = const Color(0xA0000000))
        ..drawRect(
          Rect.fromLTWH(bar.left, bar.top, bar.width * progress, bar.height),
          Paint()..color = const Color(0xFF60D060),
        );
    }
  }
}

/// The PC cursor's quad in [vp] (REPORT-ui-traces (d)): [CursorLook.size]²
/// window pixels with its top-left at (mouse x + Offset X, mouse y −
/// Offset Y). Window pixels are device pixels, so the logical rect divides
/// by [devicePixelRatio]; the viewport's scale (the 16:9 letterbox) doesn't
/// apply.
Rect cursorRect(
  Rect vp,
  ({double x, double y}) cursor,
  CursorLook look,
  double devicePixelRatio,
) {
  final mx = vp.left + cursor.x * vp.width;
  final my = vp.top + cursor.y * vp.height;
  return Rect.fromLTWH(
    mx + look.offsetX / devicePixelRatio,
    my - look.offsetY / devicePixelRatio,
    look.size / devicePixelRatio,
    look.size / devicePixelRatio,
  );
}

/// Draws [image] as the cursor ([cursorRect]), tinted by Cursor Color
/// (blend mode 1: alpha blend, no depth), after every scene.
void paintCursor(
  Canvas canvas,
  Rect vp,
  ({double x, double y}) cursor,
  CursorLook look,
  ui.Image image,
  double devicePixelRatio,
) {
  final c = look.color;
  final tint = Color.from(
    alpha: c.length > 3 ? c[3].clamp(0.0, 1.0) : 1,
    red: c[0].clamp(0.0, 1.0),
    green: c[1].clamp(0.0, 1.0),
    blue: c[2].clamp(0.0, 1.0),
  );
  canvas.drawImageRect(
    image,
    Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
    cursorRect(vp, cursor, look, devicePixelRatio),
    Paint()
      ..filterQuality = FilterQuality.low
      ..colorFilter = ColorFilter.mode(tint, BlendMode.modulate),
  );
}
