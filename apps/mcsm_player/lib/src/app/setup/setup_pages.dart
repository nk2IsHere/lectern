// The Game Setup screen as settings data, with the tabs Games, Game Folder,
// Conversion and Ready of the production design's setup, from the approved
// mockups.
import 'dart:math';

import 'package:flutter/widgets.dart';
import 'package:mcsm_paths/mcsm_paths.dart' show DeclaredOption;
import 'package:mcsm_setup/mcsm_setup.dart';
import 'package:mcsm_ui/mcsm_ui.dart';

import 'ready_popup.dart' show readyMessage;
import 'setup_data.dart';
import 'setup_estimate.dart';
import 'setup_progress.dart' show stepStart;
import 'setup_texts.dart';

/// The ids of the setup's tabs in their order.
const setupTabIds = ['games', 'folder', 'conversion', 'ready'];

/// The setup's answers to the rows of its tabs.
final class SetupActions {
  const SetupActions({
    required this.onTab,
    required this.onBack,
    this.onSearch,
    this.onNext,
    this.onChooseInstall,
    this.onPickInstall,
    this.onChooseFolder,
    this.onSeasons,
    this.onOption,
    this.onTasks,
    this.onStart,
    this.onPause,
    this.onContinue,
    this.onShowLog,
    this.onFullCheck,
    this.onChecks,
    this.onPlay,
  });

  final ValueChanged<int> onTab;
  final VoidCallback onBack;
  final VoidCallback? onSearch, onNext, onChooseFolder, onStart, onPause;
  final VoidCallback? onContinue, onShowLog, onFullCheck, onPlay;

  /// Runs the fast checks again.
  final VoidCallback? onChecks;

  /// Opens the system's folder picker for a season's install.
  final ValueChanged<int>? onChooseInstall;

  /// Takes the install of a season at an index of its found installs.
  final void Function(int season, int index)? onPickInstall;
  final ValueChanged<SetupSeasons>? onSeasons;

  /// Makes the overlays of an option of [setupOptions] in the conversion,
  /// or not.
  final void Function(String option, bool on)? onOption;

  /// Takes the parallel tasks, 0 for Auto.
  final ValueChanged<int>? onTasks;
}

/// The colours of the results in the panel's lists.
const setupPassed = Color(0xFF7BD86B),
    setupFailed = Color(0xFFFF6B5E),
    setupWaiting = Color(0xFF9A9A9A),
    setupWarning = Color(0xFFFFD866);

const _line = UiTextStyle(
  font: 'GameplayBodySmall',
  color: Color(0xFFDDDDDD),
  shadowHeight: 2,
  shadowColor: Color(0xFF000000),
);

/// A list of labels with their results, for a panel's example. A row of an
/// empty label and result is a gap.
WidgetBuilder setupList(List<(String, String, Color)> rows) =>
    (context) => Padding(
      padding: EdgeInsets.all(28 * UiScale.of(context)),
      // A font of taller lines than S2's shrinks the list into its box.
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.topLeft,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final (name, value, color) in rows)
              if (name.isEmpty && value.isEmpty)
                SizedBox(height: 14 * UiScale.of(context))
              else
                Padding(
                  padding: EdgeInsets.only(bottom: 14 * UiScale.of(context)),
                  child: Row(
                    children: [
                      UiText(
                        name,
                        style: _line,
                        align: UiAlign.left,
                        width: 420,
                      ),
                      UiText(
                        value,
                        style: _line.copyWith(color: color),
                        align: UiAlign.right,
                        width: 140,
                      ),
                    ],
                  ),
                ),
          ],
        ),
      ),
    );

(String, String, Color) _result(String label, CheckState? s) => switch (s) {
  CheckState.passed => (label, 'Passed', setupPassed),
  CheckState.warning => (label, 'Passed', setupWarning),
  CheckState.failed => (label, 'Failed', setupFailed),
  CheckState.notRun || null => (label, 'Not yet', setupWaiting),
};

