import 'dart:io';

import 'package:args/command_runner.dart';
import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:mcsm_paths/mcsm_paths.dart';

/// `mods chore <episode> <chore> [agent]`: prints the tracks of a chore with
/// their keys as a `chores.yml` writes them.
class ModsChoreCommand extends Command<int> {
  ModsChoreCommand(this.out) {
    argParser.addOption(
      'game',
      help: 'The game folder (default: converted/game).',
    );
  }
  final StringSink out;
  @override
  final name = 'chore';
  @override
  final description =
      'Print the tracks of a chore with their keys for the author of a '
      'chores.yml. A part of a name lists the chores with it. With an agent '
      'only the tracks of that character or prop are printed.';
  @override
  String get invocation => 'mcsm mods chore <episode> <chore> [agent]';

  @override
  Future<int> run() async {
    final rest = argResults!.rest;
    if (rest.length < 2 || rest.length > 3) {
      usageException('Give an episode and a chore, and an agent if you like.');
    }
    final game = slashed(argResults!['game'] as String? ?? gameDir());
    final slice = '$game/${rest.first}';
    if (!File('$slice/${SliceOverlays.metadataFile}').existsSync()) {
      out.writeln('The converted game has no ${rest.first}.');
      return 1;
    }
    final part = rest[1].toLowerCase();
    final found = {
      for (final f in sliceFiles(slice, 'json/chore', mods: false))
        if (f.baseName.toLowerCase().endsWith('.json'))
          f.baseName.substring(0, f.baseName.length - 5): f,
    }..removeWhere((name, _) => !name.toLowerCase().contains(part));
    final one = found.length == 1
        ? found.entries.single
        : found.entries.where((e) => _isNamed(e.key, part)).firstOrNull;
    if (one == null) {
      if (found.isEmpty) {
        out.writeln('${rest.first} has no chore with ${rest[1]} in its name.');
        return 1;
      }
      (found.keys.toList()..sort()).forEach(out.writeln);
      return 0;
    }
    final chore = ChoreData.load(one.value, seams: false);
    out.writeln('${one.key}, ${_number(chore.length)} s');
    _print(chore, rest.length > 2 ? rest[2].toLowerCase() : null);
    return 0;
  }

  static bool _isNamed(String file, String asked) =>
      file.toLowerCase() == asked || file.toLowerCase() == '$asked.chore';

  void _print(ChoreData chore, String? agent) {
    for (final (i, r) in chore.resources.indexed) {
      final agents = [
        for (final a in chore.agents)
          if (a.resources.contains(i)) a.name,
      ];
      if (agent == null || agents.any((a) => a.toLowerCase() == agent)) {
        final own = switch (r.kind) {
          ResourceKind.blocking ||
          ResourceKind.pathBlocking ||
          ResourceKind.agentProperties => true,
          _ => false,
        };
        out.writeln(
          [
            if (!own) 'clip: ${r.name ?? r.nameCrc}',
            if (agents.isNotEmpty) 'agent: ${agents.join(', ')}',
          ].join('  '),
        );
        r.controls.values.forEach(_track);
        if (r.targetedBlocking case final t?) {
          _track(t, name: ChoreChange.target);
        }
      }
      if (r.embeddedChore case final cut?) _print(cut, agent);
    }
  }

  void _track(Control c, {String? name}) {
    final v = c.values;
    if (v.isEmpty) return;
    out.writeln('  track: ${name ?? c.name}');
    final names = {
      for (final MapEntry(:key, :value) in ChoreKeyChange.tangents.entries)
        value: key,
    };
    for (var i = 0; i < v.length; i++) {
      out.writeln(
        '    at: ${_number(v.timeAt(i))}, was: ${_value(v.valueAt(i))}, '
        '${names[v.tangentAt(i)] ?? 'linear'}',
      );
    }
  }

  static String _value(Object? v) => switch (v) {
    final num n => _number(n),
    Trs(:final translation, :final rotation) =>
      '{place: [${translation.map(_number).join(', ')}], '
          'turn: [${rotation.map(_number).join(', ')}]}',
    _ => '$v',
  };

  /// [v] with at most five decimals.
  static String _number(num v) {
    final s = v.toStringAsFixed(5).replaceFirst(RegExp(r'\.?0+$'), '');
    return s == '-0' ? '0' : s;
  }
}
