// The pictures that the prompts in play draw for an input other than the
// game's, made from the game's own textures as RGBA bytes. They hold a
// prompt body's cast shadow of a new shape, the timed prompt's flipbook
// forming a new shape, the press-and-hold ring and the aiming trigger's
// outline around a new glyph, and a key's picture with a new label.
import 'dart:math' as math;
import 'dart:typed_data';

/// An RGBA picture, [w] by [h] texels, rows from the top.
final class PromptPixels {
  PromptPixels(this.px, this.w, this.h);
  PromptPixels.blank(this.w, this.h) : px = Uint8List(w * h * 4);

  final Uint8List px;
  final int w, h;

  int at(int x, int y) => (y * w + x) * 4;
  bool inside(int x, int y) => x >= 0 && y >= 0 && x < w && y < h;
}

/// A set of texels of a [PromptPixels], one byte each.
final class PromptMask {
  PromptMask(this.w, this.h) : on = Uint8List(w * h);

  final int w, h;
  final Uint8List on;

  bool get(int x, int y) =>
      x >= 0 && y >= 0 && x < w && y < h && on[y * w + x] != 0;

  void set(int x, int y) {
    if (x >= 0 && y >= 0 && x < w && y < h) on[y * w + x] = 1;
  }

  /// Marks the texels whose middle the triangle a, b, c covers.
  void triangle(
    double ax,
    double ay,
    double bx,
    double by,
    double cx,
    double cy,
  ) {
    final d = (by - cy) * (ax - cx) + (cx - bx) * (ay - cy);
    if (d.abs() < 1e-9) return;
    final x0 = math.max(0, math.min(ax, math.min(bx, cx)).floor());
    final x1 = math.min(w - 1, math.max(ax, math.max(bx, cx)).ceil());
    final y0 = math.max(0, math.min(ay, math.min(by, cy)).floor());
    final y1 = math.min(h - 1, math.max(ay, math.max(by, cy)).ceil());
    for (var y = y0; y <= y1; y++) {
      for (var x = x0; x <= x1; x++) {
        final px = x + 0.5, py = y + 0.5;
        final w0 = ((by - cy) * (px - cx) + (cx - bx) * (py - cy)) / d;
        final w1 = ((cy - ay) * (px - cx) + (ax - cx) * (py - cy)) / d;
        if (w0 >= -1e-6 && w1 >= -1e-6 && w0 + w1 <= 1 + 1e-6) {
          on[y * w + x] = 1;
        }
      }
    }
  }

  /// The texels of this set moved along [dx], [dy] by every share from 0
  /// to 1, as a block's side casts its shadow.
  PromptMask swept(double dx, double dy) {
    final out = PromptMask(w, h);
    final n = math.max(1, math.max(dx.abs(), dy.abs()).ceil());
    for (var s = 0; s <= n; s++) {
      final ox = (dx * s / n).round(), oy = (dy * s / n).round();
      for (var y = 0; y < h; y++) {
        for (var x = 0; x < w; x++) {
          if (on[y * w + x] != 0) out.set(x + ox, y + oy);
        }
      }
    }
    return out;
  }

  /// The texels of this set and those within [r] texels of them.
  PromptMask grown(int r) {
    final out = PromptMask(w, h);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        if (on[y * w + x] == 0) continue;
        for (var j = -r; j <= r; j++) {
          for (var i = -r; i <= r; i++) {
            out.set(x + i, y + j);
          }
        }
      }
    }
    return out;
  }
}

/// Fills the texels of [region] in [p] along each row, from the texel left
/// of a run to the texel right of it, as the smooth shading of a prompt's
/// top face runs [LOCAL S2 ui_quicktimeEvent_PromptFacebuttonDownFill, the
/// cap's shading changes down the face and slowly along a row].
void promptFillRows(PromptPixels p, PromptMask region) {
  for (var y = 0; y < p.h; y++) {
    var x = 0;
    while (x < p.w) {
      if (!region.get(x, y)) {
        x++;
        continue;
      }
      final a = x - 1;
      var b = x;
      while (b < p.w && region.get(b, y)) {
        b++;
      }
      final ca = p.inside(a, y) ? p.at(a, y) : p.at(math.min(b, p.w - 1), y);
      final cb = b < p.w ? p.at(b, y) : ca;
      for (var i = x; i < b; i++) {
        final t = (i - a) / (b - a);
        final o = p.at(i, y);
        for (var c = 0; c < 3; c++) {
          p.px[o + c] = (p.px[ca + c] * (1 - t) + p.px[cb + c] * t).round();
        }
      }
      x = b;
    }
  }
}

