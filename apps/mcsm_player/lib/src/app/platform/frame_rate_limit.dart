// The player's frame rate limit. The game steps on every n-th display frame
// (prismarine's FramePace). Auto lets the pace pick n from the steps' times.
// A limit fixes n as `--pace=<n>` does, by rate: on a 120 Hz display 60 is
// every second frame, on a 60 Hz display every frame.
import 'package:mcsm_ui/mcsm_ui.dart';

/// The option in the player's render options: `display` or a rate in Hz of
/// [frameRateLimits]. Without it the pace picks the rate (Auto).
const frameRateLimitKey = 'Player - Frame Rate Limit';

/// The limits after Auto in the order of the row's values. 0 is the
/// display's own rate.
const frameRateLimits = [0, 60, 30];

/// The limit of [prefs]: null for Auto, 0 for the display's rate, else Hz.
int? frameRateLimitOf(Map<String, String> prefs) =>
    switch (prefs[frameRateLimitKey]) {
      'display' => 0,
      final v? when frameRateLimits.contains(int.tryParse(v)) => int.parse(v),
      _ => null,
    };

/// The divisor of the limit [limit] on a display of [displayHz]: the whole
/// display frames per step nearest to the limit, 1 to 4. Null for Auto.
int? frameRateDivisor(int? limit, double displayHz) => switch (limit) {
  null => null,
  0 => 1,
  final hz => displayHz <= 0 ? 1 : (displayHz / hz).round().clamp(1, 4),
};

/// The player's frame rate limit over the player's options [o].
UiSettingChoice frameRateLimitRow(UiOptions o) {
  final limit = frameRateLimitOf(o.prefs);
  return UiSettingChoice(
    'frameRateLimit',
    'Frame Rate Limit',
    values: const ['Auto', 'Display Rate', '60', '30'],
    index: limit == null ? 0 : 1 + frameRateLimits.indexOf(limit),
    defaultIndex: 0,
    onChanged: (i) => o.setPref(frameRateLimitKey, switch (i) {
      0 => null,
      1 => 'display',
      _ => '${frameRateLimits[i - 1]}',
    }),
    description:
        'How often the game draws a new picture. Auto draws at the '
        'display\'s rate while the computer keeps up and at an even half, '
        'third or quarter of it when it does not. Display Rate always draws '
        'at the display\'s rate, 60 and 30 at the whole share of the '
        'display\'s rate nearest to them. The default is Auto.',
  );
}

/// Keeps the limit of the player's render options for the session in play,
/// which reads it every frame.
final class FrameRateLimitSetting extends UiSettingsExtension {
  /// The limit in effect, as [frameRateLimitOf] gives it.
  static int? limit;

  @override
  void optionsChanged(Map<String, String> prefs) =>
      limit = frameRateLimitOf(prefs);
}
