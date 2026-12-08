import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:mcsm_paths/mcsm_paths.dart' show gameProfiles;
import 'package:telltale/telltale.dart';

import 'game_folder.dart';
import 'probes.dart';

/// The checks of an install, in the order they run.
enum InstallCheck {
  gameFolder,
  windowsBuild,
  archivesComplete,
  knownBuild,
  probes,
  archivesOpen,
}

/// The result of one check. A check after a failed one is not run.
enum CheckState { passed, warning, failed, notRun }

final class CheckResult {
  const CheckResult(this.check, this.state, [this.message, this.detail]);

  final InstallCheck check;
  final CheckState state;

  /// The plain words for a failure or a warning.
  final String? message;

  /// What the check found missing, for the log.
  final String? detail;
}

/// An install's checks with what they found.
final class InstallReport {
  const InstallReport({
    required this.dir,
    required this.checks,
    this.folder,
    this.build,
    this.archives = 0,
  });

  final String dir;
  final GameFolder? folder;
  final List<CheckResult> checks;

  /// The traced build that the exe is, or null for an unknown build.
  final TracedBuild? build;

  /// The number of archives and resource descriptors that the season's boot
  /// takes.
  final int archives;

  GameProfile? get season => folder?.season;

  /// True when no check failed and the slicer can use the install.
  bool get usable => checks.every((c) => c.state != CheckState.failed);

  /// The message of the first check that failed or warned.
  String? get message => checks
      .where((c) => c.state == CheckState.failed)
      .followedBy(checks.where((c) => c.state == CheckState.warning))
      .firstOrNull
      ?.message;

  CheckResult operator [](InstallCheck c) => checks[c.index];
}

/// The descriptors that every boot of both seasons registers [LOCAL].
const bootDescriptors = [
  '_resdesc_50_Boot.lua',
  '_resdesc_50_Engine_Lua.lua',
  '_resdesc_50_Menu.lua',
  '_resdesc_50_Project.lua',
  '_resdesc_50_UI.lua',
];

