// MCSM_UI_KEYS: the UI's own keys of a screen in play pressed at game
// times, for unattended checks of the settings' tab switches and the pause
// menu's Developer entry in play.
import 'dart:io';

import 'package:mcsm_ui/mcsm_ui.dart' show UiKey;

/// The keys of `MCSM_UI_KEYS` in the form `35:E,37.5:Q`, a time in seconds
/// and a key joined by commas. The key is `Q` for the previous tab, `E` for
/// the next tab, `U` for up, `D` for down or `P` for press.
final class UiKeyScript {
  UiKeyScript(this._keys);

  /// The script of the environment, or null without one.
  static UiKeyScript? fromEnvironment() {
    final spec = Platform.environment['MCSM_UI_KEYS'];
    if (spec == null || spec.isEmpty) return null;
    return UiKeyScript([
      for (final part in spec.split(','))
        (
          double.parse(part.substring(0, part.indexOf(':'))),
          switch (part.substring(part.indexOf(':') + 1).toUpperCase()) {
            'Q' => UiKey.tabLeft,
            'E' => UiKey.tabRight,
            'U' => UiKey.up,
            'D' => UiKey.down,
            'P' => UiKey.press,
            final k => throw FormatException('MCSM_UI_KEYS: no key $k'),
          },
        ),
    ]);
  }

  /// The keys still to press by their times, in order.
  final List<(double, UiKey)> _keys;

  /// Presses each key whose time [t] reached through [press].
  void tick(double t, bool Function(UiKey key) press) {
    while (_keys.isNotEmpty && t >= _keys.first.$1) {
      press(_keys.removeAt(0).$2);
    }
  }
}
