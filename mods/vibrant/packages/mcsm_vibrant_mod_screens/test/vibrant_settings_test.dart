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
    final ids = [for (final r in settings.rows('graphics', options)) r.id];
    expect(ids.first, look.id);
    expect(ids, contains('vibrantBloom'));
    expect(ids.toSet(), hasLength(ids.length));

    look.onChanged(0);
    expect(options.prefs, isEmpty);
  });

  test('an option at its default leaves no pref', () {
    final settings = VibrantSettings();
    final options = _Options()..prefs[FrameLooks.key] = vibrantId;
    final on = {FrameLooks.key: vibrantId};
    for (final row in settings.rows('graphics', options).skip(1)) {
      UiSetting now() =>
          settings.rows('graphics', options).firstWhere((r) => r.id == row.id);
      switch (row) {
        case UiSettingChoice(:final index, :final values, :final onChanged):
          expect(index, row.defaultIndex, reason: row.id);
          for (var i = 0; i < values.length; i++) {
            onChanged(i);
            expect((now() as UiSettingChoice).index, i, reason: row.id);
            expect(options.prefs, i == index ? on : isNot(on), reason: row.id);
          }
          onChanged(index);
        case UiSettingSlider(:final value, :final onChanged):
          expect(value, row.defaultValue, reason: row.id);
          onChanged(0.25);
          expect((now() as UiSettingSlider).value, 0.25, reason: row.id);
          expect(options.prefs, isNot(on), reason: row.id);
          onChanged(value);
        case _:
          fail('${row.id} is of a kind that this test does not know');
      }
      expect(options.prefs, on, reason: row.id);
    }
  });

  test('the options write the values that the look reads', () {
    final options = _Options()..prefs[FrameLooks.key] = vibrantId;
    UiSetting row(String id) => VibrantSettings()
        .rows('graphics', options)
        .firstWhere((r) => r.id == id);
    (row('vibrantBloom') as UiSettingSlider).onChanged(0.25);
    (row('vibrantShafts') as UiSettingChoice).onChanged(2);
    (row('vibrantBlocks') as UiSettingChoice).onChanged(0);
    (row('vibrantAdaptation') as UiSettingChoice).onChanged(0);
    expect(options.prefs, {
      FrameLooks.key: vibrantId,
      vibrantBloomKey: '50',
      vibrantShaftsKey: 'high',
      vibrantBlocksKey: 'off',
      vibrantAdaptationKey: '0',
    });
  });
}