/// Darkens the texels of [m] in [p] to [ratio] of their colour.
void promptDarken(PromptPixels p, PromptMask m, double ratio) {
  for (var i = 0; i < m.on.length; i++) {
    if (m.on[i] == 0) continue;
    for (var c = 0; c < 3; c++) {
      p.px[i * 4 + c] = (p.px[i * 4 + c] * ratio).round();
    }
  }
}

/// A value from 0 to 1 for the texel block i, j, the same on every run.
double promptHash(int i, int j) {
  var h = (i * 73856093) ^ (j * 19349663);
  h = (h ^ (h >> 13)) * 1274126177;
  return ((h ^ (h >> 16)) & 0xffff) / 0xffff;
}

/// The light colours of a timed prompt's forming letter, the brightest
/// texel of [old] in [p] and that colour a fifth darker.
(int, int) promptLetterColours(PromptPixels p, PromptMask old) {
  var best = 0, at = -1;
  for (var i = 0; i < old.on.length; i++) {
    if (old.on[i] == 0) continue;
    final b = p.px[i * 4];
    if (b > best) {
      best = b;
      at = i;
    }
  }
  if (at < 0) return (0xFFB0B0B0, 0xFF8C8C8C);
  int argb(double k) =>
      0xFF000000 |
      ((p.px[at * 4] * k).round() << 16) |
      ((p.px[at * 4 + 1] * k).round() << 8) |
      (p.px[at * 4 + 2] * k).round();
  return (argb(1), argb(0.8));
}

/// Sets the texel x, y of [p] to [argb], opaque.
void promptPut(PromptPixels p, int x, int y, int argb) {
  if (!p.inside(x, y)) return;
  final o = p.at(x, y);
  p.px[o] = (argb >> 16) & 0xff;
  p.px[o + 1] = (argb >> 8) & 0xff;
  p.px[o + 2] = argb & 0xff;
  p.px[o + 3] = (argb >>> 24) & 0xff;
}

/// The bounds of the texels of [p] with alpha over 128, x0, y0, x1, y1
/// inclusive, or null for none.
(int, int, int, int)? promptOpaqueBox(PromptPixels p) {
  var x0 = p.w, y0 = p.h, x1 = -1, y1 = -1;
  for (var y = 0; y < p.h; y++) {
    for (var x = 0; x < p.w; x++) {
      if (p.px[p.at(x, y) + 3] <= 128) continue;
      if (x < x0) x0 = x;
      if (x > x1) x1 = x;
      if (y < y0) y0 = y;
      if (y > y1) y1 = y;
    }
  }
  return x1 < 0 ? null : (x0, y0, x1, y1);
}

/// Draws the '#' cells of [rows] in [p] in [argb], as large as the box x0,
/// y0, x1, y1 allows with the shape kept, centred. Returns the drawn
/// texels.
PromptMask promptStamp(
  PromptPixels p,
  List<String> rows,
  (int, int, int, int) box,
  int argb,
) {
  final m = promptCells(p.w, p.h, rows, box, whole: false);
  for (var i = 0; i < m.on.length; i++) {
    if (m.on[i] != 0) promptPut(p, i % p.w, i ~/ p.w, argb);
  }
  return m;
}