/// The Game Setup screen of [s] with the tab [tab] shown and [focus] as
/// the row that takes the focus. [path] is the breadcrumb. The Conversion
/// tab shows the [volumes] rows.
UiSettingsPage setupPage(
  SetupState s,
  SetupActions a, {
  required int tab,
  String? focus,
  List<String> path = const ['Game Setup'],
  String? home,
  List<UiSetting> volumes = const [],
}) => UiSettingsPage(
  path: path,
  tab: tab,
  onTab: a.onTab,
  onBack: a.onBack,
  focus: focus,
  tabs: [
    UiSettingsTab('games', 'Games', gamesRows(s, a, home: home)),
    UiSettingsTab('folder', 'Game Folder', folderRows(s, a, home: home)),
    UiSettingsTab(
      'conversion',
      'Conversion',
      conversionRows(s, a, volumes: volumes),
    ),
    UiSettingsTab('ready', 'Ready', readyRows(s, a)),
  ],
);

/// The Games tab with a row per season, Search Again and Continue.
List<UiSetting> gamesRows(SetupState s, SetupActions a, {String? home}) => [
  for (final season in declaredSeasons()) _season(s, a, season, home),
  UiSettingButton(
    'search',
    'Search Again',
    action: 'Search',
    onPressed: a.onSearch ?? () {},
    disabled: s.searching ? 'Searching for the games.' : null,
    description: searchText,
  ),
  UiSettingButton(
    'next',
    'Continue',
    action: 'Next',
    onPressed: a.onNext ?? () {},
    disabled: s.usable.isEmpty ? nextDisabled : null,
    description: s.usable.isEmpty ? '' : nextText,
  ),
];

UiSetting _season(SetupState s, SetupActions a, int season, String? home) {
  final i = s.installs[season];
  final r = i?.report;
  final choose = [
    UiRowAction('Choose Folder', () => a.onChooseInstall?.call(season)),
  ];
  final example = r == null
      ? null
      : setupList([
          for (final (label, state) in installChecks(season, r))
            _result(label, state),
        ]);
  final found = i?.found ?? const [];
  if (found.length > 1) {
    // One value per install found, then Choose Folder, which opens the
    // folder picker. The panel gives the install's folder.
    final index = found.indexWhere((c) => c.dir == r?.dir);
    final names = [for (final c in found) 'Found in ${c.store.label}'];
    return UiSettingChoice(
      seasonIdOf(season),
      seasonName(season),
      values: [
        for (final (k, n) in names.indexed)
          names.where((m) => m == n).length > 1 ? '$n (${k + 1})' : n,
        'Choose Folder',
      ],
      index: index < 0 ? found.length : index,
      onChanged: (k) => k == found.length
          ? a.onChooseInstall?.call(season)
          : a.onPickInstall?.call(season, k),
      alwaysDropdown: true,
      description: installText(season, i, home: home),
      example: example,
    );
  }
  return UiSettingButton(
    seasonIdOf(season),
    seasonName(season),
    action: installValue(i),
    plain: true,
    onPressed: () => a.onChooseInstall?.call(season),
    actions: choose,
    description: installText(season, i, home: home),
    example: example,
  );
}

/// The options of [setupOptions] that [s] makes, in their order.
List<String> chosenOptions(SetupState s) => [
  for (final o in setupOptions())
    if (s.chosenOptions.contains(o.option)) o.option,
];

/// The space of the conversion of [s]'s chosen seasons. Returns the
/// converted episodes after their seasons' balance, the part of each
/// option's overlays, the most that the conversion uses from now on with
/// [SetupState.jobs] runs at once ([spaceNeed]) and the staging part of it.
/// A conversion begun counts what it still makes and balances. [balance]
/// is the most that the balance of one of its seasons holds beside the
/// game folder.
({
  int episodes,
  Map<DeclaredOption, int> options,
  int peak,
  int staging,
  int balance,
})
setupSpace(SetupState s) {
  final chosen = chosenOptions(s);
  var episodes = 0, balance = 0;
  final options = {for (final o in setupOptions()) o: 0};
  for (final season in s.chosen) {
    episodes += optionEstimate(season).balancedBytes!;
    for (final o in chosen) {
      options[setupOption(o)] =
          options[setupOption(o)]! + optionEstimate(season, o).balancedBytes!;
    }
    balance = max(balance, balancePeakOf(season, options: chosen));
  }
  final begun = s.conversion.started && s.conversion.episodes.isNotEmpty;
  final plan = begun
      ? s.conversion.episodes
      : episodesOf(s.chosen, options: chosen);
  final balances = begun ? s.conversion.balances : null;
  return (
    episodes: episodes,
    options: options,
    peak: spaceNeed(plan, jobs: s.jobs, balances: balances),
    staging: spaceOf(plan, jobs: s.jobs, balances: balances).staging,
    balance: balance,
  );
}

