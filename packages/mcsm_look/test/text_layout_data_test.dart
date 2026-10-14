@Tags(['slicedata'])
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:mcsm_look/mcsm_look.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';
import 'package:mcsm_paths/mcsm_paths.dart';

final _slice =
    Platform.environment['MCSM_SLICE'] ??
    mcsmPath('converted/s1/slices/adv_forestTreehouse');

/// The signpost's text in the slice's font, "Mojang Bitmap_72" (height 72,
/// base 66, proportional advances; REPORT-text2-render §7 worked the
/// Unifont_74 copy of the file, which the game doesn't load): line 1
/// 551 × 0.7 = 385.7 px wide, line 2 308 px; heights 50.4 and 72.
void main() {
  final file = File('$_slice/fonts/mojangBitmap_noFilter.json');
  test('the signpost: lines 385.7 and 308 px; first glyphs at −191.45 and '
      '−152', () {
    final font = TextFont.fromJson(
      jsonDecode(file.readAsStringSync()) as Map<String, Object?>,
    );
    final l = layoutText(
      '^glyphScale:0.7^Gabriel Keynote!\n^glyphScale:1^^color:red^SOLD OUT',
      font,
      TextLayoutStyle(
        color: Vector4(1, 1, 1, 1),
        shadowColor: Vector4(0, 0, 0, 0.6),
        shadowHeight: 7,
      ),
      width: 600,
      hAlign: 2,
      vAlign: 2,
    );
    expect(l.lines.map((x) => x.width), [
      closeTo(385.7, 1e-4),
      closeTo(308, 1e-4),
    ]);
    expect(l.lines.map((x) => x.height), [
      closeTo(50.4, 1e-4),
      closeTo(72, 1e-4),
    ]);
    final ink = l.quads.where((q) => !q.shadow).toList();
    // 'G': x0 −192.85 + 2·0.7; top 61.2 − 50.4 + (72 − 18)·0.7.
    expect(ink.first.left, closeTo(-191.45, 1e-4));
    expect(ink.first.topY, closeTo(48.6, 1e-4));
    expect(ink.first.bottomY, closeTo(15.0, 1e-4));
    // 'S': x0 −154 + 2; top −61.2 + 72 − 18.
    expect(ink[15].left, closeTo(-152, 1e-4));
    expect(ink[15].topY, closeTo(-7.2, 1e-4));
    expect(ink[15].color, Vector4(1, 0, 0, 1));
    expect(ink.map((q) => q.bottomY).reduce(math.min), closeTo(-55.2, 1e-4));
  }, skip: file.existsSync() ? false : 'no slice fonts');
}
