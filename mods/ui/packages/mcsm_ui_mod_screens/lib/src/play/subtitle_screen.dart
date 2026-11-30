// The subtitles of both seasons in S2's look, drawn from the hidden
// ui_subtitle scene. The engine binds the line's text agent, reveals it as
// the line plays and colours it by the speaker. Subtitle.lua sizes it
// by the Subtitle Size pref. The screen draws the agent where the scene
// places it.
import 'package:flutter/widgets.dart';

import 'package:mcsm_ui/mcsm_ui.dart';
import 'bound_parts.dart';

/// The widget of the screen `subtitle`.
Widget subtitleScreen(UiScreenContext c) {
  final t = BoundAgent(c, 'ui_subtitle_text');
  if (!t.shown || t.text.isEmpty) return const SizedBox.shrink();
  return playStack(c, [
    // S2's subtitle is GameplayBodySmall with a shadow of 0.8 alpha two
    // pixels down [LOCAL Ep201 ui_subtitle_text].
    boundText(t, maxLines: 2, reveal: true),
  ]);
}