/// The Game Folder tab with the place, the space and the choices.
List<UiSetting> folderRows(SetupState s, SetupActions a, {String? home}) {
  final space = setupSpace(s);
  final need = space.episodes + space.options.values.fold(0, (a, b) => a + b);
  final both = s.usable.length == 2;
  // The row of an option gives the bytes of its overlays of every season
  // installed, else of the chosen ones.
  int every(DeclaredOption o) => s.usable.length == 2
      ? [
          for (final season in s.usable)
            optionEstimate(season, o.option).balancedBytes!,
        ].fold(0, (a, b) => a + b)
      : space.options[o]!;
  final converting = s.conversion.running;
  return [
    UiSettingButton(
      'where',
      'Location',
      action: shortPath(s.folder, home: home),
      plain: true,
      onPressed: a.onChooseFolder ?? () {},
      actions: [UiRowAction('Choose Folder', a.onChooseFolder ?? () {})],
      description: locationText(shortPath(s.folder, home: home)),
      disabled: converting ? _converting : null,
    ),
    UiSettingInfo(
      'free',
      'Free Space',
      value: s.freeBytes == null ? '' : gb(s.freeBytes!),
      description: freeText,
    ),
    UiSettingInfo(
      'need',
      'Space Needed',
      value: gb(need),
      description: neededText(space.episodes, space.options),
    ),
    UiSettingInfo(
      'peak',
      'Space While Converting',
      value: gb(space.peak),
      description: peakText(
        space.staging,
        space.balance,
        begun: s.conversion.started,
      ),
    ),
    UiSettingChoice(
      'seasons',
      'Seasons',
      values: both
          ? [for (final v in SetupSeasons.values) v.label]
          : [s.usable.isEmpty ? 'None' : seasonName(s.usable.first)],
      index: both ? s.seasons.index : 0,
      onChanged: (i) => both ? a.onSeasons?.call(SetupSeasons.values[i]) : null,
      description: seasonsText,
      disabled: both ? (converting ? _converting : null) : _oneSeason(s),
    ),
    for (final o in setupOptions())
      if (o.optional)
        UiSettingCheck(
          o.option,
          o.label,
          value: s.chosenOptions.contains(o.option),
          onChanged: (v) => a.onOption?.call(o.option, v),
          description: optionText(o, every(o)),
          disabled: converting ? _converting : null,
        ),
    UiSettingChoice(
      'jobs',
      'Parallel Tasks',
      values: const ['Auto', '1', '2', '4', '8'],
      index: switch (s.tasks) {
        1 => 1,
        2 => 2,
        4 => 3,
        8 => 4,
        _ => 0,
      },
      onChanged: (i) => a.onTasks?.call(const [0, 1, 2, 4, 8][i]),
      alwaysDropdown: true,
      description: tasksText(s.autoTasks, s.cores, s.freeMemoryGb),
    ),
    UiSettingButton(
      'start',
      'Convert the Game',
      action: 'Start',
      onPressed: a.onStart ?? () {},
      description: s.chosen.isEmpty ? '' : convertText(s.chosen),
      disabled: s.chosen.isEmpty
          ? nextDisabled
          : converting
          ? _converting
          : null,
    ),
  ];
}

const _converting = 'Available when the conversion is paused.';

String? _oneSeason(SetupState s) => s.usable.isEmpty
    ? nextDisabled
    : 'Only ${seasonName(s.usable.first)} is installed.';

