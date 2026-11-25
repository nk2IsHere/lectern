// A FakeHost over the converted treehouse slice: chore lengths from its
// chore records, the male/female visibility answer, and every agent key the
// dialog's rules name seeded with its type's zero value.
import 'dart:convert';
import 'dart:io';

import 'package:mcsm_flow/mcsm_flow.dart';
import 'package:mcsm_paths/mcsm_paths.dart';

import 'fake_host.dart';

/// The converted treehouse slice: `$MCSM_SLICE`, or its place on the drive.
final slicePath =
    Platform.environment['MCSM_SLICE'] ??
    convertedSlice('adv_forestTreehouse', season: 's1');

/// The slice's env_forestTreehouse flow, or null without the slice.
FlowDoc? treehouseFlow() {
  final f = File('$slicePath/flows/env_forestTreehouse.flow.json');
  if (!f.existsSync()) return null;
  return FlowDoc.fromJson(
    jsonDecode(f.readAsStringSync()) as Map<String, Object?>,
  );
}

Map<String, double> _lengths() => {
  for (final f in Directory(
    '$slicePath/json/chore',
  ).listSync().whereType<File>())
    f.uri.pathSegments.last.replaceAll(RegExp(r'\.json$'), ''):
        (((jsonDecode(f.readAsStringSync()) as Map)['root'] as Map)['mLength']
                as num)
            .toDouble(),
};

Map<String, double>? _cache;

class TreehouseHost extends FakeHost {
  TreehouseHost(FlowDoc flow, {bool female = false})
    : super(lengths: {...(_cache ??= _lengths())}) {
    visibility['return not PlayerChoice_IsFemale()\n'] = [
      female ? 'false' : 'true',
    ];
    visibility['return false\n'] = ['false'];
    for (final r in _rules(flow)) {
      for (final g in [r.conditions, r.actions, r.elseActions]) {
        _seed(g);
      }
    }
  }

  void _seed(LogicGroup g) {
    for (final i in g.items) {
      final agent = i.name == 'Game Logic' ? 'logic_game' : i.name;
      for (final p in i.props.props) {
        if (properties.get(agent, p.key.crc) == null) {
          properties.seed(agent, p.key, p.type, _zero(p.type));
        }
      }
    }
    g.groups.forEach(_seed);
  }

  static Object? _zero(String type) => switch (type) {
    'bool' => false,
    'float' || 'double' => 0.0,
    'String' => '',
    _ when type.startsWith('Handle<') => {r'$handle': '0000000000000000'},
    _ when type.contains('int') => 0,
    _ => null,
  };

  static Iterable<FlowRule> _rules(FlowDoc d) sync* {
    Iterable<FlowRule> vis(FlowVisibility v) sync* {
      if (v.rule != null) yield v.rule!;
    }

    Iterable<FlowRule> conds(List<FlowCondition> cs) sync* {
      for (final c in cs) {
        if (c is RuleCondition) yield c.rule;
      }
    }

    for (final n in d.nodes) {
      yield* vis(n.visibility);
      if (n is LogicNode) yield n.rule;
      if (n is WaitNode) yield* conds(n.conditions);
      for (final c in nodeChildren(n)) {
        yield* vis(c.visibility);
        yield* conds(c.conditions);
      }
    }
  }

  /// The chores played, without the dialog prefix and extension.
  List<String> get chores => [
    for (final l in lines('play '))
      l
          .substring(5, l.indexOf(' @'))
          .replaceAll('env_forestTreehouse_', '')
          .replaceAll('.chore', ''),
  ];
}

/// Plays dialog instance [id] frame by frame, answering each choices round
/// as the player would: [picks] per round (null = the default choice, which
/// GameDialog fires once the idle exchange stops playing; k = the k-th
/// non-default choice in child order, picked 10 frames after the choices
/// appear). Stops when the instance ends or nothing moved for [stuck] s.
void walk(
  DlgManager m,
  TreehouseHost host,
  int id, {
  List<int?> picks = const [],
  double stuck = 30,
  double limit = 600,
}) {
  final defaultKey = symbolOf('Choice - Default');
  bool isDefault(DlgChoiceEntry e) =>
      e.child.props.user?[defaultKey]?.value == true;
  var round = 0, seenAvail = 0, since = 0;
  int? movedAt;
  var frames = 0;
  Object? last;
  while (m.isRunning(id) && frames < limit * 30) {
    host.frame(1 / 30);
    m.update();
    frames++;
    final avail = host.lines('call avail($id)').length;
    if (avail > seenAvail) {
      seenAvail = avail;
      since = frames;
    }
    final entries = m.choices(id);
    if (entries.isNotEmpty && since > 0) {
      final pick = round < picks.length ? picks[round] : null;
      DlgChoiceEntry? chosen;
      if (pick == null) {
        final c = m.currentPlaybackController(id);
        if (c == null || c.finished) {
          chosen = entries.where(isDefault).firstOrNull ?? entries.first;
        }
      } else if (frames - since >= 10) {
        chosen = entries.where((e) => !isDefault(e)).elementAt(pick);
      }
      if (chosen != null) {
        m.selectChoice(id, chosen.choiceId!);
        round++;
        since = 0;
      }
    }
    final now = (m.currentNode(id), host.log.length);
    if (now != last) {
      last = now;
      movedAt = frames;
    } else if (frames - (movedAt ?? 0) > stuck * 30) {
      break;
    }
  }
}
