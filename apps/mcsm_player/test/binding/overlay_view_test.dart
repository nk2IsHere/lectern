import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_game/mcsm_game.dart' show OverlayModel, OverlayText;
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
}
