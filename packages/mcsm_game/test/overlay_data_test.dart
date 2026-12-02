@Tags(['slicedata'])
library;

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart' show SliceOverlays;
import 'package:test/test.dart';

import 'support/slice.dart';

void main() {
  // The game as the slicer made it: the live folder's mods (ui.yml) left out.
  setUpAll(() => SliceOverlays.pointers = false);
  test(
    'the overlay at the first choices: four buttons, the timer; a subtitle at a line',
    () {
      final s = GameSession(slicePath, timeSeed: fixedTimeSeed)..boot();
      final log = s.runtime.log.lines;
      double? choicesAt, lineAt;
      OverlayModel? atChoices, atLine;
      while (s.clock < 40 && (atChoices == null || atLine == null)) {
        s.tick();
        choicesAt ??=
            log.where((l) => l['type'] == 'choices').firstOrNull?['t']
                as double?;
        lineAt ??=
            log.where((l) => l['type'] == 'line_start').firstOrNull?['t']
                as double?;
        if (lineAt != null && atLine == null && s.runtime.time > lineAt + 1) {
          atLine = s.overlay();
        }
        if (choicesAt != null &&
            atChoices == null &&
            s.runtime.time > choicesAt + 1) {
          atChoices = s.overlay();
        }
      }
      final buttons = [
        for (final t in atChoices!.texts)
          if (t.agent.startsWith('ui_dialog_mouse')) t,
      ];
      expect(buttons.map((t) => t.text), [
        'Huh?',
        'Chicken-sized zombies.',
        'Zombie-sized chickens.',
        '...',
      ]);
      for (final b in buttons) {
        final box = b.box!;
        expect(
          [box.left, box.top],
          everyElement(inInclusiveRange(0, 1)),
          reason: b.agent,
        );
        expect(
          [box.right, box.bottom],
          everyElement(inInclusiveRange(0, 1)),
          reason: b.agent,
        );
      }
      expect(
        buttons.map((b) => b.sy).toList(),
        orderedEquals([...buttons.map((b) => b.sy)]..sort()),
      );
      expect(atChoices.timer, inExclusiveRange(0, 1));
      expect(
        atLine!.texts
            .where((t) => t.agent == 'ui_subtitle_text')
            .map((t) => t.text),
        ['But when one story ends, another one begins.'],
      );
    },
    skip: sliceSkip,
  );
}
