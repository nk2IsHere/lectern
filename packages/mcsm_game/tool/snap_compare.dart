// Two snapshots compared field by field (JIT, dart:mirrors): each is read
// into a fresh session and the sessions are diffed (snap_diff.dart), e.g.
// the playing game's snapshot against its shadow's at the same frame.
//
//   dart run tool/snap_compare.dart <a.snap> <b.snap> --slice=<dir>
//       [--route=<route.jsonl: its start's store>] [--max=<n>]
import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';

import 'snap_diff.dart';
import 'src/build_mods.dart';

String? _opt(List<String> args, String name) {
  for (final a in args) {
    if (a.startsWith('--$name=')) return a.substring(name.length + 3);
  }
  return null;
}

void main(List<String> args) {
  registerBuildMods();
  final files = args.where((a) => !a.startsWith('--')).toList();
  final slice = _opt(args, 'slice')!;
  final max = int.tryParse(_opt(args, 'max') ?? '') ?? 60;
  final reg = playerSnapRegistry();
  final route = switch (_opt(args, 'route')) {
    final String r => InputReplay.file(r),
    _ => null,
  };
  final store = route?.start?['store'] as String?;
  GameSession read(String path) {
    final snap = GameSnapshot.open(path)!;
    late final GameSession g;
    g = GameSession(
      slice,
      // os.time as the run had it: its route's seed, else a capture's.
      time: route == null ? null : () => route.seed + g.clock.floor(),
      timeSeed: route == null ? fixedTimeSeed : null,
      dt: 1 / 60,
      log: (_) {},
      store: store == null ? null : UserStore(store, writable: false),
    );
    g.readSnapshot(reg, snap.body());
    return g;
  }

  final a = read(files[0]), b = read(files[1]);
  final d = deepDiff(a, b, rules: DiffRules(snapDiffIgnore), max: max);
  stdout.writeln(d.isEmpty ? 'same' : '${d.length} differences');
  for (final l in d) {
    stdout.writeln('  $l');
  }
  exit(d.isEmpty ? 0 : 1);
}
