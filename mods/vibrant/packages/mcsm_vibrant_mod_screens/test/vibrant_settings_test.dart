import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_look/mcsm_look.dart' show FrameLooks;
import 'package:mcsm_ui/mcsm_ui.dart';
import 'package:mcsm_vibrant_mod/mcsm_vibrant_mod.dart';
import 'package:mcsm_vibrant_mod_screens/mcsm_vibrant_mod_screens.dart';

class _Options implements UiOptions {
  @override
  final prefs = <String, String>{};

  @override
  void setPref(String key, String? value) =>
      value == null ? prefs.remove(key) : prefs[key] = value;

  @override
  void open(String page) {}

  @override
  void back() {}
}

void main() {
  test('the look is off by default and its options show while it is on', () {
    final settings = VibrantSettings(), options = _Options();
    expect(settings.rows('display', options), isEmpty);
    final off = settings.rows('graphics', options);
    expect(off, hasLength(1));
    final look = off.single as UiSettingChoice;
    expect(look.index, 0);

    look.onChanged(1);
    expect(options.prefs, {FrameLooks.key: vibrantId});
    expect(settings.rows('graphics', options), hasLength(3));

    look.onChanged(0);
    expect(options.prefs, isEmpty);
  });

  test('an option at its default leaves no pref', () {
    final settings = VibrantSettings();
    final options = _Options()..prefs[FrameLooks.key] = vibrantId;
    final rows = settings.rows('graphics', options);
    final bloom = rows[1] as UiSettingSlider;
    final adaptation = rows[2] as UiSettingChoice;
    expect(bloom.value, 0.5);
    expect(adaptation.index, 1);

    bloom.onChanged(0.25);
    adaptation.onChanged(0);
    expect(options.prefs[vibrantBloomKey], '50');
    expect(options.prefs[vibrantAdaptationKey], '0');

    bloom.onChanged(0.5);
    adaptation.onChanged(1);
    expect(options.prefs, {FrameLooks.key: vibrantId});
  });
}
