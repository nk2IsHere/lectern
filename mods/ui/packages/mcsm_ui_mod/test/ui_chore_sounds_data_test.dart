@Tags(['slicedata'])
library;

import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_ui_mod/mcsm_ui_mod.dart';
import 'package:test/test.dart';

/// S1's notification show chores take the sounds that S2's show chores of
/// the same names key on S2's notification emitter, and the banks that
/// hold those events and their buses.
void main() {
  final slice = convertedSlice('adv_forestTreehouse');
  final repo = mcsmRepo();
  final skip = seasonOverlayOf(slice, 's2') == null
      ? 'no S2 overlay beside $slice'
      : repo == null || !File('$repo/mods/ui/s1/ui_sounds.yml').existsSync()
      ? 'no mods/ui/s1/ui_sounds.yml in the repository'
      : !File('$slice/../ui.yml').existsSync()
      ? 'the game folder does not point to the UI mod'
      : false;

  test("S1's show chores play S2's notification and tutorial sounds", () {
    final c = UiChoreSounds.of(slice);
    const ui = 'event:/Common/100+201 Common/Com SFX/Telltale custom SFX/UI/';
    expect(
      [
        for (final s in c.sounds)
          (
            s.chore,
            s.event,
            s.volume.toStringAsFixed(3),
            s.at.toStringAsFixed(4),
          ),
      ],
      [
        (
          'ui_notification_choiceshow.chore',
          '${ui}UI_SFX_Notification',
          '0.850',
          '0.0064',
        ),
        (
          'ui_notification_tutorialshow.chore',
          '${ui}UI_SFX_Dialog_Tutorial',
          '0.800',
          '0.0001',
        ),
      ],
    );
    expect(c.banks, hasLength(2));
    for (final b in c.banks) {
      expect(diskGameFile('$b/events.json'), isNotNull, reason: b);
    }
    expect(const UiModExtension().audioBanks(slice), c.banks);
  }, skip: skip);

  test('an S2 slice has no chore sounds', () {
    expect(UiChoreSounds.of(convertedSlice('ep201_male')).sounds, isEmpty);
  }, skip: skip);
}
