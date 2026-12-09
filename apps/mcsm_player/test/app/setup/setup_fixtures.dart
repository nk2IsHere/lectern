// The setup's states of the approved mockups, for the pages' tests and
// shots.
import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart' show gameProfile;
import 'package:mcsm_player/src/app/setup/setup_data.dart';
import 'package:mcsm_player/src/app/setup/setup_estimate.dart';
import 'package:mcsm_player/src/app/setup/setup_progress.dart';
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
  report: report('$home/Games/Heroic/Minecraft Story Mode', gameProfile('s1')),
  store: Store.gog,
);

final twoFromSteam = SetupInstall(
  report: report(
    '$home/.local/share/Steam/steamapps/common/Minecraft Story Mode - Season Two',
    gameProfile('s2'),
    archives: 412,
  ),
  store: Store.steam,
);

final twoMacVersion = SetupInstall(
  report: report(
    '/Applications/Minecraft Story Mode - Season Two.app',
    gameProfile('s2'),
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

List<SetupEpisode> _seasonOne() => [
  for (var e = 1; e <= 8; e++)
    SetupEpisode.made('ep10$e', options: const ['female']),
];

List<SetupEpisode> _waiting(int season, {int from = 1}) => [
  for (var e = from; e <= (season == 1 ? 8 : 5); e++)
    SetupEpisode(
      'ep$season${e.toString().padLeft(2, '0')}',
      options: const {'female': SetupPart()},
    ),
];

/// Season One ready, Season Two's first episode preparing its graphics.
final converting = found.copyWith(
  conversion: SetupConversion(
    sounds: ConvertState.done,
    spent: const Duration(hours: 1, minutes: 52),
    left: const Duration(hours: 4),
    measured: true,
    running: true,
    episodes: [
      ..._seasonOne(),
      const SetupEpisode(
        'ep201',
        base: SetupPart(
          state: ConvertState.converting,
          step: ConvertStep.graphics,
          progress: 0.8,
          done: 2968,
          total: 4829,
        ),
        options: {'female': SetupPart()},
      ),
      ..._waiting(2, from: 2),
    ],
  ),
);

/// Season Two's first episode stopped on a full disk.
final stopped = converting.copyWith(
  conversion: SetupConversion(
    sounds: ConvertState.done,
    spent: const Duration(hours: 1, minutes: 52),
    episodes: [
      ..._seasonOne(),
      const SetupEpisode(
        'ep201',
        base: SetupPart(
          state: ConvertState.stopped,
          step: ConvertStep.graphics,
          progress: 0.8,
        ),
        options: {'female': SetupPart()},
        message:
            'Episode 1 stopped. The disk is full. Free 6 GB on /home, then '
            'choose Continue. The episodes converted so far are kept.',
      ),
      ..._waiting(2, from: 2),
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
    episodes: [..._waiting(1), ..._waiting(2)],
  ),
);

/// Everything converted and the fast checks passed.
final ready = found.copyWith(
  conversion: SetupConversion(
    sounds: ConvertState.done,
    episodes: [
      ..._seasonOne(),
      for (var e = 1; e <= 5; e++)
        SetupEpisode.made('ep20$e', options: const ['female']),
    ],
  ),
  checks: {
    for (final c in ReadyCheck.values)
      if (c != ReadyCheck.full) c: CheckState.passed,
  },
  seasonBytes: {1: 13000000000, 2: 22000000000},
);

/// The real lines of a run of the tool in `tool_lines/<name>.log`, with the
/// paths of a player's home folder.
List<String> toolLines(String name) =>
    File('test/app/setup/tool_lines/$name.log').readAsLinesSync();

/// The lines of [toolLines] of [name] up to the first that starts with
/// [until], that line included.
List<String> linesUntil(String name, String until) {
  final all = toolLines(name);
  return all.sublist(0, all.indexWhere((l) => l.startsWith(until)) + 1);
}

/// The time that the tool's lines in the tests are taken at.
final lineTime = DateTime(2026, 12, 7, 12, 5);

/// Both seasons with female Jesse converting after [p] took its lines,
/// shown at [at] after [spent] with this computer's [pace].
SetupState converted(
  ToolProgress p, {
  required DateTime at,
  required Duration spent,
  double? pace,
  int? holding,
}) {
  SetupConversion of(Duration? left) => SetupConversion(
    episodes: p.episodes.values.toList(),
    sounds: ConvertState.done,
    spent: spent,
    running: true,
    at: at,
    left: left,
    measured: pace != null,
    balances: Map.of(p.balances),
    holding: holding,
  );
  return found.copyWith(conversion: of(estimateLeft(of(null), pace, at)));
}

/// The progress of both seasons with female Jesse after [lines], each line
/// taken at [lineTime].
ToolProgress takeAll(Iterable<String> lines, {ToolProgress? into}) {
  final p =
      into ??
      ToolProgress(
        plannedEpisodes(const [1, 2]),
        options: const ['female'],
        balances: const [1, 2],
        now: () => lineTime,
      );
  for (final l in lines) {
    p.take(l);
  }
  return p;
}

/// The owner's first conversion on 0.2.0. Season One made
/// from its first episode, then Season Two's first episode slicing for 23
/// minutes, with the pace of Season One's 4 minutes.
SetupState ownerFirst() => converted(
  takeAll(toolLines('first_conversion')),
  at: lineTime.add(const Duration(minutes: 23)),
  spent: const Duration(minutes: 27),
  pace: 0.4,
);

/// Both first episodes made, then three overlays in work at once.
SetupState parallel() => converted(
  takeAll([
    ...toolLines('first_conversion'),
    'progress: 2/28 ep201_male cooking',
    'progress: 2/28 s2 putting in place',
    'ep201_male: made at 5fdaac36',
    ...linesUntil(
      'first_conversion_parallel',
      'progress: 2/28 ep102_male graphics 2/95',
    ),
  ]),
  at: lineTime.add(const Duration(minutes: 2)),
  spent: const Duration(minutes: 95),
  pace: 0.95,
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
          GameFolder(dir: twoFromSteam.report!.dir, season: gameProfile('s2')),
          Store.steam,
        ),
        InstallCandidate(
          GameFolder(
            dir: 'C:/GOG Games/Minecraft Story Mode - Season Two',
            season: gameProfile('s2'),
          ),
          Store.gog,
        ),
      ],
    ),
  },
);

