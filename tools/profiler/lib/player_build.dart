// Builds the player for the bench and the profile run through the prismarine
// command, in the repository's apps/mcsm_player.
import 'dart:io';

/// The prismarine command and the folder to start it in: PRISMARINE_COMMAND,
/// else the `prismarine` on PATH, else the command at mcsm's pin through
/// `dart run` in tools/mcsm, which depends on it.
(List<String>, String?) prismarineCommand(String repo) {
  final set = Platform.environment['PRISMARINE_COMMAND'];
  if (set != null && set.isNotEmpty) return ([set], null);
  final which = Process.runSync(Platform.isWindows ? 'where' : 'which', [
    'prismarine',
  ]);
  if (which.exitCode == 0) {
    return (['${which.stdout}'.trim().split('\n').first.trim()], null);
  }
  return (
    [Platform.resolvedExecutable, 'run', 'prismarine_cli:prismarine'],
    '$repo/tools/mcsm',
  );
}

/// Builds the player of [repo] in [mode], `release`, `profile` or `debug`,
/// and returns the path of its executable. Throws a [StateError] when the
/// build fails.
Future<String> buildPlayer(String repo, {String mode = 'release'}) async {
  final (cmd, dir) = prismarineCommand(repo);
  final p = await Process.start(
    cmd.first,
    [
      ...cmd.skip(1),
      'build',
      'macos',
      '--app=$repo/apps/mcsm_player',
      if (mode != 'release') '--$mode',
    ],
    workingDirectory: dir,
    mode: ProcessStartMode.inheritStdio,
  );
  if (await p.exitCode != 0) {
    throw StateError('the $mode build of the player failed');
  }
  final products = mode[0].toUpperCase() + mode.substring(1);
  return '$repo/apps/mcsm_player/build/macos/Build/Products/$products/'
      'mcsm_player.app/Contents/MacOS/mcsm_player';
}
