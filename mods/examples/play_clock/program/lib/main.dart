// A mod whose program draws a screen over the game: a clock with a hand for the
// seconds and the minutes as a text. Its init.lua opens the screen.
import 'dart:math' as math;

import 'package:lectern_mod/lectern_mod.dart';

void main(List<String> arguments, Object? start) =>
    runMod(start, player: PlayClock.new);

final class PlayClock extends Player {
  static const _screen = 'clock';

  @override
  List<String> get screens => const [_screen];

  /// The face of the clock in blocks, a shape that stays from frame to frame.
  static final _face = _blocks(9);
  static final _edge = Shape.without(_blocks(11), _face);

  static Shape _blocks(int size) {
    const block = 8.0;
    final shape = Shape(), half = size / 2;
    for (var y = 0; y < size; y++) {
      final across = (y - half + 0.5) / half;
      final wide = (math.sqrt(1 - across * across) * half).round();
      shape.rect(
        -wide * block,
        (y - half) * block,
        wide * block,
        (y + 1 - half) * block,
      );
    }
    return shape;
  }

  /// The text of the minutes. It is made again once a minute.
  String _text = '';
  int _minute = -1;

  @override
  void drawScreen(String name, ScreenValues values, Drawing to) {
    // The hand moves although no value changes.
    to.again();
    if (to.time.isNaN) return;
    final minute = to.time ~/ 60;
    if (minute != _minute) {
      _minute = minute;
      _text = '${values.text('clock', 'title') ?? 'Time'} $minute min';
    }
    const middle = 90.0;
    final x = to.width - middle;
    to
      ..push()
      ..shift(x, middle)
      ..colour(0xFF202020)
      ..shape(_edge)
      ..colour(0xE0F0E6D0)
      ..shape(_face)
      ..turn(to.time % 60 / 60 * 2 * math.pi)
      ..colour(0xFFB02020)
      ..line(0, 6, 0, -30, 4)
      ..pop()
      ..colour(0xFFFFFFFF)
      ..text(_text, x, 145, ax: 0.5, font: 'GameplayBodySmall', shadow: 3);
  }
}
