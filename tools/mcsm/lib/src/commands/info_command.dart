import 'package:args/command_runner.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:telltale/telltale.dart';

import '../game/install_lookup.dart';

/// Shared helper: the positional install-dir argument. `s1` and `s2` stand
/// for the season's install as `mcsm game update` finds it ([installOf]).
String installArg(Command<int> c) {
  final rest = c.argResults!.rest;
  if (rest.isEmpty) throw UsageException('missing <install-dir>', c.usage);
  return installOf(
    rest.first,
    settings: mcsmPath('settings.json'),
    repo: mcsmRepo(),
  );
}

/// Shared helper: the season the global `--season` option names, or null to
/// detect it from the install's exe.
GameProfile? seasonArg(Command<int> c) {
  final s = c.globalResults?['season'] as String?;
  return s == null ? null : GameProfile.bySeason(s);
}

/// Shared helper: the install the positional argument names, in the season
/// `--season` gives or its exe says.
GameInstall openInstall(Command<int> c) =>
    GameInstall.open(installArg(c), season: seasonArg(c));

class InfoCommand extends Command<int> {
  InfoCommand(this.out);
  final StringSink out;
  @override
  final name = 'info';
  @override
  final description = 'Summarise an install: season, archives, sets, files.';

  @override
  Future<int> run() async {
    final inst = openInstall(this);
    final kinds = <ContainerKind, int>{};
    for (final p in inst.archivePaths()) {
      final f = FileByteSource.open(p);
      kinds.update(containerKindOf(f), (n) => n + 1, ifAbsent: () => 1);
      f.close();
    }
    final v = GameVfs.mount(inst, tolerant: true);
    var copies = 0;
    var names = 0;
    for (final c in v.allCopies()) {
      names++;
      copies += c.length;
    }
    out
      ..writeln('season: ${inst.profile.season} (${inst.profile.title})')
      ..writeln(
        'archives: ${inst.archivePaths().length} '
        '(${kinds.entries.map((e) => '${e.key.name} ${e.value}').join(', ')})',
      )
      ..writeln('sets: ${v.sets.length}')
      ..writeln('files: $names unique, $copies copies')
      ..writeln(
        'unregistered archives: '
        '${v.mounts.where((m) => m.set == null).map((m) => m.fileName).toList()}',
      )
      ..writeln('missing archives: ${v.missingArchives}')
      ..writeln('failed archives: ${v.failedArchives.keys.toList()}');
    v.close();
    return 0;
  }
}
