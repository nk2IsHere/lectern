import '../runtime.dart';

/// The first choice of `cs_treeHouse` (REPORT-scenario "Opening node chain"):
/// index, landb line, the node it leads to. Choice 3 is the default, shown as
/// "...".
const d1Choices = [
  (0, 367345863, 'cs_treeHouse_4'),
  (1, 367345860, 'cs_treeHouse_2'),
  (2, 367345862, 'cs_treeHouse_3'),
  (3, null, 'cs_treeHouse_5'),
];

/// Exchange chores play at the dialog priority 9900.
const exchangePriority = 9900;

String _chore(String node) => 'env_forestTreehouse_$node.chore';

/// Plays the D1 target: scene open → slot-1 blocker → `cs_treeHouse_1` →
/// choices + the idle exchange `cs_treeHouse_6` with its timer → on timeout the
/// default choice (wait for the current line, stop the idle exchange,
/// `cs_treeHouse_5`, clear slot 1, `cs_treeHouse_7`). Run it as a scheduler
/// task: `rt.scheduler.start(() => runD1(rt))`.
Future<void> runD1(Runtime rt) async {
  final s = rt.scheduler;
  rt.scene.hidden = true;
  rt.log.add(rt.time, 'scene_open', {'scene': rt.scene.sceneAgent});
  rt.idle.set(1, 'bg_forestTreehouse_treeHouse_blocker.chore');
  rt.scene.hidden = false;
  rt.log.add(rt.time, 'scene_show');

  await rt.playChore(_chore('cs_treeHouse_1'), priority: exchangePriority).done;

  rt.log.add(rt.time, 'choices', {
    'choices': [
      for (final (i, id, next) in d1Choices)
        {
          'index': i,
          'lineId': id,
          'text': id == null ? '...' : rt.slice.lineById(id)?.text,
          'next': next,
          if (id == null) 'default': true,
        },
    ],
  });
  // The chain continues past the Choices node: the 'Idle' exchange, whose
  // remaining length is the choice timer (Dialog_OnChoicesAvailable).
  final idle = rt.playChore(
    _chore('cs_treeHouse_6'),
    priority: exchangePriority,
  );
  final timer = idle.length - idle.time;
  rt.log.add(rt.time, 'timer', {'seconds': timer});
  await s.wait(timer);

  // Dialog_ActivateDefaultChoice: the default choice waits for the current
  // line to end (mbDelay), then stops the idle exchange and selects.
  while (rt.activeLines.isNotEmpty) {
    await s.nextFrame();
  }
  idle.kill();
  rt.log.add(rt.time, 'choice', {'index': 3, 'default': true});
  await rt.playChore(_chore('cs_treeHouse_5'), priority: exchangePriority).done;
  // The post-choice 'Killer' idle clears slot 1; the chain resumes after Wait.
  rt.idle.set(1, null);
  await rt.playChore(_chore('cs_treeHouse_7'), priority: exchangePriority).done;
  rt.log.add(rt.time, 'd1_end');
}
