// The setup's texts for a player, as the owner approved them
// (production design, "Name, title and description").
import 'dart:io';

import 'package:mcsm_setup/mcsm_setup.dart';

import 'setup_data.dart';

/// The name of season [s], 1 or 2.
String seasonName(int s) => s == 1 ? 'Season One' : 'Season Two';

/// The exe of season [s].
String seasonExe(int s) => s == 1 ? 'GameApp.exe' : 'Minecraft2.exe';

/// [path] with the home folder as `~`.
String shortPath(String path, {String? home}) {
  final h = home ?? Platform.environment['HOME'] ?? '';
  var p = path.replaceAll(r'\', '/');
  if (p.length > 1 && p.endsWith('/')) p = p.substring(0, p.length - 1);
  return h.isNotEmpty && (p == h || p.startsWith('$h/'))
      ? '~${p.substring(h.length)}'
      : p;
}

/// The value of a season's row on the Games tab.
String installValue(SetupInstall? i) {
  final r = i?.report;
  if (r == null) return 'Not found';
  final failed = r.checks
      .where((c) => c.state == CheckState.failed)
      .firstOrNull
      ?.check;
  return switch (failed) {
    InstallCheck.gameFolder => 'Not found',
    InstallCheck.windowsBuild => 'Mac version',
    InstallCheck.archivesComplete => 'Files missing',
    InstallCheck.probes || InstallCheck.knownBuild => 'Not supported',
    InstallCheck.archivesOpen => 'Damaged',
    null => switch (i!.store) {
      null || Store.folder => 'Found',
      final s => 'Found in ${s.label}',
    },
  };
}

/// The panel's text of a season's row on the Games tab.
String installText(int season, SetupInstall? i, {String? home}) {
  final r = i?.report;
  if (r == null) {
    final other = seasonName(3 - season);
    return '${seasonName(season)} was not found on this computer. If it is '
        'installed, choose the folder that holds ${seasonExe(season)}. You '
        'can also play $other alone.';
  }
  if (!r.usable) return r.message ?? '';
  final where = shortPath(r.dir, home: home);
  final found = switch (i!.store) {
    null || Store.folder => 'Found in $where.',
    final s => 'Installed from ${s.label} in $where.',
  };
  final warning = r.message == null ? '' : ' ${r.message}';
  return '$found It is the Windows version of the game and all its files are '
      'there.$warning';
}

/// The checks of an install as the panel lists them, each with its result.
/// The two checks of the version show as one.
List<(String, CheckState)> installChecks(int season, InstallReport r) {
  CheckState of(InstallCheck c) => r[c].state;
  final version = switch ((
    of(InstallCheck.knownBuild),
    of(InstallCheck.probes),
  )) {
    (CheckState.failed, _) || (_, CheckState.failed) => CheckState.failed,
    (CheckState.notRun, _) => CheckState.notRun,
    (CheckState.warning, _) => CheckState.warning,
    (_, final p) => p,
  };
  final files = r.archives > 0
      ? 'All ${r.archives} game files are there'
      : 'All game files are there';
  return [
    ('This folder holds ${seasonName(season)}', of(InstallCheck.gameFolder)),
    ('The Windows version', of(InstallCheck.windowsBuild)),
    (files, of(InstallCheck.archivesComplete)),
    ('A version Lectern can play', version),
    ('Every game file opens', of(InstallCheck.archivesOpen)),
  ];
}

const searchText =
    'Looks again for the games in the folders of Steam, GOG, Heroic, Lutris, '
    'Wine and CrossOver.';

const nextText =
    'Next, choose where Lectern keeps the converted game. One season is '
    'enough to play.';

const nextDisabled = 'Install at least one season first.';

/// The Location row's text with the game folder's whole path [where],
/// which the row's value cuts when it is long.
String locationText(String where) =>
    'The folder where Lectern keeps the game it converts from your installs, '
    'now $where. It can be on another disk, such as an external drive.';

const freeText = 'The free space on the disk of this folder.';

/// Gigabytes as the setup shows them, such as `212 GB`.
String gb(num bytes) => '${(bytes / 1e9).round()} GB';

String neededText(int episodes, int female) => female == 0
    ? 'The space that the converted game takes.'
    : 'The space that the converted game takes: ${gb(episodes)} for the '
          'episodes and ${gb(female)} for female Jesse.';

/// The text of Space While Converting, with the [staging] beside the
/// converted episodes and the [balance] beside a season that is balanced,
/// for a conversion that has [begun] and before.
String peakText(int staging, int balance, {required bool begun}) {
  final what = begun
      ? 'The most free space that the rest of the conversion uses'
      : 'The most space used during the conversion';
  return '$what. The episodes being converted at the same time need up to '
      '${gb(staging)} beside the converted game. More Parallel Tasks need '
      'more. The balance of a season, which makes the game smaller once its '
      'episodes are converted, needs up to ${gb(balance)} for a while.';
}

const seasonsText =
    'The seasons to convert now. You can add the other season later in '
    'Settings, Game.';

String femaleText(int female) =>
    'Also converts the episodes for female Jesse, so you can play as any '
    'Jesse. Adds about ${gb(female)}, and the conversion takes up to twice as '
    'long. You can remove them later in Settings, Game.';

String tasksText(int auto, int cores, int memoryGb) =>
    'How many episodes are converted at the same time. More is faster but '
    'uses more memory. Auto uses $auto on this computer, which has $cores '
    'cores and $memoryGb GB of free memory. On a hard disk (HDD) choose 2 or '
    'fewer, as more wait for the disk; on an SSD keep Auto.';

/// The panel's text of Convert the Game for the [seasons] chosen.
String convertText(List<int> seasons) {
  final what = seasons.length == 2 ? 'both seasons' : seasonName(seasons.first);
  return 'Converts $what, one episode after the other. This takes several '
      'hours. You can play a season as soon as its first episode is ready. '
      'If the conversion stops, it continues later from the episode it was '
      'on.';
}

/// A duration as the Conversion tab shows it, such as `1 h 52 min`.
String spentText(Duration d) {
  final h = d.inHours, m = d.inMinutes % 60;
  return h == 0 ? '$m min' : '$h h $m min';
}

/// The estimate of the time left, such as `About 4 h`.
String leftText(Duration d) => d.inMinutes < 60
    ? 'About ${d.inMinutes < 1 ? 1 : d.inMinutes} min'
    : 'About ${(d.inMinutes / 60).round()} h';

/// The panel's text of Time Left, once the estimate follows this
/// computer's pace and before.
String leftDescription({required bool measured}) => measured
    ? 'An estimate from how fast this computer converted the episodes so far.'
    : 'A first estimate from the times of a computer with 16 cores. Once an '
          'episode is converted, it follows the pace of this computer.';

/// The part [p] from 0 to 1 in whole percent. A part begun shows at least
/// 1 % and an unfinished one at most 99 %.
String percentText(double p) =>
    p >= 1 ? '100 %' : '${(p * 100).round().clamp(p > 0 ? 1 : 0, 99)} %';

/// The panel's text of Progress with the episodes made and the time spent.
/// [female] is null without female Jesse.
String progressText({
  required int episodes,
  required int male,
  required int? female,
  required Duration spent,
}) {
  final made = female == null
      ? '$male of $episodes episodes made.'
      : '$male of $episodes episodes made for the male Jesse and $female '
            'of $episodes for the female Jesse.';
  return spent == Duration.zero ? made : '$made ${spentText(spent)} so far.';
}

/// The title of an episode in a list of several seasons, such as
/// `Season Two, Episode 1`.
String episodeName(SetupEpisode e) =>
    '${seasonName(e.season)}, Episode ${e.number}';

const playableText = 'You can play this episode as the male Jesse.';

const femaleLaterText =
    "$playableText The female Jesse's version is converted later.";

/// The panel's text of Converting Now with [n] overlays in work.
String severalText(int n) =>
    '$n episodes convert at the same time. Parallel Tasks on the Game Folder '
    'tab sets how many.';

const startingText = 'The conversion is starting.';

const finishingText =
    'Every episode is converted. Lectern is finishing the game folder.';

String readyText(int season) =>
    '${seasonName(season)} is converted and checked. You can play it from the '
    'main menu while ${seasonName(3 - season)} is converted.';

const waitingText = 'Waits for the episodes before it.';

/// The panel's text of [season]'s balance, which makes the game [saves]
/// bytes smaller in about [minutes], once the season's episodes are [done]
/// and before.
String balanceText(
  int season, {
  required int saves,
  required double minutes,
  required bool done,
}) {
  final what =
      'Lectern moves the files that the episodes of ${seasonName(season)} '
      'share into the season, so that each file is kept once. This makes the '
      'converted game about ${gb(saves)} smaller and takes about '
      '${minutes.round()} min.';
  return done
      ? '$what You can play ${seasonName(season)} again when it is done.'
      : '$what It starts once the episodes of ${seasonName(season)} are '
            'converted.';
}

/// The panel's text of a balance that waits for an episode of [season] in
/// play.
String holdingText(int season) =>
    'The episodes of ${seasonName(season)} are converted. Lectern balances '
    'their files once you stop playing ${seasonName(season)}, as the balance '
    'writes the files that the episode reads.';

/// The panel's text of Converting Now while [season]'s balance has done
/// [part] of its work.
String balancingText(int season, double part) =>
    'Balancing the files of ${seasonName(season)}: ${percentText(part)} '
    'done. You can play ${seasonName(season)} again when it is done.';

const balanceStoppedText =
    'The balance stopped. Choose Continue to run it again. The episodes '
    'converted so far are kept.';

const pauseText =
    'Stops after the current step. Continue picks up from there, even after '
    'the computer was restarted.';

/// The menu's sounds row's text while they convert and once they are done.
String soundsText(int season, {required bool done}) => done
    ? 'The pictures, texts, music and sounds of the main menu are converted '
          'from your games. The main menu opens with them while the episodes '
          'convert.'
    : 'Converting the pictures, texts, music and sounds of the main menu '
          'from ${seasonName(season)}, so the setup looks and sounds like the '
          'game.';

/// The Play row's description while no episode is converted yet.
const menuEarlyText =
    'The main menu opens while the conversion goes on. It lists every '
    'episode, and each one can be played once it is converted.';

/// The names of an overlay's steps, in their order.
const stepNames = {
  ConvertStep.read: 'Read from your game files',
  ConvertStep.story: 'Story and scenes converted',
  ConvertStep.graphics: 'Graphics prepared',
  ConvertStep.saved: 'Saved to the game folder',
};

/// The step in work in words, as the panel says it.
const _stepDoing = {
  ConvertStep.read: 'Reading your game files',
  ConvertStep.story: 'Converting the story and scenes',
  ConvertStep.graphics: 'Preparing the graphics',
  ConvertStep.saved: 'Saving to the game folder',
};

String _count(int n) => n < 1000
    ? '$n'
    : '${_count(n ~/ 1000)},${(n % 1000).toString().padLeft(3, '0')}';

/// The time that [p]'s step has taken at [at], null under a minute or when
/// unknown.
Duration? stepSpent(SetupPart p, DateTime? at) {
  final since = p.since;
  if (since == null || at == null) return null;
  final d = at.difference(since);
  return d.inMinutes < 1 ? null : d;
}

/// The panel's text of the part [p] of an episode of [season] in work, its
/// step in words with the items done and their total or the time it has
/// taken at [at]. [jesse] is `male` or `female` with female Jesse, else
/// null.
String stepText(
  SetupPart p, {
  required int season,
  String? jesse,
  DateTime? at,
}) {
  final doing =
      '${_stepDoing[p.step]}${jesse == null ? '' : ' for the $jesse Jesse'}';
  if (p.total > 0) {
    return '$doing: ${_count(p.done)} of ${_count(p.total)} done.';
  }
  final spent = stepSpent(p, at);
  final text = spent == null
      ? '$doing.'
      : '$doing, ${spentText(spent)} so far.';
  return p.step == ConvertStep.read && season == 2
      ? "$text This step also builds the episode's shaders and takes the "
            'longest.'
      : text;
}

const checksText =
    'Every episode opens and its files are up to date. The first scene of '
    'each season played for five seconds without an error.';

const fullCheckText =
    'Reads every file of the game folder and checks it. Takes about ten '
    'minutes.';

const _numberWords = {5: 'five', 8: 'eight'};

/// The panel's text of a season's size on the Ready tab.
String seasonSizeText(int season, int bytes, {required bool female}) =>
    'Its ${_numberWords[episodeCountOf(season)]} episodes'
    '${female ? ' for both Jesses' : ''} take ${gb(bytes)}.';