/// The Conversion tab with the progress, the overlays in work, the menu's
/// sounds, the [volumes] rows, a row per episode by season and Pause.
List<UiSetting> conversionRows(
  SetupState s,
  SetupActions a, {
  List<UiSetting> volumes = const [],
}) {
  final c = s.conversion;
  final made = c.madeOptions;
  final rows = <UiSetting>[
    UiSettingInfo(
      'all',
      'Progress',
      value: percentText(c.progress),
      description: c.started
          ? progressText(
              episodes: c.episodes.length,
              made: c.episodes.where((e) => e.base.isDone).length,
              options: {
                for (final o in made)
                  setupOption(o): c.episodes
                      .where((e) => e.options[o]?.isDone ?? false)
                      .length,
              },
              spent: c.spent,
            )
          : '',
    ),
    UiSettingInfo(
      'left',
      'Time Left',
      value: !c.running && c.started && !c.finished
          ? (c.paused ? 'Paused' : 'Stopped')
          : (c.left == null ? '' : leftText(c.left!)),
      description: leftDescription(measured: c.measured),
    ),
    if (c.running) _now(c),
    UiSettingInfo(
      'sounds',
      'Main Menu',
      value: switch (c.sounds) {
        ConvertState.done => 'Done',
        ConvertState.converting =>
          'Converting ${c.soundsDone} of ${c.soundsTotal}',
        ConvertState.stopped => 'Stopped',
        ConvertState.waiting => 'Waiting',
      },
      description: soundsText(
        c.soundsSeason,
        done: c.sounds == ConvertState.done,
      ),
    ),
    ...volumes,
  ];
  // Before the start, the episodes of the chosen seasons wait.
  final episodes = c.episodes.isNotEmpty
      ? c.episodes
      : [for (final e in plannedEpisodes(s.chosen)) SetupEpisode(e)];
  for (final season in declaredSeasons()) {
    final of = episodes.where((e) => e.season == season).toList();
    if (of.isEmpty) continue;
    if (c.seasonReady(season)) {
      rows.add(
        UiSettingInfo(
          seasonIdOf(season),
          seasonName(season),
          value: 'Ready to play',
          description: readyText(season),
        ),
      );
      continue;
    }
    // A season whose episodes are made shows its balance alone.
    if (c.seasonDone(season)) {
      rows.add(_balance(season, c, a, label: seasonName(season)));
      continue;
    }
    rows.add(UiSettingHeading('h$season', seasonName(season)));
    for (final e in of) {
      rows.add(_episode(e, c, a));
    }
    if (c.balances.containsKey(season)) {
      rows.add(_balance(season, c, a, label: 'Balance'));
    }
  }
  if (c.started && !c.finished) {
    rows.add(
      c.running
          ? UiSettingButton(
              'pause',
              'Pause',
              action: 'Pause',
              onPressed: a.onPause ?? () {},
              actions: [UiRowAction('Show Log', a.onShowLog ?? () {})],
              description: pauseText,
            )
          : UiSettingButton(
              'continue',
              'Continue',
              action: 'Continue',
              onPressed: a.onContinue ?? () {},
              actions: [UiRowAction('Show Log', a.onShowLog ?? () {})],
              description: pauseText,
            ),
    );
  }
  // The first start's way to the main menu once a first episode plays or
  // the menu's files of a season in work are made.
  if (a.onPlay case final play? when !c.finished) {
    rows.add(
      UiSettingButton(
        'play',
        'Play',
        action: 'Main Menu',
        onPressed: play,
        description: c.playable.isEmpty
            ? menuEarlyText
            : readyMessage(c.playable),
      ),
    );
  }
  return rows;
}

/// The row of [season]'s balance in [c] with [label].
UiSetting _balance(
  int season,
  SetupConversion c,
  SetupActions a, {
  required String label,
}) {
  final b = c.balances[season] ?? const SetupPart();
  final made = c.madeOptions;
  if (b.state == ConvertState.stopped) {
    return UiSettingButton(
      'b$season',
      label,
      action: 'Stopped',
      plain: true,
      onPressed: a.onContinue ?? () {},
      actions: [
        UiRowAction('Continue', a.onContinue ?? () {}),
        UiRowAction('Show Log', a.onShowLog ?? () {}),
      ],
      description: c.balanceStop ?? balanceStoppedText,
    );
  }
  final saves = seasonBytesOf(season, options: made);
  return UiSettingInfo(
    'b$season',
    label,
    value: switch (b.state) {
      _ when c.holding == season => 'Waits for Play',
      ConvertState.converting when !c.running => 'Paused',
      ConvertState.converting => 'Balancing ${percentText(b.progress)}',
      ConvertState.done => 'Done',
      _ => 'Waiting',
    },
    description: c.holding == season
        ? holdingText(season)
        : balanceText(
            season,
            saves: saves.before - saves.after,
            minutes: balanceMinutesOf(season, options: made),
            done: c.seasonDone(season),
          ),
  );
}

