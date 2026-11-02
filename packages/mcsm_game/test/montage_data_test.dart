@Tags(['slicedata'])
library;

import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:test/test.dart';

import 'support/slice.dart';

/// research/2026-10-13/REPORT-sp4f-montage.md: the montage played with input
/// (the autopilot mashes, finishes and answers the QTEs) to the slice's end.
void main() {
  final route = File(
    '${Directory.current.path}/../../apps/mcsm_player/tool/routes/adv_forestTreehouse.json',
  );

  test('the montage with input: struggles end early, the finishing move '
      'plays cs_punchIt, the marker QTE jumps, and the slice ends at '
      'SceneOpen(adv_forestStage)', () {
    final s = GameSession(slicePath, log: (_) {}, timeSeed: fixedTimeSeed)
      ..boot()
      ..controls.focused = true;
    final script = InputScriptRunner(
      s,
      InputScript.parse(route.readAsStringSync()),
    );
    final pilot = Autopilot(s);
    double? started(String chore) => s.runtime.log.lines
        .where(
          (l) => l['type'] == 'chore_start' && '${l['file']}'.contains(chore),
        )
        .map((l) => (l['t'] as num).toDouble())
        .firstOrNull;
    // The overlay's prompts along the way (REPORT-sp4f-montage Q4).
    final labels = <String>{};
    var progress = 0.0, emphasis = false;
    // Jesse's WalkAnimator idles during the beats (the push-ups pose him
    // through `Walk Animation - Idle`: REPORT-montage-bugs bug 2).
    final idles = <String>{};
    while (s.sliceEnded == null && s.runtime.time < 640) {
      script.beforeTick();
      pilot.beforeTick();
      s.tick(1 / 30);
      final jesse = s.scenes.findAgent('Jesse');
      if (jesse?.baseLayers['Walk Animation - Idle'] case final h?) {
        idles.add(h.file);
      }
      if (s.runtime.time > 360) {
        for (final p in overlayOf(s).prompts) {
          labels.add(p.label);
          // In-world icons draw their own key mesh: no host cap.
          expect(
            p.inWorld,
            p.agent.toLowerCase().startsWith('ui_actioninworld_'),
          );
          if ((p.progress ?? 0) > progress) progress = p.progress!;
          emphasis = emphasis || p.emphasis;
        }
      }
    }
    // Q to mash with its fill, E for the finishing move, the push-up and
    // sit-up arrows, and the one-handed push-ups' Q/E.
    expect(labels, containsAll(['Q', 'E', '↓', '↑']));
    expect(progress, greaterThan(0.5));
    expect(emphasis, isTrue);
    // Collectathon 1 (60 s timeout at 382.5) ends well before 442.6.
    expect(started('timer_jesseStrugglesWithSquid')!, lessThan(400));
    expect(started('cs_punchIt_2'), isNotNull);
    expect(s.sliceEnded, 'adv_forestStage.scene');
    // About 433 s (with no input: 620 s).
    expect(s.runtime.time, lessThan(450));
    expect(pilot.mashes, greaterThan(40));
    expect(pilot.qtePresses, greaterThan(10));
    // Push-ups, one-handed push-ups (Q/E alternating) and sit-ups succeed.
    for (final action in [
      'action_pushUp_1',
      'action_alternatingOneHandedPushUpLeft_1',
      'action_sitUp_1',
    ]) {
      expect(started(action), isNotNull, reason: action);
    }
    expect(pilot.finishes, greaterThan(0));
    expect(
      idles,
      containsAll([
        'skM1_idle_jesseReubenOneArmPushUpRightReady.chore',
        'skM1_idle_jesseReubenOneArmPushUpLeftReady.chore',
      ]),
    );
  }, skip: sliceSkip);
}
