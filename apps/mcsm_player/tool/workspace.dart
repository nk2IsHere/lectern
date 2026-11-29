// The repository's pub workspace for the asset steps that compile from it
// (the shadow, the mcsm tool). The player is outside the workspace, so
// `prismarine run` resolves only the player; a pull that moves the pin of
// prismarine leaves the workspace on the old prismarine until it resolves.
import 'dart:io';

/// Runs `dart pub get` in the workspace at [repo] when its package config is
/// missing or older than its pubspec or lock, and exits on a failure.
Future<void> resolveWorkspace(String repo) async {
  final config = File('$repo/.dart_tool/package_config.json');
  final at = config.existsSync() ? config.lastModifiedSync() : null;
  final stale =
      at == null ||
      [
        'pubspec.yaml',
        'pubspec.lock',
      ].any((f) => File('$repo/$f').lastModifiedSync().isAfter(at));
  if (!stale) return;
  final p = await Process.start(
    Platform.resolvedExecutable,
    ['pub', 'get'],
    workingDirectory: repo,
    mode: ProcessStartMode.inheritStdio,
  );
  final code = await p.exitCode;
  if (code != 0) exit(code);
  // pub leaves an unchanged config as it was, older than the lock.
  if (config.existsSync()) config.setLastModifiedSync(DateTime.now());
}