/// The overlays in work of the running conversion [c], each a part of an
/// episode with the option whose overlay it makes, the episode's own
/// option for its own overlay, while the conversion makes options.
List<(SetupEpisode, SetupPart, DeclaredOption?)> _working(SetupConversion c) {
  final made = c.madeOptions;
  final base = made.isEmpty ? null : baseOf(setupOption(made.first));
  return [
    for (final e in c.episodes)
      for (final (p, option) in [
        (e.base, base),
        for (final MapEntry(:key, :value) in e.options.entries)
          (value, setupOption(key)),
      ])
        if (p.state == ConvertState.converting) (e, p, option),
  ];
}

/// The row of the overlays in work, near the top of the tab while the
/// episodes' rows may be out of view.
UiSettingInfo _now(SetupConversion c) {
  final work = _working(c);
  final balancing = [
    for (final MapEntry(:key, :value) in c.balances.entries)
      if (value.state == ConvertState.converting) (key, value),
  ].firstOrNull;
  if (work.isEmpty && balancing != null) {
    final (season, b) = balancing;
    return UiSettingInfo(
      'now',
      'Converting Now',
      value: seasonName(season),
      description: balancingText(season, b.progress),
    );
  }
  if (work.isEmpty) {
    final value = c.finished || c.episodes.every((e) => e.playable)
        ? 'Finishing'
        : c.made == 0
        ? 'Starting'
        : '';
    return UiSettingInfo(
      'now',
      'Converting Now',
      value: value,
      description: switch (value) {
        'Finishing' => finishingText,
        'Starting' => startingText,
        _ => '',
      },
    );
  }
  final (e, p, option) = work.first;
  return UiSettingInfo(
    'now',
    'Converting Now',
    value: work.length == 1 ? episodeName(e) : '${work.length} episodes',
    description: work.length == 1
        ? stepText(p, season: e.season, option: option, at: c.at)
        : severalText(work.length),
    example: setupList([
      for (final (e, p, option) in work)
        (
          '${episodeName(e)}${option == null ? '' : ', ${option.option}'}',
          // A step without a count shows its time until its first line.
          switch (stepSpent(p, c.at)) {
            final d? when p.progress == stepStart[p.step] => spentText(d),
            _ => percentText(p.progress),
          },
          setupWarning,
        ),
      if (balancing case (final season, final b))
        (
          '${seasonName(season)}, balance',
          percentText(b.progress),
          setupWarning,
        ),
    ]),
  );
}

/// The result of an overlay's part in an episode's list.
(String, String, Color) _part(
  String label,
  SetupPart p, {
  bool paused = false,
}) => switch (p.state) {
  ConvertState.done => (label, 'Done', setupPassed),
  ConvertState.converting when paused => (label, 'Paused', setupWaiting),
  ConvertState.converting => (label, percentText(p.progress), setupWarning),
  ConvertState.stopped => (label, 'Stopped', setupFailed),
  ConvertState.waiting => (label, 'Waiting', setupWaiting),
};

/// The steps of the part [p] in work, each done, in work or waiting.
List<(String, String, Color)> _steps(
  SetupPart p,
  DateTime? at, {
  bool paused = false,
}) => [
  for (final st in ConvertStep.values)
    if (st.index < p.step.index)
      (stepNames[st]!, 'Done', setupPassed)
    else if (st != p.step)
      (stepNames[st]!, 'Waiting', setupWaiting)
    else if (p.state == ConvertState.stopped)
      (stepNames[st]!, 'Stopped', setupFailed)
    else if (paused)
      (stepNames[st]!, 'Paused', setupWaiting)
    else
      (
        stepNames[st]!,
        p.total > 0
            ? '${(p.done * 100 / p.total).floor()} %'
            : switch (stepSpent(p, at)) {
                final d? => spentText(d),
                null => 'Started',
              },
        setupWarning,
      ),
];