/// Runs the checks of [dir] in their order. The first that fails gives the
/// report its message and the checks after it do not run. An exe outside
/// the traced builds that passes [probes] is a warning.
Future<InstallReport> checkInstall(
  String dir, {
  ExeProbes probes = exeProbes,
}) async {
  final results = <CheckResult>[];
  InstallReport done({
    GameFolder? folder,
    TracedBuild? build,
    int archives = 0,
  }) {
    for (final c in InstallCheck.values.skip(results.length)) {
      results.add(CheckResult(c, CheckState.notRun));
    }
    return InstallReport(
      dir: dir,
      folder: folder,
      checks: results,
      build: build,
      archives: archives,
    );
  }

  bool pass(
    InstallCheck c,
    String? failure, {
    bool warn = false,
    String? detail,
  }) {
    results.add(
      CheckResult(
        c,
        failure == null
            ? CheckState.passed
            : (warn ? CheckState.warning : CheckState.failed),
        failure,
        detail,
      ),
    );
    return failure == null || warn;
  }

  final folder = readGameFolder(dir);
  if (!pass(InstallCheck.gameFolder, folder == null ? _noGame : null)) {
    return done();
  }
  final season = folder!.season;
  final exe = folder.exe == null ? null : _read(folder.exe!);
  // The Mac version keeps its archives in an app bundle and has no exe of
  // Windows; a Windows folder without its exe is incomplete.
  final mac = folder.archives?.replaceAll(r'\', '/').contains('.app/') ?? false;
  if (!pass(
    InstallCheck.windowsBuild,
    exe != null && _isPe(exe)
        ? null
        : mac || exe != null
        ? _macVersion
        : _noExe(season),
  )) {
    return done(folder: folder);
  }
  final boot = _boot(folder.archives, season);
  final missing = boot.missing;
  if (!pass(
    InstallCheck.archivesComplete,
    missing.isEmpty
        ? null
        : "${missing.length} of the game's ${boot.count} files are missing, "
              "such as ${missing.first}. Use your store's option to verify or "
              'repair the game files, then search again.',
  )) {
    return done(folder: folder, archives: boot.count);
  }
  final hash = sha256.convert(exe!).toString();
  final build = season.builds.where((b) => b.sha256 == hash).firstOrNull;
  final probe = probes(exe, season);
  pass(
    InstallCheck.knownBuild,
    build != null
        ? null
        : 'Lectern does not know this version of the game, but it found '
              'everything it needs in it.',
    warn: true,
  );
  if (!pass(
    InstallCheck.probes,
    probe == null
        ? null
        : 'Lectern cannot use this version of the game. Install the game '
              'from Steam or GOG, then search again.',
    detail: probe == null ? null : '$probe was not found in the exe',
  )) {
    return done(folder: folder, archives: boot.count, build: build);
  }
  final damaged = boot.damaged ?? await _firstDamaged(boot.paths, season);
  pass(
    InstallCheck.archivesOpen,
    damaged == null
        ? null
        : 'The game file $damaged is damaged. Use your store\'s option to '
              'verify or repair the game files, then search again.',
  );
  return done(folder: folder, archives: boot.count, build: build);
}

String get _noGame {
  final seasons = gameProfiles();
  final exes = [for (final p in seasons) '${p.exeName} (${p.label})'];
  return 'This folder does not contain ${seasons.first.title}. Choose the '
      'folder that holds ${exes.join(' or ')}.';
}

String _noExe(GameProfile season) =>
    'This folder holds the files of ${season.title} but not '
    '${season.exeName}, which Lectern reads the game\'s engine from. Use '
    "your store's option to verify or repair the game files, then search "
    'again.';

const _macVersion =
    'This is the Mac version of the game. Lectern needs the Windows version. '
    'Install it with the Windows download of Steam or GOG, then choose its '
    'folder.';

Uint8List? _read(String path) {
  try {
    return File(path).readAsBytesSync();
  } on FileSystemException {
    return null;
  }
}

/// True when [exe] starts with an MZ header that points to a PE header.
bool _isPe(Uint8List exe) {
  if (exe.length < 0x40 || exe[0] != 0x4D || exe[1] != 0x5A) return false;
  final pe = ByteData.sublistView(exe).getUint32(0x3c, Endian.little);
  return pe + 4 <= exe.length &&
      exe[pe] == 0x50 &&
      exe[pe + 1] == 0x45 &&
      exe[pe + 2] == 0 &&
      exe[pe + 3] == 0;
}

typedef _Boot = ({
  int count,
  List<String> missing,
  List<String> paths,
  String? damaged,
});

/// Counts the archives that the loose resource descriptors of [archives]
/// name and the [bootDescriptors]. Returns the count, the missing names and
/// the paths of the archives present. A descriptor that does not read is
/// the damaged one.
_Boot _boot(String? archives, GameProfile season) {
  final files = archives == null
      ? const <String, FileSystemEntity>{}
      : childrenOf(archives);
  // The names by their lower case, in the descriptors' own spelling.
  final named = {for (final d in bootDescriptors) d.toLowerCase(): d};
  String? damaged;
  final cipher = season.newCipher();
  for (final MapEntry(:key, :value) in files.entries) {
    if (!key.startsWith('_resdesc_') || !key.endsWith('.lua')) continue;
    if (value is! File) continue;
    try {
      for (final set in readResdesc(
        value.readAsBytesSync(),
        cipher,
        descriptor: key,
      )) {
        for (final a in set.archives) {
          named.putIfAbsent(a.toLowerCase(), () => a);
        }
      }
    } on TelltaleFormatError {
      damaged ??= _base(value.path);
    } on FileSystemException {
      damaged ??= _base(value.path);
    }
  }
  final sorted = named.keys.toList()..sort();
  return (
    count: sorted.length,
    missing: [
      for (final n in sorted)
        if (files[n] is! File) named[n]!,
    ],
    paths: [
      for (final n in sorted)
        if (files[n] case final File f when n.endsWith('.ttarch2')) f.path,
    ],
    damaged: damaged,
  );
}

String _base(String path) {
  final p = path.replaceAll(r'\', '/');
  return p.substring(p.lastIndexOf('/') + 1);
}

/// The name of the first archive of [paths] whose container or index does
/// not read, on a worker isolate.
Future<String?> _firstDamaged(List<String> paths, GameProfile season) =>
    Isolate.run(() {
      final cipher = season.newCipher();
      for (final p in paths) {
        ByteSource? file;
        try {
          file = FileByteSource.open(p);
          Tta4Archive.parse(openContainer(file, decrypt: cipher.decrypt));
        } on TelltaleFormatError {
          return _base(p);
        } on FileSystemException {
          return _base(p);
        } finally {
          file?.close();
        }
      }
      return null;
    });
