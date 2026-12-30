import 'dart:math' as math;

import 'package:lectern_mod/lectern_mod.dart';

import 'fight_slots.dart' show gameUnits;

/// The textures of the bar: its frame, the part that is left, the last use and
/// the sign beside it.
const barTextures = [
  'ui_combat_staminaBarBackground',
  'ui_combat_staminaBarFill',
  'ui_combat_staminaBarFillSpent',
  'ui_combat_staminaBarIcon',
];

/// The bar of the stamina where the game has none, at the place of Season Two's
/// [LOCAL S2 ui_combat.scene and the ui_combat_staminaBar meshes]: the share that
/// is `left`, the share `spent` up to which it shows the last use, whether all of
/// it was used, `tired`, and the seconds since then, `beat`. The part that is left
/// gets red with its last half, and the frame blinks while the player is tired.
void drawBar(ScreenValues v, Drawing to) {
  final left = v.number('bar', 'left'), spent = v.number('bar', 'spent');
  final blinks = v.flag('bar', 'tired') && v.number('bar', 'beat') % 0.45 < 0.3;
  final low = math.min(1.0, left * 2);
  to.inPixels = true;
  var lacks = false;
  for (var i = 0; i < barTextures.length; i++) {
    lacks = lacks || to.lacks(barTextures[i]);
  }
  if (lacks) {
    _shapes(to, left, spent, low, blinks ? 1 : 0);
  } else {
    // A picture that is not there yet leaves its place empty.
    final frame = blinks ? 0.0 : 1.0;
    // Boxes in units of the screen, whose y goes up.
    to.mix(1, frame, frame);
    _part(to, 0, -7.86, 3.51, -2.74, 3.188, 0.4688, 0.5316, 1);
    to.mix(1, 1, 1);
    _part(to, 2, -7.85, 3.463, -2.73, 3.235, 0.478, 0.5225, spent);
    to.mix(1, low, low);
    _part(to, 1, -7.838, 3.437, -2.718, 3.229, 0.4816, 0.5191, left);
    to.mix(1, frame, frame);
    _part(to, 3, -9.04, 3.681, -7.76, 3.04, 0.2363, 0.7374, 1);
  }
  to.inPixels = false;
}

double _x(Drawing to, double x) =>
    to.pixelWidth / 2 + x * (to.pixelHeight / gameUnits);
double _y(Drawing to, double y) =>
    to.pixelHeight / 2 - y * (to.pixelHeight / gameUnits);

/// The part of the texture [n] from the line [from] to [last], as shares of its
/// height, in a box, of both the [share] from the left.
void _part(
  Drawing to,
  int n,
  double left,
  double top,
  double right,
  double bottom,
  double from,
  double last,
  double share,
) {
  if (share <= 0) return;
  to.picture(
    barTextures[n],
    _x(to, left),
    _y(to, top),
    _x(to, left + (right - left) * share),
    _y(to, top + (bottom - top)),
    v0: from,
    u1: share,
    v1: last,
    smooth: true,
  );
}

/// The same bar in shapes of our own, for a look without the textures: a frame
/// of a light and a dark half around a black ground, the last use, the part that
/// is left and a bolt. [frame] is the share of red in the frame.
void _shapes(Drawing to, double left, double spent, double low, double frame) {
  const light = 0xf6e47c, dark = 0xb39a0a;
  const outer = (l: -7.86, t: 3.51, r: -2.74, b: 3.188);
  const inner = (l: -7.78, t: 3.43, r: -2.82, b: 3.268);
  void halves(
    ({double l, double t, double r, double b}) box,
    int top,
    int bottom,
    double red, [
    double share = 1,
  ]) {
    if (share <= 0) return;
    final l = _x(to, box.l), r = _x(to, box.l + (box.r - box.l) * share);
    final middle = _y(to, box.t + (box.b - box.t) / 2);
    _red(to, top, red);
    to.rect(l, _y(to, box.t), r, middle);
    _red(to, bottom, red);
    to.rect(l, middle, r, _y(to, box.b));
  }

  halves(outer, light, dark, frame);
  halves(inner, 0, 0, 0);
  halves(inner, 0x766606, 0x5a4d06, 0, spent);
  halves(inner, light, dark, 1 - low, left);
  const cell = 0.075, x0 = -8.69, y0 = 3.71;
  for (var y = 0; y < _bolt.length; y++) {
    final row = _bolt[y];
    for (var x = 0; x < row.length; x++) {
      final c = switch (row.codeUnitAt(x)) {
        0x6c => light,
        0x6d => 0xeccb0c,
        0x64 => dark,
        _ => -1,
      };
      if (c < 0) continue;
      _red(to, c, frame);
      to.rect(
        _x(to, x0 + x * cell),
        _y(to, y0 - y * cell),
        _x(to, x0 + (x + 1) * cell),
        _y(to, y0 - (y + 1) * cell),
        smooth: false,
      );
    }
  }
}

/// Takes the colour [c] with the [share] of its green and blue gone.
void _red(Drawing to, int c, double share) => to.mix(
  (c >> 16 & 0xff) / 255,
  (c >> 8 & 0xff) / 255 * (1 - share),
  (c & 0xff) / 255 * (1 - share),
);

/// A bolt of our own, a letter for each pixel: light, middle and dark.
const _bolt = [
  '..lmmd.',
  '..lmd..',
  '.lmmd..',
  '.lmmmmd',
  'lmmmmd.',
  '..lmd..',
  '.lmd...',
  '.ld....',
  'ld.....',
];
