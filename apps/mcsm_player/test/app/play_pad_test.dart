import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_player/src/app/debug/play_pad.dart';
import 'package:mcsm_player/src/app/debug/play_press_script.dart';
import 'package:mcsm_player/src/app/platform/active_input.dart';
import 'package:prismarine_pad/prismarine_pad.dart';

void main() {
  test('the pads by maker carry their USB vendors', () {
    expect(padVendor(PlayPad.deviceOf('playstation').uuid), 0x054c);
    expect(padVendor(PlayPad.deviceOf('xbox').uuid), 0x045e);
    expect(padVendor(PlayPad.deviceOf('nintendo').uuid), 0x057e);
    final own = PlayPad.deviceOf('030000004c050000e60c000000000000:My Pad');
    expect((own.name, padVendor(own.uuid)), ('My Pad', 0x054c));
    expect(() => PlayPad.deviceOf('dualsense'), throwsFormatException);
  });

  test('a press holds a button for its time', () async {
    final p = PlayPad(PlayPad.deviceOf('playstation'))..press('a', 0.05);
    final r = p.read();
    expect((r.connected, r.xbox, r.pressed(PadButton.a)), (true, false, true));
    expect(p.devices(), [p.device]);
    p.press('lt', 0.05);
    p.press('rstick', 0.05, x: 1, y: -0.5);
    expect((p.read().leftTrigger, p.read().rightStick), (1.0, (1.0, -0.5)));
    await Future<void>.delayed(const Duration(milliseconds: 120));
    expect((p.read().buttons, p.read().leftTrigger), (0, 0.0));
  });

  test('the press script reads the pad steps', () {
    final s = PlayPressScript.parse(
      '1:pad:start,2:pad:lt:0.5,3:pad:lstick:0.5:-1:2',
    );
    final steps = <PlayPress>[];
    s.tick(10, steps.add);
    expect(
      [
        for (final p in steps.cast<PlayPadPress>())
          (p.input, p.seconds, p.x, p.y),
      ],
      [
        ('start', 0.12, 0.0, 0.0),
        ('lt', 0.5, 0.0, 0.0),
        ('lstick', 2.0, 0.5, -1.0),
      ],
    );
    expect(() => PlayPressScript.parse('1:pad:select'), throwsFormatException);
  });
}
