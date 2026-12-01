import 'dart:typed_data';
import 'dart:ui' show Size;

import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_hdr_mod/mcsm_hdr_mod.dart';
import 'package:mcsm_ui/mcsm_ui.dart';

class _Options implements UiOptions {
  @override
  final prefs = <String, String>{};
  final opened = <String>[];

  @override
  void setPref(String key, String? value) =>
      value == null ? prefs.remove(key) : prefs[key] = value;

  @override
  void open(String page) => opened.add(page);

  @override
  void back() {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('the highlight curve keeps paper white and approaches the peak', () {
    for (final x in [0.0, 0.25, 0.5, 1.0]) {
      expect(highlight(x, 4), x);
    }
    // The spec's table at a 1000-nit peak over 250-nit paper white.
    const table = [
      (1.25, 1.24),
      (1.5, 1.46),
      (2.0, 1.85),
      (4.0, 2.90),
      (16.0, 3.98),
    ];
    for (final (x, h) in table) {
      expect(highlight(x, 4), closeTo(h, 0.005));
    }
    // The slope starts at 1 above paper white.
    expect((highlight(1 + 1e-6, 4) - 1) / 1e-6, closeTo(1, 1e-5));
    // A peak at paper white is the SDR clip.
    expect(highlight(3, 1), 1);
    expect(highlight(0.5, 1), 0.5);
    expect(highlight(1e6, 4), lessThanOrEqualTo(4));
  });

  test('the extended sRGB curve goes both ways', () {
    for (final x in [-2.0, -0.5, 0.0, 0.002, 0.2, 0.5, 1.0, 2.0, 4.0, 16.0]) {
      expect(srgbDecode(srgbEncode(x)), closeTo(x, 1e-9 * (1 + x.abs())));
    }
    expect(srgbEncode(1), closeTo(1, 1e-12));
    expect(srgbEncode(0.5), closeTo(0.7353569830524495, 1e-12));
    expect(srgbEncode(-0.5), closeTo(-0.7353569830524495, 1e-12));
    expect(srgbEncode(2), greaterThan(1));
  });

  test('the black level keeps black and white and moves the foot', () {
    expect(blackLevel(0.3, 0), 0.3);
    expect(blackLevel(0, 1), 0);
    expect(blackLevel(1, 1), 1);
    expect(blackLevel(2, -1), 2);
    expect(blackLevel(3 / 255, 1), greaterThan(0.09));
    expect(blackLevel(3 / 255, -1), lessThan(0.002));
    expect(blackLevel(0.8, 1), closeTo(0.8, 0.001));
  });

  test('half floats round to the nearest even', () {
    expect(halfBits(1), 0x3c00);
    expect(halfBits(2), 0x4000);
    expect(halfBits(0.5), 0x3800);
    expect(halfBits(-1), 0xbc00);
    expect(halfBits(65504), 0x7bff);
    expect(halfBits(1e6), 0x7c00);
    expect(halfBits(0), 0);
    // The smallest subnormal half.
    expect(halfBits(5.960464477539063e-8), 1);
    // Between 1 and the next half: ties go to the even one.
    expect(halfBits(1 + 1 / 2048), 0x3c00);
    expect(halfBits(1 + 3 / 2048), 0x3c02);
  });

  test('half floats read back as their values', () {
    for (final v in [0.0, 1.0, -2.5, 0.5, 65504.0, 5.960464477539063e-8]) {
      expect(halfValue(halfBits(v)), v);
    }
    final halves = ByteData(8);
    for (var i = 0; i < 4; i++) {
      halves.setUint16(i * 2, halfBits(i + 1.0), Endian.host);
    }
    expect(readExtended(halves, 1), [1, 2, 3, 4]);
  });

  test('an EXR file holds its header, offsets and half rows', () {
    final rgba = Float32List.fromList([1, 2, 4, 1, 0.5, 0.25, 0, 1]);
    final f = halfExr(rgba, 2, 1);
    final b = ByteData.sublistView(f);
    expect(b.getUint32(0, Endian.little), 20000630);
    expect(b.getUint32(4, Endian.little), 2);
    // One row: its offset points to its block, which ends the file.
    final header = f.length - 8 - (8 + 2 * 4 * 2);
    final offset = b.getUint64(header, Endian.little);
    expect(offset, header + 8);
    expect(b.getInt32(offset, Endian.little), 0);
    expect(b.getInt32(offset + 4, Endian.little), 16);
    int at(int channel, int x) =>
        b.getUint16(offset + 8 + channel * 4 + x * 2, Endian.little);
    // A, B, G, R.
    expect(
      [at(0, 0), at(1, 0), at(2, 0), at(3, 0)],
      [0x3c00, 0x4400, 0x4000, 0x3c00],
    );
    expect(at(3, 1), 0x3800);
  });

  test('the share above paper white and the largest value', () {
    final r = rangeAbove(Float32List.fromList([1, 1, 1, 1, 2, 0, 0, 1]));
    expect(r.share, 0.5);
    expect(r.largest, 2);
  });

  test('the Display tab shows the rows only for a display that has HDR', () {
    final d = HdrDisplay(enabled: true, environment: const {});
    final s = HdrSettings(d);
    final o = _Options();
    expect(s.rows('display', o), isEmpty);
    d.supported = true;
    expect(s.rows('display', o).map((r) => r.id), ['hdr']);
    expect(s.rows('audio', o), isEmpty);
    (s.rows('display', o).first as UiSettingChoice).onChanged(1);
    expect(o.prefs[hdrKey], '1');
    s.optionsChanged(o.prefs);
    expect(d.on, isTrue);
    expect(s.rows('display', o).map((r) => r.id), contains('hdrSetup'));
    final setup = s.rows('display', o).last as UiSettingButton;
    setup.onPressed();
    expect(o.opened, [hdrSetupPage]);
  });

  test('the pattern keeps whole device pixels a texel', () {
    // The setup's box at a scale of 0.9375 on a display of two device
    // pixels a pixel takes one device pixel a texel in its middle.
    final r = patternRect(const Size(937.5, 262.5), 2, 992, 300);
    expect(r.width * 2, 992);
    expect(r.height * 2, 300);
    expect(r.left * 2, 442);
    // A box smaller than the image scales it down to fit.
    expect(patternRect(const Size(496, 300), 1, 992, 300).width, 496);
  });
}
