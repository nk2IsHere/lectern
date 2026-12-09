@Tags(['slicedata'])
library;

import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:test/test.dart';

/// The patient autopilot answers a QTE prompt at the end of its window, as
/// QuickTimeEvent.lua's own table of the chore's prompt keys times it
/// (`agent.promptKeys` on `agent.actionController`): a success jumps the
/// cutscene on to its marker, so an early answer cuts the lead-in short.
/// Beacon Town Outskirts' return shows its first arrow 51 s in (the gauntlet
/// pulling Jesse's arm), in a window of about 2 s.
void main() {
  final slice =
      Platform.environment['MCSM_S2_EP201_SLICE'] ??
      convertedSlice('ep201_male', season: 's2');
  final skip =
      (overlayGameFile(slice, 'scenes/adv_beaconTownOutskirts.fscene') != null)
      ? false
      : 'no Ep201 slice with Beacon Town Outskirts at $slice';

  /// The first arrow's show and success times with [pilot]'s kind.
  (double, double) firstArrow({required bool patient}) {
    final g = GameSession(slice, log: (_) {}, timeSeed: fixedTimeSeed)
      ..bootDebugEntry(
        'Minecraft201',
        'BeaconTownOutskirts',
        "LogicSet('bEnteredRivalTownTreasureRoom', true)",
      );
    final pilot = Autopilot(g, patient: patient);
    double? at(String chore) {
      for (final l in g.runtime.log.lines) {
        if (l['type'] == 'chore_start' && l['file'] == chore) {
          return (l['t']! as num).toDouble();
        }
      }
      return null;
    }

    while (g.runtime.time < 70 &&
        at('ui_quicktimeEvent_arrowSucceed.chore') == null) {
      pilot.beforeTick();
      g.tick(1 / 30);
    }
    expect(at('ui_quicktimeEvent_arrowFail.chore'), isNull);
    return (
      at('ui_quicktimeEvent_arrowShow.chore')!,
      at('ui_quicktimeEvent_arrowSucceed.chore')!,
    );
  }

  test('a prompt is answered near its window\'s end, and in time', () {
    final (shown, answered) = firstArrow(patient: true);
    expect(answered - shown, greaterThan(1));
  }, skip: skip);

  test('the quick autopilot answers at once', () {
    final (shown, answered) = firstArrow(patient: false);
    expect(answered - shown, lessThan(0.3));
  }, skip: skip);
}
