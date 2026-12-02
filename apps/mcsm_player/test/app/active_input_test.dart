// The menus' glyphs follow the device the player touched last, by a pad's
// press or a stick past its threshold, by a key, a click or the mouse's
// travel.
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_player/src/app/platform/active_input.dart';
import 'package:mcsm_ui/mcsm_ui.dart';
import 'package:prismarine_pad/prismarine_pad.dart';

PadReading _stick(double x, {int buttons = 0}) =>
    PadReading(connected: true, buttons: buttons, leftStick: (x, 0));

void main() {
  final watch = ActiveInputWatch.shared;
  final pads = HostPads();

  setUp(() => UiActiveInput.use(pad: false));
  tearDown(() {
    watch.stop();
    UiActiveInput.use(pad: false);
  });

  testWidgets('a pad press or a stick past its threshold shows the pad, a '
      'key, a click or the mouse\'s travel the keys, and a stick that '
      'rests off centre does not take the glyphs back', (tester) async {
    watch.start();
    // A stick under the threshold is noise.
    watch.pad(_stick(0.4), pads);
    expect(UiActiveInput.pad, isFalse);
    watch.pad(_stick(0.6), pads);
    expect(UiActiveInput.pad, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyW);
    expect(UiActiveInput.pad, isFalse);
    // The stick stays past the threshold. It is the same push, and the
    // keys stay. It must rest under 0.3 to count again.
    watch.pad(_stick(0.6), pads);
    expect(UiActiveInput.pad, isFalse);
    watch.pad(_stick(0.35), pads);
    watch.pad(_stick(0.6), pads);
    expect(UiActiveInput.pad, isFalse);
    watch.pad(_stick(0.1), pads);
    watch.pad(_stick(0.6), pads);
    expect(UiActiveInput.pad, isTrue);

    // A small move of the mouse is not a hand on it, a longer one is.
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(100, 100));
    await mouse.moveBy(const Offset(10, 0));
    expect(UiActiveInput.pad, isTrue);
    await mouse.moveBy(const Offset(20, 0));
    expect(UiActiveInput.pad, isFalse);
    watch.pad(_stick(0), pads);
    watch.pad(_stick(0, buttons: 1), pads);
    expect(UiActiveInput.pad, isTrue);
    // A cursor put in place in one jump is not the mouse.
    await mouse.moveBy(const Offset(400, 0));
    expect(UiActiveInput.pad, isTrue);
    await mouse.down(const Offset(500, 100));
    await mouse.up();
    expect(UiActiveInput.pad, isFalse);
    await mouse.removePointer();
  });

  test('the vendor of a pad comes from its SDL GUID', () {
    // A DualSense over USB, an Xbox pad and a GUID of another form.
    expect(padVendor('030000004c050000e60c000000016800'), 0x054c);
    expect(padVendor('030000005e040000130b000011050000'), 0x045e);
    expect(padVendor('05000000736f6d65206e616d65000000'), 0);
  });
}
