// The subtitles of both seasons in S2's look, drawn from the hidden
// ui_subtitle scene. The engine binds the line's text agent, reveals it as
// the line plays and colours it by the speaker. Subtitle.lua sizes it
// by the Subtitle Size pref. The screen draws the agent where the scene
// places it.
import 'package:flutter/widgets.dart';

import 'package:mcsm_ui/mcsm_ui.dart';
import 'bound_parts.dart';

/// The widget of the screen `subtitle`. The widget of the last build stays
/// while the line's reveal shows as many characters and its other values
/// hold.
Widget subtitleScreen(UiScreenContext c) {
  final t = BoundAgent(c, 'ui_subtitle_text');
  if (!t.shown || t.text.isEmpty) return const SizedBox.shrink();
  final shown = revealedLength(t);
  final values = c.screen.items[t.name]!.values;
  final built = _built[c.screen] ??= _SubtitleBuilt(); // alloc: first build
  if (built.holds(c, shown, values)) return built.widget!;
  final w = playStack(c, [
    // S2's subtitle is GameplayBodySmall with a shadow of 0.8 alpha two
    // pixels down [LOCAL Ep201 ui_subtitle_text].
    boundText(t, maxLines: 2, reveal: true),
  ]);
  built.keep(c, shown, values, w);
  return w;
}

/// The widget that [subtitleScreen] built last for a screen of the replica,
/// with the inputs of that build.
final class _SubtitleBuilt {
  Widget? widget;
  int shown = -1;
  Rect screen = Rect.zero;
  String? season;
  Object? post, clock;

  /// The line's values at the build, its reveal left out.
  final values = <String, Object?>{};

  bool holds(UiScreenContext c, int shown, Map<String, Object?> now) {
    if (widget == null ||
        shown != this.shown ||
        c.units.screen != screen ||
        c.season != season ||
        !identical(c.post, post) ||
        !identical(c.clock, clock) ||
        now.length != values.length + (now.containsKey('reveal') ? 1 : 0)) {
      return false;
    }
    for (final MapEntry(:key, :value) in now.entries) {
      if (key == 'reveal') continue;
      final had = values[key];
      if (had != value || (had == null && !values.containsKey(key))) {
        return false;
      }
    }
    return true;
  }

  void keep(UiScreenContext c, int shown, Map<String, Object?> now, Widget w) {
    widget = w;
    this.shown = shown;
    screen = c.units.screen;
    season = c.season;
    post = c.post;
    clock = c.clock;
    values.clear();
    for (final MapEntry(:key, :value) in now.entries) {
      if (key != 'reveal') values[key] = value;
    }
  }
}

final _built = Expando<_SubtitleBuilt>('subtitle build');
