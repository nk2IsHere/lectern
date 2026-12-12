import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_player/src/app/launch/graphics_options.dart';
import 'package:mcsm_player/src/app/launch/launcher_settings.dart';
import 'package:mcsm_player/src/app/menu/player_rows.dart';
import 'package:mcsm_player/src/app/platform/ui_msaa.dart';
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
  test('the count is 4 without the option and takes 1, 2, 4 and 8', () {
    expect(uiMsaaOf(const {}), 4);
    for (final n in [1, 2, 4, 8]) {
      expect(uiMsaaOf({uiMsaaKey: '$n'}), n);
    }
    expect(uiMsaaOf(const {uiMsaaKey: '3'}), 4);
    expect(uiMsaaOf(const {uiMsaaKey: 'x'}), 4);
  });

  test('the row keeps its value in the player\'s options and the launcher '
      'keeps them across starts', () {
    final prefs = <String, String>{};
    _Options options() => _Options(prefs);
    var row = uiMsaaRow(options(), deviceCounts: 1 | 2 | 4 | 8);
    expect(row.label, 'Interface Anti-Aliasing');
    expect(row.values, ['Off', '2x', '4x', '8x']);
    expect(row.index, 2);
    row.onChanged(0);
    expect(prefs, {uiMsaaKey: '1'});
    row = uiMsaaRow(options(), deviceCounts: 1 | 2 | 4 | 8);
    expect(row.index, 0);
    final tmp = Directory.systemTemp.createTempSync('mcsm_ui_msaa');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final path = '${tmp.path}/launcher.json';
    LauncherSettings(path).renderPrefs = prefs;
    expect(uiMsaaOf(LauncherSettings(path).renderPrefs), 1);
    // Back at 4x the option goes.
    row.onChanged(2);
    expect(prefs, isEmpty);
  });

  test('a count that the graphics card lacks takes no pick', () {
    final row = uiMsaaRow(_Options({}), deviceCounts: 1 | 2 | 4);
    expect(row.valueDisabled!(3), 'This graphics card has no 8x.');
    for (final i in [0, 1, 2]) {
      expect(row.valueDisabled!(i), isNull);
    }
  });

  test('the settings pages in play can show the row', () {
    expect(playerOptionRows['uiMsaa'], isNotNull);
  });

  test('Settings, Graphics has Shadow Edges, which the anti-aliasing rows '
      'follow', () {
    expect(
      graphicsOptions.map((g) => g.key),
      contains('Render - Shadow Edges'),
    );
  });
}