/// The texels of the '#' cells of [rows] in the box x0, y0, x1, y1 of a
/// [w] by [h] picture, centred. The cells are the largest [whole] ones that
/// fit, or else as large as the box allows, some a texel wider than others.
PromptMask promptCells(
  int w,
  int h,
  List<String> rows,
  (int, int, int, int) box, {
  bool whole = true,
}) {
  final (x0, y0, x1, y1) = box;
  final cols = rows.fold(0, (n, r) => r.length > n ? r.length : n);
  final n = rows.length;
  final bw = x1 - x0 + 1, bh = y1 - y0 + 1;
  var cell = math.min(bw / cols, bh / n);
  if (whole) cell = math.max(1, cell.floor()).toDouble();
  final gw = (cols * cell).round(), gh = (n * cell).round();
  final ox = x0 + (bw - gw) ~/ 2, oy = y0 + (bh - gh) ~/ 2;
  final m = PromptMask(w, h);
  for (var y = 0; y < gh; y++) {
    final row = rows[y * n ~/ gh];
    for (var x = 0; x < gw; x++) {
      final i = x * cols ~/ gw;
      if (i < row.length && row[i] == '#') m.set(ox + x, oy + y);
    }
  }
  return m;
}

/// Draws [argb] on the texels within [r] texels of [p]'s opaque texels that
/// are not opaque themselves, under them. The aiming trigger has such a red
/// outline [LOCAL S2 ui_reticle_actionTriggerRight].
void promptOutline(PromptPixels p, int r, int argb) {
  final solid = PromptMask(p.w, p.h);
  for (var i = 0; i < solid.on.length; i++) {
    if (p.px[i * 4 + 3] > 128) solid.on[i] = 1;
  }
  final ring = solid.grown(r);
  for (var i = 0; i < ring.on.length; i++) {
    if (ring.on[i] == 0) continue;
    final o = i * 4;
    final a = p.px[o + 3] / 255;
    for (var c = 0; c < 3; c++) {
      final under = (argb >> (16 - c * 8)) & 0xff;
      p.px[o + c] = (p.px[o + c] * a + under * (1 - a)).round();
    }
    p.px[o + 3] = 255;
  }
}

/// Recolours the light texels of [p] from their own hue to [argb] by their
/// brightness, and its dark texels to [argb] darkened as the dark ones are
/// darker than the light ones. It gives S2's press-and-hold ring another
/// button's colour [LOCAL S2 ui_pressAndHold_actionPrompt, a green ring and
/// letter on a disc of that green darkened].
void promptRecolour(PromptPixels p, int argb, int lightArgb) {
  final lr = (lightArgb >> 16) & 0xff, lg = (lightArgb >> 8) & 0xff;
  final lb = lightArgb & 0xff;
  final light = math.max(1, math.max(lr, math.max(lg, lb)));
  for (var i = 0; i < p.w * p.h; i++) {
    final o = i * 4;
    if (p.px[o + 3] == 0) continue;
    final k = math.max(p.px[o], math.max(p.px[o + 1], p.px[o + 2])) / light;
    p.px[o] = (((argb >> 16) & 0xff) * k).round().clamp(0, 255);
    p.px[o + 1] = (((argb >> 8) & 0xff) * k).round().clamp(0, 255);
    p.px[o + 2] = ((argb & 0xff) * k).round().clamp(0, 255);
  }
}

/// Draws the '#' cells of [rows] in [p] in the box as a key's label is
/// drawn, dark with a light texel above and a grey one right of and under
/// each cell that no cell covers [LOCAL S2
/// ui_notification_keyboardAndMouseQ].
void promptKeyLabel(
  PromptPixels p,
  List<String> rows,
  (int, int, int, int) box,
) {
  final m = promptCells(p.w, p.h, rows, box);
  for (var y = 0; y < p.h; y++) {
    for (var x = 0; x < p.w; x++) {
      if (!m.get(x, y)) continue;
      if (!m.get(x, y - 1)) promptPut(p, x, y - 1, 0xFFAAAAAA);
      if (!m.get(x + 1, y)) promptPut(p, x + 1, y, 0xFF777777);
      if (!m.get(x, y + 1)) promptPut(p, x, y + 1, 0xFF777777);
    }
  }
  for (var i = 0; i < m.on.length; i++) {
    if (m.on[i] != 0) promptPut(p, i % p.w, i ~/ p.w, 0xFF333333);
  }
}
