import '../core/idle_slots.dart';
import '../core/runtime.dart';

/// The first choice of `cs_treeHouse` (REPORT-scenario "Opening node chain"):
/// index, landb line, the node it leads to. Choice 3 is the default, shown as
/// "...".
const d1Choices = [
  (0, 367345863, 'cs_treeHouse_4'),
  (1, 367345860, 'cs_treeHouse_2'),
  (2, 367345862, 'cs_treeHouse_3'),
  (3, null, 'cs_treeHouse_5'),
];

/// A first-choice pick at a runtime time (the footage's path; the default
/// choice fires on the timer when there is none, or it comes too late).
class D1Pick {
  const D1Pick(this.index, this.at);

  /// The [d1Choices] index (0–3).
  final int index;

  /// Runtime seconds.
  final double at;
}

/// Exchange chores play at the dialog priority 9900.
const exchangePriority = 9900;

/// The cs_treeHouse instance's idle group (`DlgContext<id>`, REPORT-executor Q6).
const _group = 'DlgContext1';

String _chore(String node) => 'env_forestTreehouse_$node.chore';

/// Plays the D1 target: scene open → slot-1 blocker → `cs_treeHouse_1` →
/// choices + the idle exchange `cs_treeHouse_6` with its timer → on timeout the
/// default choice (wait for the current line, stop the idle exchange,
/// `cs_treeHouse_5`, clear slot 1, `cs_treeHouse_7`). Run it as a scheduler
/// task: `rt.scheduler.start(() => runD1(rt))`.
Future<void> runD1(Runtime rt, {D1Pick? pick}) async {
  final s = rt.scheduler;
  rt.scene.hidden = true;
  rt.log.add(rt.time, 'scene_open', {'scene': rt.scene.sceneAgent});
  rt.startLookAt();
  rt.startBaseLayers();
  // Project.lua's SetIdleSlotPrefs; the dialog's idle group is its instance's.
  rt.idle.defaults.addAll(IdleManager.projectDefaults());
  rt.idle.set(_group, 1, 'bg_forestTreehouse_treeHouse_blocker.chore');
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
  // The player's pick, if it beats the timer; else the default on timeout.
  final picked = pick != null && pick.at < rt.time + timer;
  await s.wait(picked ? (pick.at - rt.time).clamp(0, timer) : timer);
  final index = picked ? pick.index : 3;

  // ActivateChoice: a pick (not `Choice - Interrupt`) and the default
  // (mbDelay) wait for the current line to end, then Dialog_StopAmbient stops
  // the idle exchange and DlgSelectChoice runs the choice's chain.
  while (rt.activeLines.isNotEmpty) {
    await s.nextFrame();
  }
  idle.kill();
  rt.log.add(rt.time, 'choice', {
    'index': index,
    if (index == 3) 'default': true,
  });
  await rt
      .playChore(_chore(d1Choices[index].$3), priority: exchangePriority)
      .done;
  // The post-choice 'Killer' idle clears slot 1; the chain resumes after Wait.
  rt.idle.set(_group, 1, null);
  await rt.playChore(_chore('cs_treeHouse_7'), priority: exchangePriority).done;
  rt.log.add(rt.time, 'd1_end');
}
