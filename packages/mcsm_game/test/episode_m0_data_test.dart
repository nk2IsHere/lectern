@Tags(['slicedata'])
library;

import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:test/test.dart';
import 'package:mcsm_paths/mcsm_paths.dart';

/// The Ep101 episode slice (`mcsm slice s1 --episode=Minecraft101`):
/// `$MCSM_EP101_SLICE`, or its place on the drive.
final episodePath =
    Platform.environment['MCSM_EP101_SLICE'] ??
    mcsmPath('converted/s1/slices/ep101');

/// Episode M0a acceptance (docs/superpowers/plans/2026-10-13-episode-m0a-
/// data-identity.md Task 8): from the treehouse seed, the golden route, the
/// ForestStage route (signpost 5 by the reticle) and the autopilot play on
/// through ForestStage to SceneOpen(adv_wilderness), on unpatched data,
/// with each scene reading its own agents.
void main() {
  // The episode's golden route (scene-relative steps): the treehouse's,
  // then signpost 5 by the reticle in ForestStage.
  final route = File(
    '${Directory.current.path}/../../apps/mcsm_player/tool/routes/ep101.json',
  );

  test(
    'a new game: TheEnd → treehouse → ForestStage → SceneOpen(adv_wilderness), '
    'each scene with its own data',
    () {
      final log = <String>[];
      final s = GameSession(episodePath, log: log.add, timeSeed: fixedTimeSeed)
        ..bootEpisode('Minecraft101')
        ..controls.focused = true;
      final script = InputScriptRunner(
        s,
        InputScript.parse(route.readAsStringSync()),
      );
      final pilot = Autopilot(s);
      bool? headDragonVisible;
      Object? skyFill;
      // The episode slice holds adv_wilderness, so the game opens it and
      // plays on: M0 ends at that SceneOpen.
      bool wilderness() => s.scenes.scene('adv_wilderness')?.active ?? false;
      while (!wilderness() && s.runtime.time < 1100) {
        script.beforeTick();
        pilot.beforeTick();
        s.tick(1 / 30);
        final stage = s.scenes.scene('adv_forestStage');
        if (stage == null || !stage.active) continue;
        // ForestStage's own scene keys, read once it is open.
        if (headDragonVisible == null) {
          final head = s.scenes.findAgent('obj_headDragon');
          headDragonVisible = head == null ? null : !head.hidden;
          skyFill = s
              .agentProps('light_char_skyFill')
              .get(symbolOfLua('Light Intensity'))
              ?.value;
        }
      }
      expect(wilderness(), isTrue);
      expect(s.sliceEnded, isNull);
      final opened = [
        for (final l in s.runtime.log.lines)
          if (l['type'] == 'scene_open' && '${l['scene']}'.startsWith('adv_'))
            l['scene'],
      ];
      expect(opened, [
        'adv_theEnd.scene',
        'adv_forestTreehouse.scene',
        'adv_forestStage.scene',
        'adv_wilderness.scene',
      ]);
      // ForestStage asks for Wilderness ahead of its open (R5; the
      // treehouse preloads no next scene).
      expect(s.preloadRequests, contains('adv_wilderness.scene'));
      final unbound = [
        for (final MapEntry(:key, :value) in s.lua.api.coverage().entries)
          if (!value.$2 && value.$1 > 0) key,
      ];
      expect(unbound, isEmpty);
      expect(log.where((l) => l.contains('not implemented')), isEmpty);
      expect(
        log.where((l) => l.toLowerCase().contains('unsupported')),
        isEmpty,
      );
      // No chore failed to load (a chore load error reaches the log as a
      // ScriptError naming the chore file).
      expect(
        log.where((l) => l.startsWith('ScriptError') && l.contains('.chore')),
        isEmpty,
      );
      // The chore engine's data problems: only these known ones.
      // - the UI clips: open since SP4;
      // - the crowd idles the Lua remaps onto agents at run time (the
      //   announcer, generic fans), which the slicer can't bind:
      //   ForestStage polish (REPORT-episode).
      final known = {
        'no clip jesse_face_moodHappyA.anm for skM1_genericMale',
        for (final c in [
          'jesse_face_moodSarcasticA',
          'jesse_face_moodSternA',
          'jesse_face_moodSurpriseA',
          'skM1_idle_jesseSitA',
          'skM1_idle_minecraftGMHandsOnHips',
          'skM1_idle_minecraftGMHandsUp',
          'skM1_idle_minecraftGMLeftHandHip',
          'skM1_idle_minecraftGMRHandUp',
        ])
          'no clip $c.anm for skM1_announcerB',
        // The crowd idle managers' mood chores on the generic fans (idles
        // of non-character agents with a WalkAnimator play since 0x6e0bd0
        // was followed).
        for (final c in [
          'jesse_face_moodConfusedA',
          'jesse_face_moodSternA',
          'jesse_face_moodSarcasticA',
          'jesse_face_moodSadA',
        ])
          'no clip $c.anm for skM1_genericMale',
        for (final c in [
          'jesse_face_moodSurpriseA',
          'jesse_face_moodSadA',
          'ivor_face_moodNormalA',
        ]) ...[
          'no clip $c.anm for skM1_genericMale',
          'no clip $c.anm for skM1_genericFemale',
        ],
        'no clip skM1_minecraftGM_handPointRight.anm for skM1_olivia',
        'no clip ui_action_arrowMoveForward.anm for ui_action_arrowCurved',
        'no clip ui_inventory_backgroundScale.anm for ui_inventory_background',
        'no clip ui_notification_backgroundWidth.anm for '
            'ui_notification_background',
        'no lipsync 367345745 for skM5_reuben',
        // ForestStage's crowd chores aim Maya's, Aiden's and Gill's look-ats
        // at Lydia, whom the scene doesn't have: the axes hold (0x8299b0),
        // as in the exe.
        for (final a in ['Maya', 'Aiden', 'Gill'])
          'look-at target Lydia of $a not found: its axes hold',
      };
      expect(s.runtime.engine.problems.difference(known), isEmpty);
      // R7: every ForestStage base layer drives its owner (the fair NPCs'
      // faces and eyes, Fanboy and Fangirl: 46 warnings before).
      final fsOpen =
          s.runtime.log.lines.firstWhere(
                (l) =>
                    l['type'] == 'scene_open' &&
                    l['scene'] == 'adv_forestStage.scene',
              )['t']!
              as double;
      expect(
        [
          for (final l in s.runtime.log.lines)
            if (l['type'] == 'warning' &&
                (l['t']! as double) >= fsOpen &&
                '${l['what']}'.contains('drives no agent'))
              l['what'],
        ],
        [
          // S1's own data: the fire shear's obj_burningTreeFire* agents are
          // in no scene, so the exe's idle drives nothing either.
          'group_burningTree: Walk Animation - Idle '
              'adv_wilderness_burningTree_fireShear.chore drives no agent',
        ],
      );
      expect(headDragonVisible, isTrue);
      expect(skyFill, closeTo(0.70, 1e-6));
    },
    timeout: const Timeout(Duration(minutes: 20)),
    skip: File('$episodePath/manifest.json').existsSync()
        ? false
        : 'no episode slice at $episodePath',
  );

  // Episode M0 R8: the shipped start — a new game runs TheEnd (the 114 s
  // cs_orderOfTheStone exchange over ui_fryingPan), whose exit opens the
  // treehouse.
  test(
    'a new game plays the prologue (adv_theEnd) into the treehouse',
    () {
      final log = <String>[];
      final s = GameSession(episodePath, log: log.add, timeSeed: fixedTimeSeed)
        ..bootEpisode('Minecraft101')
        ..controls.focused = true;
      final pilot = Autopilot(s);
      bool treehouse() =>
          s.scenes.scene('adv_forestTreehouse')?.active ?? false;
      while (!treehouse() && s.runtime.time < 200) {
        pilot.beforeTick();
        s.tick(1 / 30);
      }
      expect(treehouse(), isTrue);
      final opened = [
        for (final l in s.runtime.log.lines)
          if (l['type'] == 'scene_open') l['scene'],
      ];
      expect(opened.first, 'adv_theEnd.scene');
      expect(opened, contains('ui_fryingPan.scene'));
      expect(s.runtime.time, closeTo(114.4, 1));
      expect([
        for (final MapEntry(:key, :value) in s.lua.api.coverage().entries)
          if (!value.$2 && value.$1 > 0) key,
      ], isEmpty);
      expect(log.where((l) => l.contains('not implemented')), isEmpty);
    },
    timeout: const Timeout(Duration(minutes: 10)),
    skip: File('$episodePath/manifest.json').existsSync()
        ? false
        : 'no episode slice at $episodePath',
  );
}
