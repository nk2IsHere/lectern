@Tags(['slicedata'])
library;

import 'package:mcsm_flow/mcsm_flow.dart';
import 'package:test/test.dart';

import 'support/treehouse_host.dart';

void main() {
  final flow = treehouseFlow();
  final skip = flow == null ? 'no treehouse flow at $slicePath' : false;

  (DlgManager, TreehouseHost) setUpRun({bool female = false}) {
    final host = TreehouseHost(flow!, female: female);
    final m = DlgManager(host)
      ..addChoicesAvailableCallback('avail')
      ..addDialogEndCallback('end');
    return (m, host);
  }

  int run(DlgManager m, String start) => m.run(flow!, DlgStart.parse(start)!);

  const reuben = '#5c2f62fae7369974';

  test(
    'run A (every default): the D1 opening, the three rounds, the dragon costume, logic_freeWalk',
    () {
      final (m, host) = setUpRun();
      final id = run(m, 'cs_treeHouse');
      walk(m, host, id);
      expect(host.chores, [
        'cs_treeHouse_1',
        'cs_treeHouse_6',
        'cs_treeHouse_5',
        'cs_treeHouse_7', //
        'cs_treeHouse_8',
        'cs_treeHouse_14',
        'cs_treeHouse_9',
        'cs_treeHouse_10',
        'cs_treeHouse_18',
        'cs_dragonCostume_1',
        'cs_dragonCostume_6',
        'cs_dragonCostume_5',
        'cs_dragonCostume_7',
        'cs_dragonCostume_13',
        'cs_dragonCostume_11',
        'cs_dragonCostume_12',
        'cs_dragonCostume_19',
      ]);
      // The D1 opening's idles and scripts.
      expect(host.lines('idle').take(3), [
        'idle DlgContext1/1 bg_forestTreehouse_treeHouse_blocker.chore style 1 time -1.0',
        'idle DlgContext1/1 null style 1 time -1.0',
        'idle DlgContext1/1 bg_forestTreehouse_treeHouse_blocker02.chore style 1 time -1.0',
      ]);
      expect(host.lines('script').take(2), [
        'script Checkpoint( "cs_treeHouse", "101_chapter1" );',
        'script Notification_ShowTutorial( "tut_dialogTimer", 1.0, 6 );',
      ]);
      expect(host.lines('call avail'), hasLength(5));
      // No Reuben choice; logic_freeWalk's Logic node; its tutorial script.
      final writes = host.properties.writes;
      expect(writes.where((w) => w.contains(reuben)), isEmpty);
      expect(
        writes,
        containsAll([
          'Reuben.Game Selectable=true',
          'obj_chestForestStageTreehouseA.Game Selectable=true',
          'obj_chestForestStageTreehouseB.Game Selectable=true',
          'obj_standArmor.Game Selectable=true',
          'logic_inventory.Inventory - Sword Wooden=1',
        ]),
      );
      expect(
        host.lines('script').last,
        startsWith('script Notification_ShowTutorial( "tut_navigation"'),
      );
      // The instance ended after logic_freeWalk: its idle group, dialog-end.
      expect(m.isRunning(id), isFalse);
      expect(host.lines('idle clear'), ['idle clear DlgContext1']);
      expect(host.lines('call end'), ['call end(1)']);
      expect(host.lines('warn'), isEmpty);
    },
    skip: skip,
  );

  group('run B: the Reuben choice selects the dragon Conditional case', () {
    for (final (pick, female, line, write, dragon) in [
      (0, false, 'cs_treeHouse_11', '$reuben=1', 'cs_dragonCostume_17'),
      (1, false, 'cs_treeHouse_13', '$reuben=3', 'cs_dragonCostume_18'),
      (1, true, 'cs_treeHouse_19', '$reuben=3', 'cs_dragonCostume_18'),
      (2, false, 'cs_treeHouse_12', '$reuben=2', null),
    ]) {
      test('round 2 choice $pick${female ? ' (female)' : ''}', () {
        final (m, host) = setUpRun(female: female);
        final id = run(m, 'cs_treeHouse');
        walk(m, host, id, picks: [null, pick]);
        expect(host.chores, contains(line));
        expect(host.properties.writes, contains('logic_game.$write'));
        final dragon17 = host.chores.contains('cs_dragonCostume_17');
        final dragon18 = host.chores.contains('cs_dragonCostume_18');
        expect(
          (dragon17, dragon18),
          (dragon == 'cs_dragonCostume_17', dragon == 'cs_dragonCostume_18'),
        );
        expect(host.chores.last, 'cs_dragonCostume_19');
        expect(m.isRunning(id), isFalse);
        expect(host.lines('warn'), isEmpty);
      }, skip: skip);
    }
  });

  test('round 1 pick: the idle Exchange is cut and the choice chain plays', () {
    final (m, host) = setUpRun();
    final id = run(m, 'cs_treeHouse');
    walk(m, host, id, picks: [1]);
    expect(host.chores.take(4), [
      'cs_treeHouse_1',
      'cs_treeHouse_6',
      'cs_treeHouse_2',
      'cs_treeHouse_7',
    ]);
    final idle = host.controllers.firstWhere(
      (c) => c.chore.endsWith('cs_treeHouse_6.chore'),
    );
    expect(idle.killed, isTrue);
  }, skip: skip);

  test('the chests: the trapdoor shows only after both, inside use_chestB', () {
    final (m, host) = setUpRun();
    const trapdoor = 'obj_logicalTrapDoor.Runtime: Visible=true';
    walk(m, host, run(m, 'use_chestA'));
    expect(host.chores, ['use_chestA_1']);
    expect(
      host.properties.writes,
      contains('logic_inventory.Inventory - Flint and Steel=1'),
    );
    expect(host.properties.writes, isNot(contains(trapdoor)));
    walk(m, host, run(m, 'use_chestB'));
    expect(host.chores, ['use_chestA_1', 'use_chestB_1']);
    expect(host.properties.writes, contains(trapdoor));
    expect(host.lines('warn'), isEmpty);
  }, skip: skip);

  test(
    'every start node runs to its end without warnings; every chore it plays is in the slice',
    () {
      final starts = flow!.nodes.whereType<StartNode>().toList();
      expect(starts, hasLength(47));
      final ended = <String>[], blocked = <String>[];
      for (final s in starts) {
        final (m, host) = setUpRun();
        final id = m.run(flow, DlgStart.parse('dlg_id: ${u64Decimal(s.id)}')!);
        // The montage timers are 60 s Exchanges: stalls are judged over 90 s.
        walk(m, host, id, limit: 600, stuck: 90);
        expect(host.lines('warn'), isEmpty, reason: '${s.name}');
        for (final c in host.lines('play ')) {
          final file = c.substring(5, c.indexOf(' @'));
          expect(host.lengths, contains(file), reason: '${s.name}: $file');
        }
        (m.isRunning(id) ? blocked : ended).add('${s.name}');
      }
      expect(blocked, isEmpty);
      expect(ended, hasLength(47));
    },
    skip: skip,
  );
}
