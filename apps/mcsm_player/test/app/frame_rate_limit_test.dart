import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_player/src/app/platform/frame_rate_limit.dart';
import 'package:mcsm_ui/mcsm_ui.dart' show UiOptions;

/// The player's options over [prefs].
final class _Options implements UiOptions {
  _Options(this._prefs);

  final Map<String, String> _prefs;

  @override
  Map<String, String> get prefs => {..._prefs};

  @override
  void setPref(String key, String? value) =>
      value == null ? _prefs.remove(key) : _prefs[key] = value;

  @override
  void open(String page) {}

  @override
  void back() {}
}

void main() {
  test('Auto without the option or with a value it does not take', () {
    expect(frameRateLimitOf(const {}), isNull);
    expect(frameRateLimitOf(const {frameRateLimitKey: '45'}), isNull);
    expect(frameRateLimitOf(const {frameRateLimitKey: 'x'}), isNull);
    expect(frameRateLimitOf(const {frameRateLimitKey: 'display'}), 0);
    expect(frameRateLimitOf(const {frameRateLimitKey: '60'}), 60);
    expect(frameRateLimitOf(const {frameRateLimitKey: '30'}), 30);
  });

  test('a limit is a divisor by the display\'s rate, not a divisor', () {
    expect(frameRateDivisor(null, 120), isNull);
    expect(frameRateDivisor(0, 120), 1);
    expect(frameRateDivisor(0, 60), 1);
    expect(frameRateDivisor(60, 120), 2);
    expect(frameRateDivisor(60, 60), 1);
    expect(frameRateDivisor(30, 120), 4);
    expect(frameRateDivisor(30, 60), 2);
    // 144 Hz: 72 and 36 pictures a second, the nearest whole shares.
    expect(frameRateDivisor(60, 144), 2);
    expect(frameRateDivisor(30, 144), 4);
    // At most every fourth frame, and every frame on a slower display.
    expect(frameRateDivisor(30, 240), 4);
    expect(frameRateDivisor(60, 50), 1);
    expect(frameRateDivisor(60, 0), 1);
  });

  test('the row keeps its value in the player\'s options', () {
    final prefs = <String, String>{};
    var row = frameRateLimitRow(_Options(prefs));
    expect(row.values, ['Auto', 'Display Rate', '60', '30']);
    expect(row.index, 0);
    expect(row.defaultIndex, 0);
    for (final (i, value) in [(1, 'display'), (2, '60'), (3, '30')]) {
      row.onChanged(i);
      expect(prefs[frameRateLimitKey], value);
      row = frameRateLimitRow(_Options(prefs));
      expect(row.index, i);
    }
    row.onChanged(0);
    expect(prefs.containsKey(frameRateLimitKey), isFalse);
  });

  test('the setting keeps the limit of the options it gets', () {
    final s = FrameRateLimitSetting();
    s.optionsChanged(const {frameRateLimitKey: '60'});
    expect(FrameRateLimitSetting.limit, 60);
    s.optionsChanged(const {});
    expect(FrameRateLimitSetting.limit, isNull);
  });
}
