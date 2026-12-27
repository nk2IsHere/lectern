import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_player/src/app/platform/input_map.dart';

void main() {
  test('Flutter keys map to Windows VKs', () {
    expect(vkOf(LogicalKeyboardKey.keyW), 0x57);
    expect(vkOf(LogicalKeyboardKey.digit2), 0x32);
    expect(vkOf(LogicalKeyboardKey.arrowLeft), 0x25);
    expect(vkOf(LogicalKeyboardKey.arrowDown), 0x28);
    expect(vkOf(LogicalKeyboardKey.enter), 0x0d);
    expect(vkOf(LogicalKeyboardKey.escape), 0x1b);
    expect(vkOf(LogicalKeyboardKey.space), 0x20);
    expect(vkOf(LogicalKeyboardKey.shiftLeft), 0x10);
    expect(vkOf(LogicalKeyboardKey.shiftRight), 0x10);
    expect(vkOf(LogicalKeyboardKey.tab), 0x09);
    expect(vkOf(LogicalKeyboardKey.f1), 0x70);
    expect(vkOf(LogicalKeyboardKey.f12), 0x7b);
    expect(vkOf(LogicalKeyboardKey.period), 0xbe);
    expect(vkOf(LogicalKeyboardKey.capsLock), isNull);
  });

  test('a point maps into the 16:9 render area, or nowhere in the bars', () {
    const area = Rect.fromLTWH(0, 60, 1280, 720);
    expect(renderAreaPoint(const Offset(640, 420), area), (0.5, 0.5));
    expect(renderAreaPoint(const Offset(640, 30), area), isNull);
  });

  test('a render-area point maps back into the view (a Lua cursor warp)', () {
    const area = Rect.fromLTWH(0, 60, 1280, 720);
    expect(viewPoint(0.5, 0.5, area), const Offset(640, 420));
    expect(viewPoint(0, 1, area), const Offset(0, 780));
  });

  test(
    'button changes become platform codes: left 0x1080, right 0x1081, middle 0x302',
    () {
      expect(
        buttonChanges(
          before: 0,
          after: kPrimaryButton,
        ).map((c) => (c.code, c.type)),
        [(0x1080, 0)],
      );
      expect(
        buttonChanges(
          before: kPrimaryButton | kSecondaryButton,
          after: 0,
        ).map((c) => (c.code, c.type)),
        [(0x1080, 1), (0x1081, 1)],
      );
      expect(
        buttonChanges(before: 0, after: kMiddleMouseButton).single.code,
        0x302,
      );
    },
  );

  test('the wheel posts End only: up 0x321, down 0x322', () {
    expect(wheelCode(-1), 0x321);
    expect(wheelCode(3), 0x322);
    expect(wheelCode(0), isNull);
  });

  test('a trackpad scroll posts one wheel code per notch of travel', () {
    final w = TrackpadWheel(step: 40);
    // Fingers moving down (content down) read as scrolling up.
    expect(w.update(25), isEmpty);
    expect(w.update(25), [0x321]);
    expect(w.update(-130), [0x322, 0x322, 0x322]);
    w.reset();
    expect(w.update(-39), isEmpty);
    expect(w.update(-1), [0x322]);
  });

  test('a stroke on a trackpad moves a list by few items with the fixes', () {
    final w = TrackpadWheel(further: TrackpadWheel.calm);
    int stroke(double travel) {
      w.reset();
      var n = 0;
      for (var i = 0; i < travel; i += 20) {
        n += w.update(-20).length;
      }
      return n;
    }

    expect(
      [
        for (final t in [20.0, 60.0, 240.0, 680.0]) stroke(t),
      ],
      [0, 1, 2, 5],
    );
    // The way back begins with a short step again.
    expect(w.update(60), [0x321]);
    expect(w.update(60), isEmpty);
  });

  test('the frame dt follows the exe: 0 above 5 s, at most 0.1', () {
    expect(frameDt(0.016), 0.016);
    expect(frameDt(0.5), 0.1);
    expect(frameDt(6), 0.0);
  });

  test(
    'the button state follows every event, inside the render area or not',
    () {
      final t = ButtonTracker();
      expect(t.update(kPrimaryButton).map((c) => (c.code, c.type)), [
        (0x1080, 0),
      ]);
      // Released over a bar: the change is still taken (not posted there).
      expect(t.update(0).map((c) => (c.code, c.type)), [(0x1080, 1)]);
      expect(t.update(kPrimaryButton).map((c) => (c.code, c.type)), [
        (0x1080, 0),
      ]);
    },
  );

  test(
    'mouse buttons as VKs for InputPCIsVKeyPressed: left 1, right 2, middle 4',
    () {
      expect(
        [vkOfButton(0x1080), vkOfButton(0x1081), vkOfButton(0x302)],
        [1, 2, 4],
      );
    },
  );

  test('Lua cursor warps move the OS pointer only while the game holds it: '
      'the window has focus and the F1 panel is closed', () {
    expect(warpsPointer(windowFocused: true, panelOpen: false), isTrue);
    expect(warpsPointer(windowFocused: true, panelOpen: true), isFalse);
    expect(warpsPointer(windowFocused: false, panelOpen: false), isFalse);
  });

  test('the game\'s cursor is the pointer\'s place while a screen shows the '
      'platform\'s pointer, or while it is visible and no warp moves the '
      'pointer', () {
    bool under(bool hidden, bool platform, bool warps) => cursorUnderPointer(
      hidden: hidden,
      platformPointer: platform,
      warps: warps,
    );
    expect(under(true, true, true), isTrue);
    expect(under(false, true, true), isTrue);
    expect(under(false, false, false), isTrue);
    expect(under(false, false, true), isFalse);
    expect(under(true, false, false), isFalse);
  });

  test('a hidden cursor keeps its place on re-entry only while the game '
      're-centres it and no screen shows the platform\'s pointer', () {
    bool keeps(bool hidden, bool recentred, bool platform) =>
        keepsCursorOnReentry(
          hidden: hidden,
          recentred: recentred,
          platformPointer: platform,
        );
    expect(keeps(true, true, false), isTrue);
    // A cutscene hides the cursor and leaves it alone.
    expect(keeps(true, false, false), isFalse);
    expect(keeps(true, true, true), isFalse);
    expect(keeps(false, true, false), isFalse);
  });
}
