@Tags(['slicedata'])
library;

import 'dart:io';

import 'package:mcsm_runtime/d1.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart' show Quaternion, Vector3;

import 'support/slice.dart';

void main() {
  final skip = SliceOverlays.playable(slicePath)
      ? false
      : 'no slice at $slicePath';

  test('D1: the treehouse opening to the first choice\'s timeout', () async {
    final rt = Runtime(SliceIndex(slicePath));
    final task = rt.scheduler.start(() => runD1(rt));
    // cs_treeHouse_7's walks and turns (targeted blocking): Jesse at chore t
    // 19.267, Olivia at 7.267.
    double? sevenAt;
    JointValue? jesse, olivia;
    while (!task.isDone && rt.time < 90) {
      await rt.tick(1 / 60);
      sevenAt ??= rt.log.lines
          .where(
            (l) =>
                l['type'] == 'chore_start' &&
                l['file'] == 'env_forestTreehouse_cs_treeHouse_7.chore',
          )
          .map((l) => l['t'] as double)
          .firstOrNull;
      if (sevenAt case final s?) {
        if (olivia == null && rt.time >= s + 7.267 + 1 / 60) {
          olivia = _copy(rt.states['Olivia']!.mover!);
        }
        if (jesse == null && rt.time >= s + 19.267 + 1 / 60) {
          jesse = _copy(rt.states['Jesse']!.mover!);
        }
      }
    }
    // The Background slot's idle plays at its base priority (Project.lua
    // -500), not -500 + slot.
    expect(
      rt.log.lines.firstWhere(
        (l) =>
            l['type'] == 'chore_start' &&
            l['file'] == 'bg_forestTreehouse_treeHouse_blocker.chore',
      )['priority'],
      -500,
    );
    expect(jesse!.translation.x, closeTo(1.5956, 0.05));
    expect(jesse.translation.z, closeTo(-0.8136, 0.05));
    // yaw 148.49° about +Y: q.y = sin(74.245°).
    expect(jesse.rotation.y.abs(), closeTo(0.9624, 0.01));
    expect(olivia!.translation.x, closeTo(4.4601, 0.05));
    expect(olivia.translation.z, closeTo(-3.6652, 0.05));
    expect(task.isDone, isTrue, reason: 'driver ran to the end');
    final log = rt.log.lines;
    File(
      '${Directory.systemTemp.path}/d1_events.jsonl',
    ).writeAsStringSync(rt.log.toJsonLines());
    double at(bool Function(Map<String, Object?> l) where) =>
        log.firstWhere(where)['t'] as double;
    const frame = 1 / 60;

    // The play frame shows chore t = 0 (one frame), plus one for the step.
    expect(
      at((l) => l['type'] == 'line_start' && l['id'] == 367345665),
      closeTo(10.53, 2 * frame + 1e-9),
    );
    expect(
      at(
        (l) =>
            l['type'] == 'camera' &&
            '${l['name']}'.toLowerCase() == 'cam_olivia_ots',
      ),
      closeTo(12.766, 2 * frame + 1e-9),
    );
    // Reuben's track keys false at 9.061 s and true at 15.98 s (past the end).
    // Before its first key a KeyframedValue<bool> holds that key's value
    // (see formats/telltale/chore-values.md, "`KeyframedValue<bool>`"), so
    // he is hidden from the chore's first frame and
    // stays hidden through it.
    expect(
      at(
        (l) =>
            l['type'] == 'visible' &&
            l['agent'] == 'Reuben' &&
            l['value'] == false,
      ),
      lessThanOrEqualTo(2 * frame + 1e-9),
    );
    expect(
      log.where(
        (l) =>
            l['type'] == 'visible' &&
            l['agent'] == 'Reuben' &&
            l['value'] == true &&
            (l['t'] as double) < 17.95,
      ),
      isEmpty,
    );
    // The Exchange plays the master cut: the
    // narrator line at 2.355 (on chore agent Olivia), never 367346012; the
    // original nested from 4.5 s.
    final narrator = log.firstWhere(
      (l) => l['type'] == 'line_start' && l['id'] == 367346032,
    );
    expect(narrator['t'] as double, closeTo(2.355, 2 * frame + 1e-9));
    expect(narrator['speaker'], 'NARRATOR');
    expect(
      log.where((l) => l['type'] == 'line_start' && l['id'] == 367346012),
      isEmpty,
    );
    expect(
      log.firstWhere(
        (l) =>
            l['type'] == 'chore_start' &&
            l['file'] == 'env_forestTreehouse_cs_treeHouse_1.chore',
      )['cut'],
      '(Post Ratings) env_forestTreehouse_cs_treeHouse_1.chore',
    );
    // Jesse's sword: the nested hold/swing chores' ChoreAgent::Attachment
    // puts it on his wrist_R from the Exchange's start and nothing detaches
    // it in D1.
    final attach = log.firstWhere(
      (l) => l['type'] == 'attach' && l['agent'] == 'obj_swordWooden',
    );
    expect(attach['to'], 'Jesse');
    expect(attach['node'], '35f49fbb806ff800');
    expect(attach['t'] as double, lessThanOrEqualTo(2 * frame + 1e-9));
    final sword = LocationInfo.parse(
      rt.properties('obj_swordWooden')['Scene: Location Info'],
    )!;
    expect((sword.agent, sword.node), ('Jesse', '35f49fbb806ff800'));
    // cs_treeHouse_7 shows the sword at 17.281 and hides it at 17.990
    // (priority 100000); Petra's prop clip (priority 300) keys it false from
    // 17.814 but loses on priority (bool mixing decides).
    final seven = at(
      (l) =>
          l['type'] == 'chore_start' &&
          l['file'] == 'env_forestTreehouse_cs_treeHouse_7.chore',
    );
    final swordHidden = log.where(
      (l) =>
          l['type'] == 'visible' &&
          l['agent'] == 'obj_swordWooden' &&
          l['value'] == false &&
          (l['t'] as double) > seven,
    );
    expect(swordHidden, isNotEmpty);
    expect(
      swordHidden.first['t'] as double,
      closeTo(seven + 17.990, 2 * frame + 1e-9),
    );
    // Characters' base layers: their Walk Animation - Idle / Idle Face chores
    // loop under everything at priority −1000 from scene open; Eyes at −598
    // (the WalkAnimator's eyes priority).
    List<Object?> startedAt(int priority) => [
      for (final l in log)
        if (l['type'] == 'chore_start' && l['priority'] == priority) l['file'],
    ];
    final base = startedAt(-1000);
    // A base-layer chore addressed to `default` drives its owner (the
    // clouds' fx_cloud_idle.chore).
    expect(rt.states.keys, contains('obj_cloudsForestStage'));
    expect(
      base,
      containsAll([
        'adv_everywhere_jesse.chore',
        'jesse_face_default.chore',
        'skM1_idle_olivia.chore',
      ]),
    );
    expect(
      startedAt(-598),
      containsAll(['jesse_eyes_default.chore', 'olivia_eyes_default.chore']),
    );
    // Animation-valued base layers (the animals' faces, the creepers'
    // idles) loop their clips on their owners.
    final clips = {
      for (final l in rt.engine.clipLayers)
        (l.agent, l.anm, l.controller.priority),
    };
    expect(
      clips,
      containsAll([
        ('Sheep01', 'sheep_face_default.anm', -1001),
        ('Chicken01', 'chicken_face_default.anm', -1001),
        ('Squid01', 'squid_face_default.anm', -1001),
        ('Creeper01', 'skM0_idle_creeperStandA.anm', -1000),
      ]),
    );
    expect([
      for (final l in log)
        if (l['type'] == 'warning' &&
            '${l['what']}'.contains(RegExp(r'Walk Animation|\.anm')))
          l['what'],
    ], isEmpty);
    final choices = log.firstWhere((l) => l['type'] == 'choices');
    expect(choices['t'] as double, greaterThanOrEqualTo(17.95));
    expect(choices['choices'] as List, hasLength(4));
    expect(((choices['choices'] as List).first as Map)['text'], 'Huh?');
    final timer = log.firstWhere((l) => l['type'] == 'timer');
    expect(timer['seconds'] as double, closeTo(7.0, 1e-6));
    double start(String c) =>
        at((l) => l['type'] == 'chore_start' && l['file'] == c);
    expect(
      start('env_forestTreehouse_cs_treeHouse_5.chore'),
      greaterThanOrEqualTo((timer['t'] as double) + 7.0 - frame),
    );
    final starts = [
      for (final l in log)
        if (l['type'] == 'chore_start') l['file'],
    ];
    expect(starts.last, 'env_forestTreehouse_cs_treeHouse_7.chore');
    // Non-additive clip movers are named and left unrouted (the BlockingValue
    // wrap is untraced); in D1 they lose to the blocking tracks anyway.
    final problems = rt.engine.problems.where(
      (p) => !p.startsWith('non-additive clip mover '),
    );
    expect(problems, isEmpty, reason: '$problems');
  }, skip: skip);

  test('D1 with the footage\'s pick (choice 1 "Chicken-sized zombies"): '
      'cs_treeHouse_2 after the current line, then slot 1 cleared, then '
      'cs_treeHouse_7', () async {
    final rt = Runtime(SliceIndex(slicePath));
    final task = rt.scheduler.start(
      () => runD1(rt, pick: const D1Pick(1, 19.0)),
    );
    while (!task.isDone && rt.time < 120) {
      await rt.tick(1 / 60);
    }
    expect(task.isDone, isTrue);
    final log = rt.log.lines;
    final pick = log.firstWhere((l) => l['type'] == 'choice');
    expect(pick['index'], 1);
    expect(pick['t'] as double, greaterThanOrEqualTo(19.0));
    final starts = [
      for (final l in log)
        if (l['type'] == 'chore_start') l['file'],
    ];
    expect(
      starts,
      containsAllInOrder([
        'env_forestTreehouse_cs_treeHouse_6.chore',
        'env_forestTreehouse_cs_treeHouse_2.chore',
        'env_forestTreehouse_cs_treeHouse_7.chore',
      ]),
    );
    expect(starts, isNot(contains('env_forestTreehouse_cs_treeHouse_5.chore')));
    // The picked chain starts once no line plays (ActivateChoice waits for
    // the current subtitle line).
    final two = log.firstWhere(
      (l) =>
          l['type'] == 'chore_start' &&
          l['file'] == 'env_forestTreehouse_cs_treeHouse_2.chore',
    );
    expect(two['t'] as double, greaterThanOrEqualTo(pick['t'] as double));
  }, skip: skip);
}

/// A state's mover is refilled in place each frame: the sample copied.
JointValue _copy(JointValue v) =>
    JointValue(Quaternion.copy(v.rotation), Vector3.copy(v.translation));
