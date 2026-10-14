import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_game/mcsm_game.dart'
    show CursorLook, OverlayModel, OverlayText;
import 'package:mcsm_player/src/binding/overlay_view.dart';

void main() {
  test(
    'a text with a box sits on its box in the viewport; without one, at its point',
    () {
      const vp = Rect.fromLTWH(0, 60, 1280, 720);
      final boxed = OverlayText(
        agent: 'b',
        scene: 'ui_dialog.scene',
        text: 'Huh?',
        sx: .5,
        sy: .75,
        box: (left: .25, top: .7, right: .75, bottom: .8),
      );
      expect(
        overlayTextRect(boxed, vp),
        const Rect.fromLTRB(320, 564, 960, 636),
      );
      final bare = OverlayText(
        agent: 's',
        scene: 'ui_subtitle.scene',
        text: 'x',
        sx: .5,
        sy: .5,
      );
      expect(overlayTextRect(bare, vp).center, const Offset(640, 420));
    },
  );

  test(
    'painting a model with texts, timer, fade and cursor draws without errors',
    () {
      final m = OverlayModel(
        [
          OverlayText(
            agent: 'b',
            scene: 'ui',
            text: 'Go',
            sx: .5,
            sy: .5,
            box: (left: .4, top: .45, right: .6, bottom: .55),
            selected: true,
          ),
        ],
        timer: .5,
        fade: const [0, 0, 0, .5],
        paused: true,
      );
      final rec = PictureRecorder();
      paintOverlay(
        Canvas(rec),
        const Rect.fromLTWH(0, 0, 1280, 720),
        m,
        cursor: (x: .5, y: .5),
      );
      expect(rec.endRecording(), isNotNull);
    },
  );

  test('a backing grows to cover wrapped text', () {
    const box = Rect.fromLTRB(100, 600, 1180, 640);
    const text = Rect.fromLTRB(300, 580, 980, 660);
    final b = overlayBacking(box, text, 1);
    expect(b.top, 574);
    expect(b.bottom, 666);
    expect((b.left, b.right), (100, 1180));
  });

  test(
    'a box-less text anchors its left, centre or right edge on the agent',
    () {
      OverlayText at(int align) => OverlayText(
        agent: 'n',
        scene: 'ui_notification.scene',
        text: 'x',
        sx: .1,
        sy: .5,
        align: align,
      );
      const vp = Rect.fromLTWH(0, 0, 1000, 500);
      const size = Size(200, 20);
      expect(overlayTextOrigin(at(1), vp, size), const Offset(100, 240));
      expect(overlayTextOrigin(at(2), vp, size), const Offset(0, 240));
      expect(overlayTextOrigin(at(3), vp, size), const Offset(-100, 240));
    },
  );

  // REPORT-ui-traces (d): a Size² quad in window (device) pixels, top-left
  // at (mouse x + Offset X, mouse y − Offset Y); not scaled by the viewport.
  test('the cursor quad: device pixels, offset from the mouse', () {
    const look = CursorLook(
      texture: 'ui_cursor_default',
      size: 32,
      offsetX: -16,
      offsetY: 16,
      color: [1, 1, 1, 1],
    );
    const vp = Rect.fromLTWH(0, 60, 1280, 720);
    expect(
      cursorRect(vp, (x: .5, y: .5), look, 1),
      const Rect.fromLTWH(640 - 16, 420 - 16, 32, 32),
    );
    expect(
      cursorRect(vp, (x: .5, y: .5), look, 2),
      const Rect.fromLTWH(640 - 8, 420 - 8, 16, 16),
    );
  });
}