UiSetting _episode(SetupEpisode e, SetupConversion c, SetupActions a) {
  final id = e.overlay, label = 'Episode ${e.number}';
  final paused = !c.running;
  final options = [
    for (final MapEntry(:key, :value) in e.options.entries)
      (setupOption(key), value),
  ];
  final base = options.isEmpty ? null : baseOf(options.first.$1);
  final active = e.active;
  // With options the list has a line for the episode's own overlay and for
  // each option's, then the steps of the one in work.
  final list = [
    if (base != null) ...[
      _part(base.label, e.base, paused: paused),
      for (final (o, p) in options) _part(o.label, p, paused: paused),
      if (active != null) ('', '', setupWaiting),
    ],
    if (active != null)
      ..._steps(active, c.at, paused: paused)
    else if (base == null && e.base.isDone)
      for (final st in ConvertStep.values)
        (stepNames[st]!, 'Done', setupPassed),
  ];
  final baseActive =
      e.base.state == ConvertState.converting ||
      e.base.state == ConvertState.stopped;
  // The option whose overlay the part in work makes.
  final option = base == null
      ? null
      : baseActive
      ? base
      : options.where((x) => identical(x.$2, active)).firstOrNull?.$1;
  final converting = active?.state == ConvertState.converting;
  final value = switch (e.state) {
    ConvertState.done => 'Done',
    ConvertState.stopped => 'Stopped',
    _ when converting && paused => 'Paused',
    _ when base == null || !e.base.isDone =>
      converting ? 'Converting ${percentText(active!.progress)}' : 'Waiting',
    _ =>
      '${base.label} done, ${[for (final (o, p) in options)
        if (!p.isDone) '${o.option} ${identical(p, active) && converting ? percentText(p.progress) : 'waiting'}'].join(', ')}',
  };
  final description = switch (e.state) {
    ConvertState.done => '',
    ConvertState.stopped => e.message ?? '',
    _ when converting => [
      if (option != null && option != base) playableText(base!),
      stepText(active!, season: e.season, option: option, at: c.at),
    ].join(' '),
    _ when e.base.isDone => laterText([for (final (o, _) in options) o]),
    _ => waitingText,
  };
  if (e.state == ConvertState.stopped) {
    return UiSettingButton(
      id,
      label,
      action: 'Stopped',
      plain: true,
      onPressed: a.onContinue ?? () {},
      actions: [
        UiRowAction('Continue', a.onContinue ?? () {}),
        UiRowAction('Show Log', a.onShowLog ?? () {}),
      ],
      description: description,
      example: setupList(list),
    );
  }
  return UiSettingInfo(
    id,
    label,
    value: value,
    description: description,
    example: list.isEmpty ? null : setupList(list),
  );
}

/// The Ready tab with the checks, each season's size, Full Check and Play.
List<UiSetting> readyRows(SetupState s, SetupActions a) {
  // The seasons in the game folder once the checks read it, else the ones
  // that the conversion makes.
  final seasons = s.seasonBytes.isNotEmpty
      ? (s.seasonBytes.keys.toList()..sort())
      : s.chosen;
  final c = s.checks;
  final fast = ReadyCheck.values.where((k) => k != ReadyCheck.full);
  final shown = fast.where((k) => k.season == 0 || seasons.contains(k.season));
  final ran = shown.where((k) => c[k] != null);
  final failed = ran.any((k) => c[k] == CheckState.failed);
  final value = ran.isEmpty
      ? 'Not yet'
      : failed
      ? 'Failed'
      : ran.length == shown.length
      ? 'All passed'
      : 'Checking';
  return [
    UiSettingButton(
      'checks',
      'Checks',
      action: value,
      plain: true,
      onPressed: a.onChecks ?? () {},
      description: checksText,
      example: setupList([
        for (final k in [...shown, ReadyCheck.full]) _result(k.label, c[k]),
      ]),
    ),
    for (final season in seasons)
      UiSettingInfo(
        seasonIdOf(season),
        seasonName(season),
        value: s.seasonBytes[season] == null ? '' : gb(s.seasonBytes[season]!),
        description: s.seasonBytes[season] == null
            ? ''
            : seasonSizeText(
                season,
                s.seasonBytes[season]!,
                options: [for (final o in chosenOptions(s)) setupOption(o)],
              ),
      ),
    UiSettingButton(
      'full',
      'Full Check',
      action: switch (c[ReadyCheck.full]) {
        _ when s.fullChecking => 'Checking',
        CheckState.passed => 'Passed',
        CheckState.failed => 'Failed',
        _ => 'Run',
      },
      onPressed: a.onFullCheck ?? () {},
      description: fullCheckText,
      disabled: s.conversion.playable.isEmpty ? _notPlayable : null,
    ),
    UiSettingButton(
      'play',
      'Play',
      action: 'Main Menu',
      onPressed: a.onPlay ?? () {},
      disabled: s.conversion.playable.isEmpty ? _notPlayable : null,
    ),
  ];
}

const _notPlayable =
    'Available when the first episode of a season is converted.';
