// Sequence, Exit and Chore nodes on the Ep101 slice's flows.
@Tags(['slicedata'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:mcsm_flow/mcsm_flow.dart';
import 'package:test/test.dart';
import 'package:mcsm_paths/mcsm_paths.dart';

import 'support/fake_host.dart';

/// The converted Ep101 slice: `$MCSM_EP101_SLICE`, or its place on the drive.
final ep101Path =
    Platform.environment['MCSM_EP101_SLICE'] ??
    mcsmPath('converted/s1/slices/ep101');

Map<String, FlowDoc>? _flows() {
  final dir = Directory('$ep101Path/flows');
  if (!dir.existsSync()) return null;
  return {
    for (final f in dir.listSync().whereType<File>())
      if (f.path.endsWith('.flow.json'))
        f.uri.pathSegments.last.replaceAll('.flow.json', ''): FlowDoc.fromJson(
          jsonDecode(f.readAsStringSync()) as Map<String, Object?>,
        ),
  };
}

int _hex(String s) => BigInt.parse(s, radix: 16).toSigned(64).toInt();

void main() {
  final flows = _flows();
  final skip = flows == null ? 'no Ep101 flows at $ep101Path' : false;

  Iterable<(String, T)> nodesOf<T extends FlowNode>() sync* {
    for (final MapEntry(:key, :value) in flows!.entries) {
      for (final n in value.nodes) {
        if (n is T) yield (key, n);
      }
    }
  }

  test('census: Sequence, Exit, Chore and Parallel nodes', () {
    String tally(Iterable<(String, FlowNode)> ns) {
      final c = <String, int>{};
      for (final (f, _) in ns) {
        c[f] = (c[f] ?? 0) + 1;
      }
      return ([...c.keys]..sort()).map((k) => '$k ${c[k]}').join(', ');
    }

    expect(
      tally(nodesOf<SequenceNode>()),
      'Template 1, env_templeHubInterior 1, env_townFair 5, '
      'env_townFairDestroyed 1, env_townFairHall 1, env_wilderness 7, '
      'env_wildernessTile 2, ui_episode 1',
    );
    expect(
      tally(nodesOf<ExitNode>()),
      'Template 1, env_wilderness 2, env_wildernessTile 2',
    );
    expect(tally(nodesOf<ChoreNode>()), 'Template 1, env_townFair 5');
    expect(tally(nodesOf<ParallelNode>()), 'Template 1');

    // (playback, lifetime) → count; every element is eOne, unspecified.
    final modes = <String, int>{};
    final elems = <String, int>{};
    for (final (_, s) in nodesOf<SequenceNode>()) {
      final k = '${s.playbackMode}/${s.lifetimeMode}';
      modes[k] = (modes[k] ?? 0) + 1;
      for (final e in s.elements) {
        final ek = '${e.repeat}/${e.playPosition}';
        elems[ek] = (elems[ek] ?? 0) + 1;
      }
    }
    expect(modes, {'1/3': 13, '1/2': 4, '2/1': 2});
    expect(elems, {'2/1': 52});

    final chores = [
      for (final (f, c) in nodesOf<ChoreNode>())
        if (f == 'env_townFair') '${c.chore.file} ${c.priority} ${c.looping}',
    ];
    expect(chores, [
      for (var i = 1; i <= 5; i++)
        'bg_townFair_choreplay_freeWalk0$i.chore 100 false',
    ]);
  }, skip: skip);

  /// A fresh manager with the default generator; chores last a second.
  (DlgManager, FakeHost) setUpRun() {
    final host = FakeHost();
    return (DlgManager(host), host);
  }

  /// One visit: a run started at the Sequence node, one frame (the element
  /// is chosen and its chain begun), then stopped; the chores played.
  List<String> visit(DlgManager m, FakeHost host, FlowDoc d, int seq) {
    final before = host.lines('play').length + host.lines('chore').length;
    final id = m.run(d, DlgStartId(seq));
    host.frame(1 / 30);
    m.update();
    m.stop(id);
    final played = [
      for (final l in host.log)
        if (l.startsWith('play ') || l.startsWith('chore ')) l.split(' ')[1],
    ];
    return played.sublist(before);
  }

  // eOne plays once: the ElemInstance ctor stores repeat − 1 (dec eax at
  // 0x9712e2) and a visit plays while it is above 0 (0x971d1e).
  test('townFair crowd: the five freeWalk chores in order, one visit each, '
      'the last repeating (Sequential, repeat-final, Chore nodes)', () {
    final (m, host) = setUpRun();
    final d = flows!['env_townFair']!;
    final played = [
      for (var i = 0; i < 12; i++)
        ...visit(m, host, d, _hex('567cc28ea9ddfc8b')),
    ];
    String w(int i) => 'bg_townFair_choreplay_freeWalk0$i.chore';
    expect(played, [
      w(1), w(2), w(3), w(4), //
      for (var i = 0; i < 8; i++) w(5),
    ]);
    expect(host.lines('chore').first, 'chore ${w(1)} @100');
  }, skip: skip);

  test('bg_zombieMoans: a single sequence plays each moan once, then '
      'nothing', () {
    final (m, host) = setUpRun();
    final d = flows!['env_wilderness']!;
    final played = [
      for (var i = 0; i < 6; i++)
        ...visit(m, host, d, _hex('1ce6c4ee5ac9cad8')),
    ];
    String z(int i) => 'env_wilderness_bg_zombieMoans_$i.chore';
    expect(played, [z(1), z(2)]);
    expect(m.state.sequences[_hex('1ce6c4ee5ac9cad8')]!.finished, isTrue);
  }, skip: skip);

  test('amb_callReuben: a looping Shuffle plays every element once per '
      'cycle and never starts a cycle with the last one', () {
    final (m, host) = setUpRun();
    // The Sequence shows when logic_game's call counter (#47e825f8d889bb0b)
    // is above 2.
    host.properties.seed(
      'logic_game',
      FlowSym(_hex('47e825f8d889bb0b')),
      'int32',
      3,
    );
    final d = flows!['env_wilderness']!;
    final played = [
      for (var i = 0; i < 24; i++)
        ...visit(m, host, d, _hex('6e502ad035ac8a5b')),
    ];
    expect(played, hasLength(24));
    for (var c = 0; c < 6; c++) {
      final cycle = played.sublist(c * 4, c * 4 + 4);
      expect(
        {...cycle},
        {for (var i = 6; i <= 9; i++) 'env_wilderness_amb_callReuben_$i.chore'},
      );
      if (c > 0) expect(cycle.first, isNot(played[c * 4 - 1]));
    }
  }, skip: skip);

  // The Wilderness second wave (run 20261014-190051): bg_backgroundZombies
  // plays bgZombieIdle_1 for the first wave and bgZombieIdle_2 (the far
  // Zombie04/05/06) for the second; replaying _1 dragged the fighting
  // Zombie02/03 along the background track and hid them.
  test('bg_backgroundZombies: _1 once, then _2 for every later visit', () {
    final (m, host) = setUpRun();
    final d = flows!['env_wilderness']!;
    final played = [
      for (var i = 0; i < 4; i++)
        ...visit(m, host, d, _hex('83381eb69b384f6e')),
    ];
    String b(int i) => 'adv_wilderness_bgZombieIdle_$i.chore';
    expect(played, [b(1), b(2), b(2), b(2)]);
  }, skip: skip);

  test('cs_veerLeft/Right and combat_secondWaveTo*SideAlt end at their Exit: '
      'counted once, no end callback, the instance gone', () {
    for (final (f, start, exit) in [
      ('env_wildernessTile', 'cs_veerLeft', 'e6b13cdd68299c4b'),
      ('env_wildernessTile', 'cs_veerRight', '9aaa5bc7b8f4475a'),
      ('env_wilderness', 'combat_secondWaveToLeftSideAlt', 'a61973d97ad55812'),
      ('env_wilderness', 'combat_secondWaveToRightSideAlt', '068c1eab14a559cb'),
    ]) {
      final (m, host) = setUpRun();
      m
        ..setNodeCallback(begin: false, type: 'exit', function: 'z')
        ..addDialogEndCallback('end');
      final id = m.run(flows![f]!, DlgStart.parse(start)!);
      for (var i = 0; i < 600 && m.isRunning(id); i++) {
        host.frame(1 / 30);
        m.update();
      }
      expect(m.isRunning(id), isFalse, reason: start);
      expect(m.state.executions(_hex(exit)), 1, reason: start);
      expect(host.lines('do z('), isEmpty, reason: start);
      expect(host.lines('call end'), ['call end($id)'], reason: start);
      expect(host.lines('warn'), isEmpty, reason: start);
    }
  }, skip: skip);

  test('every start of every Ep101 scene and UI dialog runs without an '
      'unsupported node', () {
    var starts = 0;
    for (final MapEntry(key: name, value: d) in flows!.entries) {
      if (name == 'Template') continue;
      final (m, host) = setUpRun();
      for (final s in d.nodes.whereType<StartNode>()) {
        starts++;
        final id = m.run(d, DlgStartId(s.id));
        for (var i = 0; i < 90 && m.isRunning(id); i++) {
          host.frame(1 / 30);
          m.update();
        }
        m.stop(id);
      }
      expect(
        host.lines('warn').where((l) => l.contains('unsupported')),
        isEmpty,
        reason: name,
      );
    }
    expect(starts, greaterThan(1000));
  }, skip: skip);
}
