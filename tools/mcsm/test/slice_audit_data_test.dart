@Tags(['gamedata'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:test/test.dart';

/// The Ep101 episode slice: `$MCSM_EP101_SLICE`, else under MCSM_DATA.
final episodePath =
    Platform.environment['MCSM_EP101_SLICE'] ??
    convertedSlice('ep101', season: 's1');

Map<String, Object?> _json(String rel) =>
    jsonDecode(File('$episodePath/$rel').readAsStringSync())
        as Map<String, Object?>;

void main() {
  final skip = sliceRecord(episodePath, 'audit') != null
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
          File(sliceFile(episodePath, 'animations/$skl/$anm.glb')).existsSync(),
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
    final audit = sliceRecord(episodePath, 'audit')! as Map;
    final gaps = (audit['gaps'] as List).cast<Map>();
    // The Lua picks these agents at run time (no rule binds them yet).
    // handPointRight is the default track of skM1_action_building.chore,
    // which only BlockBuilding.lua's BlockBuilding_ExportToChore adds (to
    // the characters it is given). No script, dialog or the exe calls that
    // function (no caller in any Ep101-106 script view or flow, no string in
    // GameApp.exe): an authoring helper, so the chore never plays. The
    // slicer guesses no rig for it; the characters' own chores bind the clip
    // anyway.
    final runtimeOnly = [
      for (final g in gaps)
        if ('${g['reason']}'.contains('runtime-only')) g,
    ];
    expect(
      {for (final g in runtimeOnly) '${g['animation']}@${g['agent']}'},
      containsAll({
        'skM1_minecraftGM_handPointRight.anm@default',
        'ui_action_arrowMoveForward.anm@default',
        'ui_cubeStat_barPercentage.anm@default',
      }),
    );
    // Every other runtime-only gap is a play on an agent that no scene file
    // holds and the game makes while it runs: the dialogs' lip-sync
    // speakers (Mike, Jerry), the spawned Endermen and the Lua's props.
    // The slicer names such an agent runtime-only where it once said "not
    // in its scene"; the gaps themselves are the same 235.
    expect(
      {for (final g in runtimeOnly) '${g['agent']}'},
      {
        '',
        'Default',
        'default',
        'Enderman',
        'Enderman01_episode4',
        'Enderman02_episode4',
        'Enderman03_episode4',
        'Jerry',
        'Mike',
        'MinecraftGM',
        'obj_bookEnchanting',
        'obj_switchRedstone',
        'obj_swordA',
        'obj_swordA_minecraftgm',
        'obj_tableEnchantingA',
        'obj_wingsDragon_reubenSpine1',
      },
    );
    // The Lua-named adv_keyArt101's scene holds cam_ui_keyArt101, so its
    // driftSlow clip binds.
    expect(audit['byReason'], {
      'agent not in its scene': 148,
      'agent runtime-only': 87,
    });
  }, skip: skip);
}
