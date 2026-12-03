// The setup's states of the approved mockups, for the pages' tests and
// shots.
import 'package:mcsm_player/src/app/setup/setup_data.dart';
import 'package:mcsm_setup/mcsm_setup.dart';

const home = '/home/player';

/// An install report of [season] in [dir] whose checks after [failed]
/// did not run, with [failed] failing with [message].
InstallReport report(
  String dir,
  GameProfile season, {
  InstallCheck? failed,
  String? message,
  bool known = true,
  int archives = 332,
}) {
  final checks = <CheckResult>[];
  for (final c in InstallCheck.values) {
    checks.add(switch (c) {
      _ when failed != null && c.index > failed.index => CheckResult(
        c,
        CheckState.notRun,
      ),
      _ when c == failed => CheckResult(c, CheckState.failed, message),
      InstallCheck.knownBuild when !known => CheckResult(
        c,
        CheckState.warning,
        'Lectern does not know this version of the game, but it found '
        'everything it needs in it.',
      ),
      _ => CheckResult(c, CheckState.passed),
    });
  }
  return InstallReport(
    dir: dir,
    folder: GameFolder(dir: dir, season: season),
    archives: archives,
    checks: checks,
  );
}

final oneFromGog = SetupInstall(
  report: report('$home/Games/Heroic/Minecraft Story Mode', GameProfile.s1),
  store: Store.gog,
);

final twoFromSteam = SetupInstall(
  report: report(
    '$home/.local/share/Steam/steamapps/common/Minecraft Story Mode - Season Two',
    GameProfile.s2,
    archives: 412,
  ),
  store: Store.steam,
);

final twoMacVersion = SetupInstall(
  report: report(
    '/Applications/Minecraft Story Mode - Season Two.app',
    GameProfile.s2,
    failed: InstallCheck.windowsBuild,
    archives: 0,
    message:
        'This is the Mac version of the game. Lectern needs the Windows '
        'version. Install it with the Windows download of Steam or GOG, then '
        'choose its folder.',
  ),
);

/// Both installs found and checked, on a computer of 12 cores and 9 GB of
/// free memory with 212 GB free.
final found = SetupState(
  installs: {1: oneFromGog, 2: twoFromSteam},
  folder: '$home/.local/share/lectern',
  freeBytes: 212000000000,
  cores: 12,
  freeMemoryGb: 9,
);

/// Season One not found and Season Two the Mac version.
final problem = found.copyWith(installs: {2: twoMacVersion});

List<SetupEpisode> _seasonOne(ConvertState s) => [
  for (var e = 1; e <= 8; e++) SetupEpisode('ep10$e', state: s, progress: 1),
];

/// Season One ready, Season Two's first episode preparing its graphics.
final converting = found.copyWith(
  conversion: SetupConversion(
    sounds: ConvertState.done,
    spent: const Duration(hours: 1, minutes: 52),
    left: const Duration(hours: 4),
    running: true,
    episodes: [
      ..._seasonOne(ConvertState.done),
      const SetupEpisode(
        'ep201',
        state: ConvertState.converting,
        step: ConvertStep.graphics,
        progress: 0.62,
        done: 2968,
        total: 4829,
      ),
      for (var e = 2; e <= 5; e++) SetupEpisode('ep20$e'),
    ],
  ),
);

/// Season Two's first episode stopped on a full disk.
final stopped = converting.copyWith(
  conversion: SetupConversion(
    sounds: ConvertState.done,
    spent: const Duration(hours: 1, minutes: 52),
    episodes: [
      ..._seasonOne(ConvertState.done),
      const SetupEpisode(
        'ep201',
        state: ConvertState.stopped,
        step: ConvertStep.graphics,
        progress: 0.62,
        message:
            'Episode 1 stopped. The disk is full. Free 6 GB on /home, then '
            'choose Continue. The episodes converted so far are kept.',
      ),
      for (var e = 2; e <= 5; e++) SetupEpisode('ep20$e'),
    ],
  ),
);

/// The menu's sounds converting before the episodes.
final sounds = found.copyWith(
  conversion: SetupConversion(
    sounds: ConvertState.converting,
    soundsDone: 2,
    left: const Duration(hours: 6),
    running: true,
    episodes: [
      for (var e = 1; e <= 8; e++) SetupEpisode('ep10$e'),
      for (var e = 1; e <= 5; e++) SetupEpisode('ep20$e'),
    ],
  ),
);

/// Everything converted and the fast checks passed.
final ready = found.copyWith(
  conversion: SetupConversion(
    sounds: ConvertState.done,
    episodes: [
      ..._seasonOne(ConvertState.done),
      for (var e = 1; e <= 5; e++)
        SetupEpisode('ep20$e', state: ConvertState.done, progress: 1),
    ],
  ),
  checks: {
    for (final c in ReadyCheck.values)
      if (c != ReadyCheck.full) c: CheckState.passed,
  },
  seasonBytes: {1: 13000000000, 2: 22000000000},
);

/// Two installs of Season Two found, the Steam one in use.
final two = found.copyWith(
  installs: {
    1: oneFromGog,
    2: SetupInstall(
      report: twoFromSteam.report,
      store: Store.steam,
      found: [
        InstallCandidate(
          GameFolder(dir: twoFromSteam.report!.dir, season: GameProfile.s2),
          Store.steam,
        ),
        InstallCandidate(
          GameFolder(
            dir: 'C:/GOG Games/Minecraft Story Mode - Season Two',
            season: GameProfile.s2,
          ),
          Store.gog,
        ),
      ],
    ),
  },
);