/// Both seasons with female Jesse and their balances after every episode
/// of [made] is made and [lines] are taken.
ToolProgress balanced(Iterable<String> made, Iterable<String> lines) {
  final p = ToolProgress(
    plannedEpisodes(const [1, 2]),
    options: const ['female'],
    balances: const [1, 2],
    now: () => lineTime,
  );
  for (final e in made) {
    p
      ..take('${setupOverlay(e, null)}: made at 5fdaac36')
      ..take('${e}_female: made at 5fdaac36');
  }
  for (final l in lines) {
    p.take(l);
  }
  return p;
}

const _oneNames = [
  'ep101', 'ep102', 'ep103', 'ep104', 'ep105', 'ep106', 'ep107', 'ep108', //
];

/// Season One made and balancing beside three of Season Two's runs.
SetupState balancingOne() => converted(
  balanced(
    [..._oneNames, 'ep201'],
    [
      'progress: 18/28 ep202_male slicing',
      'progress: 18/28 ep203_male graphics 30/98',
      'progress: 18/28 ep204_female cooking',
      's1: ready to balance',
      'progress: 18/28 s1 balancing',
      'progress: 18/28 s1 balancing archives 6/16',
    ],
  ),
  at: lineTime.add(const Duration(minutes: 3)),
  spent: const Duration(minutes: 41),
  pace: 1,
);

/// Season One made, its balance waiting for its episode in play.
SetupState holdingOne() => converted(
  balanced(
    [..._oneNames, 'ep201'],
    ['progress: 18/28 ep202_male slicing', 's1: ready to balance'],
  ),
  at: lineTime.add(const Duration(minutes: 3)),
  spent: const Duration(minutes: 38),
  pace: 1,
  holding: 1,
);

/// Every episode made, Season One balanced and Season Two's balance in
/// work.
SetupState balancingTwo() => converted(
  balanced(
    [..._oneNames, 'ep201', 'ep202', 'ep203', 'ep204', 'ep205'],
    [
      's1: balanced',
      's2: ready to balance',
      'progress: 28/28 s2 balancing',
      'progress: 28/28 s2 balancing checking',
    ],
  ),
  at: lineTime.add(const Duration(minutes: 1)),
  spent: const Duration(minutes: 118),
  pace: 1,
);
