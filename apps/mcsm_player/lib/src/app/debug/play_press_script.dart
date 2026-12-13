// MCSM_PLAY_PRESS: the mouse, keys and pad of a window pressed at game
// times in play, for unattended checks of the pointer over the screens of
// play, such as the pause menu, and of the pad's prompts.
import 'dart:io';

import 'play_pad.dart';

/// One step of `MCSM_PLAY_PRESS`.
sealed class PlayPress {
  const PlayPress();
}

/// Moves the mouse to ([x], [y]) in reference pixels of the game's screen,
/// 1920 by 1080.
final class PlayMove extends PlayPress {
  const PlayMove(this.x, this.y);
  final double x, y;
}

/// Presses and releases the mouse's left button where it is.
final class PlayClick extends PlayPress {
  const PlayClick();
}

/// Presses the mouse's left button where it is and keeps it down. A move
/// while it is down drags.
final class PlayHold extends PlayPress {
  const PlayHold();
}

/// Releases the mouse's left button that [PlayHold] pressed.
final class PlayRelease extends PlayPress {
  const PlayRelease();
}

/// Presses and releases the key [name]: `escape`, `enter`, `up`, `down`,
/// `left` or `right`.
final class PlayKey extends PlayPress {
  const PlayKey(this.name);
  final String name;
}

/// Shows the glyphs of a pad while [pad], else those of the keys, as a
/// touch of that device does. The game does not receive it.
final class PlayDevice extends PlayPress {
  const PlayDevice({required this.pad});
  final bool pad;
}

/// Holds the input [input] of the pad of `MCSM_PLAY_PAD` for [seconds]:
/// a button by [PlayPad.buttonOf]'s names, a trigger, or a stick pushed to
/// ([x], [y]).
final class PlayPadPress extends PlayPress {
  const PlayPadPress(this.input, this.seconds, {this.x = 0, this.y = 0});
  final String input;
  final double seconds, x, y;
}

/// The steps of `MCSM_PLAY_PRESS` in the form
/// `10:key:escape,12:move:300:400,13:click`, a game time in seconds and a
/// step joined by commas.
final class PlayPressScript {
  PlayPressScript(this._steps);

  /// The script of the environment, or null without one.
  static PlayPressScript? fromEnvironment() {
    final spec = Platform.environment['MCSM_PLAY_PRESS'];
    if (spec == null || spec.isEmpty) return null;
    return parse(spec);
  }

  /// Reads [spec]. Throws a [FormatException] for a step it does not know.
  static PlayPressScript parse(String spec) => PlayPressScript([
    for (final part in spec.split(','))
      (double.parse(part.split(':').first), _step(part)),
  ]);

  static PlayPress _step(String part) {
    final p = part.split(':');
    return switch (p.skip(1).toList()) {
      ['move', final x, final y] => PlayMove(double.parse(x), double.parse(y)),
      ['click'] => const PlayClick(),
      ['hold'] => const PlayHold(),
      ['release'] => const PlayRelease(),
      ['key', final k] when _keys.contains(k) => PlayKey(k),
      ['device', 'pad'] => const PlayDevice(pad: true),
      ['device', 'keys'] => const PlayDevice(pad: false),
      ['pad', final b] => _pad(b, 0.12),
      ['pad', final b, final s] => _pad(b, double.parse(s)),
      ['pad', final st, final x, final y, final s]
          when st == 'lstick' || st == 'rstick' =>
        PlayPadPress(
          st,
          double.parse(s),
          x: double.parse(x),
          y: double.parse(y),
        ),
      _ => throw FormatException('MCSM_PLAY_PRESS: no step $part'),
    };
  }

  static PlayPadPress _pad(String input, double seconds) {
    if (!PlayPad.axes.contains(input)) PlayPad.buttonOf(input);
    return PlayPadPress(input, seconds);
  }

  static const _keys = {'escape', 'enter', 'up', 'down', 'left', 'right'};

  /// The steps still to press by their times, in order.
  final List<(double, PlayPress)> _steps;

  /// Presses each step whose time [t] reached through [press].
  void tick(double t, void Function(PlayPress step) press) {
    while (_steps.isNotEmpty && t >= _steps.first.$1) {
      press(_steps.removeAt(0).$2);
    }
  }
}
