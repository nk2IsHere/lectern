import 'dart:typed_data';

import 'package:mcsm_look/src/render/texture_range.dart';
import 'package:prismarine_assets/prismarine_assets.dart';
import 'package:test/test.dart';

/// A texture of grey texels [side] across, whose brightness [of] gives by
/// their number.
Uint8List _grey(
  int side,
  int Function(int i) of, {
  int Function(int i)? alpha,
}) => encodeKtx2(
  format: Ktx2Format.rgba8Srgb,
  width: side,
  height: side,
  levels: [
    Uint8List.fromList([
      for (var i = 0; i < side * side; i++) ...[
        of(i),
        of(i),
        of(i),
        alpha?.call(i) ?? 255,
      ],
    ]),
  ],
);

void main() {
  test('the range of a block is its darkest and its brightest texel', () {
    final range = brightnessRange(
      _grey(16, (i) => i == 7 ? 0 : 100 + i % 16 * 10),
    )!;
    expect(range.dark, 0);
    // A byte of 250 is 0.956 in linear light.
    expect(range.bright, closeTo(0.978, 0.003));
  });

  test('a hole counts for nothing', () {
    final range = brightnessRange(
      _grey(16, (i) => i < 8 ? 0 : 128, alpha: (i) => i < 8 ? 0 : 255),
    )!;
    expect(range.dark, range.bright);
    expect(brightnessRange(_grey(16, (i) => 128, alpha: (i) => 0)), isNull);
  });

  test('a few cracks do not widen the range of a large texture', () {
    final range = brightnessRange(
      _grey(64, (i) => i % 64 == 0 ? 0 : (i.isEven ? 100 : 160)),
    )!;
    expect(range.dark, greaterThan(0.3));
    expect(range.bright, lessThan(0.7));
  });

  test('a compressed texture gives the range of a strip of it', () {
    // Each block of BC1 has the end colours white and black in 16 texels of
    // the first.
    final block = [0xff, 0xff, 0, 0, 0, 0, 0, 0];
    final range = brightnessRange(
      encodeKtx2(
        format: Ktx2Format.bc1Srgb,
        width: 64,
        height: 64,
        levels: [
          Uint8List.fromList([for (var i = 0; i < 256; i++) ...block]),
        ],
      ),
    )!;
    expect((range.dark, range.bright), (1, 1));
  });

  test('an atlas has no range', () {
    expect(brightnessRange(_grey(512, (i) => 128)), isNull);
  });
}
