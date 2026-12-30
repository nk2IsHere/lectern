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

  test('the black level keeps black and white and moves the foot', () {
    expect(blackLevel(0.3, 0), 0.3);
    expect(blackLevel(0, 1), 0);
    expect(blackLevel(1, 1), 1);
    expect(blackLevel(2, -1), 2);
    expect(blackLevel(3 / 255, 1), greaterThan(0.09));
    expect(blackLevel(3 / 255, -1), lessThan(0.002));
    expect(blackLevel(0.8, 1), closeTo(0.8, 0.001));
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
