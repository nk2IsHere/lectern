@Tags(['gamedata'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:test/test.dart';

/// The Ep101 episode slice: `$MCSM_EP101_SLICE`, else under MCSM_DATA.
final episodePath =
    Platform.environment['MCSM_EP101_SLICE'] ??
    mcsmPath('converted/s1/slices/ep101');

Map<String, Object?> _json(String rel) =>
    jsonDecode(File('$episodePath/$rel').readAsStringSync())
        as Map<String, Object?>;

void main() {
  final skip = File('$episodePath/audit.json').existsSync()
      ? false
      : 'no audited episode slice at $episodePath';

  // CombatZombieAI.lua's ZombieHit/ZombieDeath play their chores on the
  // zombie the props name them on (prop callbacks, reslice 6).
  test('the zombies have their combat clips', () {
    for (final skl in ['skM1_zombie', 'skM1_zombiePigman']) {
      for (final anm in [
        'skM1_action_jesseHitReactNoMover',
        'skM0_action_creeperDies',
      ]) {
        expect(
          File('$episodePath/animations/$skl/$anm.glb').existsSync(),
          isTrue,
          reason: '$anm for $skl',
        );
      }
    }
    final unresolved = (_json('manifest.json')['unresolved'] as List)
        .cast<Map>()
        .where(
          (u) =>
              u['ref'] == 'default' &&
              const [
                'skM1_action_zombieHitReactNoMover',
                'skM1_action_zombieDies',
                'skm0_action_creeperDies',
              ].any((c) => '${u['from']}'.contains(c)),
        );
    expect(unresolved, isEmpty);
  }, skip: skip);

  // The clip census (audit.json): only these known gaps. A new one means a
  // play the slicer can't bind (or a clip it lost): fix the rule or list it.
  test('the clip audit lists only the known gaps', () {
    final audit = _json('audit.json');
    final gaps = (audit['gaps'] as List).cast<Map>();
    // The Lua picks these agents at run time (no rule binds them yet).
    // handPointRight is the default track of skM1_action_building.chore,
    // which only BlockBuilding.lua's BlockBuilding_ExportToChore adds (to
    // the characters it is given). No script, dialog or the exe calls that
    // function (no caller in any Ep101-106 script view or flow, no string in
    // GameApp.exe): an authoring helper, so the chore never plays. Since
    // 0371bdff the slicer no longer guesses a rig for it (it went to
    // skM1_magnus); the characters' own chores bind the clip anyway.
    expect(
      {
        for (final g in gaps)
          if ('${g['reason']}'.contains('runtime-only'))
            '${g['animation']}@${g['agent']}',
      },
      {
        'skM1_minecraftGM_handPointRight.anm@default',
        'ui_action_arrowMoveForward.anm@default',
        'ui_cubeStat_barPercentage.anm@default',
      },
    );
    // 252 / 3 at reslice 6; the nested-chore walk (one agent per parent)
    // and 0371bdff left 232 / 4 (the 2026-10-20 reslice onward). The
    // 2026-10-27 reslice slices the Lua-named adv_keyArt101 (07900cbb), whose
    // scene holds cam_ui_keyArt101, so its driftSlow clip binds: 232 / 3.
    expect(audit['byReason'], {
      'agent not in its scene': 232,
      'agent runtime-only': 3,
    });
  }, skip: skip);
}
