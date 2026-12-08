import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_player/src/app/debug/play_press_script.dart';

void main() {
  test('MCSM_PLAY_PRESS reads its steps and presses each at its time', () {
    final script = PlayPressScript.parse(
      '5:key:escape,6:device:pad,6.5:move:300:400,7:click,8:device:keys,'
      '9:hold,9.5:move:600:400,10:release',
    );
    final pressed = <PlayPress>[];
    script.tick(6, pressed.add);
    expect(pressed, hasLength(2));
    expect((pressed[0] as PlayKey).name, 'escape');
    expect((pressed[1] as PlayDevice).pad, isTrue);
    script.tick(10, pressed.add);
    expect(pressed[2], isA<PlayMove>());
    expect(pressed[3], isA<PlayClick>());
    expect((pressed[4] as PlayDevice).pad, isFalse);
    // A move between hold and release is a drag.
    expect(pressed.skip(5).map((p) => p.runtimeType), [
      PlayHold,
      PlayMove,
      PlayRelease,
    ]);
    expect(
      () => PlayPressScript.parse('1:device:wheel'),
      throwsFormatException,
    );
  });
}
