import 'package:flutter/foundation.dart';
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
    final settings = VibrantSettings(screenLines: () => 1080),
        options = _Options();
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
    final settings = VibrantSettings(screenLines: () => 1080);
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

  test('a preset sets its options and a change of one makes it custom', () {
    final options = _Options()..prefs[FrameLooks.key] = vibrantId;
    UiSettingChoice row(String id) =>
        VibrantSettings(
              screenLines: () => 2160,
            ).rows('graphics', options).firstWhere((r) => r.id == id)
            as UiSettingChoice;
    expect(row('vibrantPreset').values, ['Low', 'Medium', 'High', 'Ultra']);
    row('vibrantPreset').onChanged(VibrantPreset.ultra.index);
    expect(options.prefs[vibrantBounceKey], 'high');
    row('vibrantPreset').onChanged(VibrantPreset.low.index);
    expect(options.prefs[renderScaleKey], '50');
    expect(row('vibrantContact').index, 0);
    expect(row('vibrantBounce').index, 0);

    row('vibrantContact').onChanged(1);
    final custom = row('vibrantPreset');
    expect(custom.values[custom.index], 'Custom');
    custom.onChanged(custom.index);
    expect(options.prefs[renderScaleKey], '50');
    custom.onChanged(VibrantPreset.high.index);
    expect(options.prefs, {FrameLooks.key: vibrantId, renderScaleKey: '85'});
  });

  test('a Mac starts with Low, unless the player has chosen before', () {
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final settings = VibrantSettings(screenLines: () => 1964);
    _Options turnOn(TargetPlatform platform, [Map<String, String>? had]) {
      debugDefaultTargetPlatformOverride = platform;
      final options = _Options()..prefs.addAll(had ?? const {});
      (settings.rows('graphics', options).single as UiSettingChoice).onChanged(
        1,
      );
      return options;
    }

    final mac = turnOn(TargetPlatform.macOS).prefs;
    expect(VibrantPreset.of(mac, 1964), VibrantPreset.low);
    expect(turnOn(TargetPlatform.linux).prefs, {FrameLooks.key: vibrantId});
    expect(turnOn(TargetPlatform.macOS, {vibrantBounceKey: 'high'}).prefs, {
      FrameLooks.key: vibrantId,
      vibrantBounceKey: 'high',
    });
  });

  test('a preset has about the same lines on every screen', () {
    int linesOf(VibrantPreset p, int screen) =>
        screen * int.parse(p.valueOf(renderScaleKey, screen) ?? '100') ~/ 100;
    for (final screen in [1964, 2160, 2880]) {
      expect(linesOf(VibrantPreset.low, screen), closeTo(1080, 400));
      expect(linesOf(VibrantPreset.medium, screen), closeTo(1440, 100));
      expect(linesOf(VibrantPreset.high, screen), closeTo(1800, 180));
      expect(linesOf(VibrantPreset.ultra, screen), screen);
    }
    for (final p in VibrantPreset.values) {
      expect(p.valueOf(renderScaleKey, 1080), isNull);
    }
  });

  test('the options write the values that the look reads', () {
    final options = _Options()..prefs[FrameLooks.key] = vibrantId;
    UiSetting row(String id) => VibrantSettings(
      screenLines: () => 1080,
    ).rows('graphics', options).firstWhere((r) => r.id == id);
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
