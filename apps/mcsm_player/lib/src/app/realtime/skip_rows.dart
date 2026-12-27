// The rows of the developer page's Skip tab. The episode's game points come
// first, the buttons of its shipped debug menu (DebugMenu_AddButton), and
// the slice's cutscene and environment chores follow behind one row.
import 'package:flutter/foundation.dart' show VoidCallback;
import 'package:mcsm_game/mcsm_game.dart' show DebugMenuEntry;
import 'package:mcsm_paths/mcsm_paths.dart' show sliceSeasonName;
import 'package:mcsm_ui/mcsm_ui.dart';

import '../launch/season_store.dart' show seasonStoreOf;
import '../menu/debug_scenes.dart' show debugMenuOrder, readDebugMenu;
import '../menu/playthrough.dart' show nextFreeSlot, testRunSlot;

final _points = <String, List<DebugMenuEntry>>{};
final _reading = <String>{};

/// The game points of the slice [slice] in the debug menu's order, or null
/// while they are read. The first call starts the read on a worker isolate
/// and [onRead] runs once the points are known. A failed read gives no
/// points and its error goes to [log].
List<DebugMenuEntry>? gamePointsOf(
  String slice,
  void Function() onRead, {
  void Function(String)? log,
}) {
  final known = _points[slice];
  if (known != null || !_reading.add(slice)) return known;
  readDebugMenu(slice)
      .then(
        debugMenuOrder,
        onError: (Object e) {
          log?.call('game points of $slice: $e');
          return const <DebugMenuEntry>[];
        },
      )
      .then((d) {
        _reading.remove(slice);
        _points[slice] = d;
        onRead();
      });
  return null;
}

/// The run's start at the game point [d], as the launcher starts a debug
/// menu button. With [newPlaythrough] the run plays in the first free save
/// slot of the store that [saves] gives for [slice], as the main menu's
/// Debug tab does. With [testRun] it plays in the slot of the test run.
Map<String, Object?> gamePointStart(
  DebugMenuEntry d, {
  required String slice,
  String? saves,
  bool newPlaythrough = false,
  bool testRun = false,
}) => {
  'kind': 'debug',
  'script': d.script,
  'command': ?d.command,
  if (testRun)
    'slot': testRunSlot
  else if (newPlaythrough)
    'slot': nextFreeSlot(seasonStoreOf(saves, sliceSeasonName(slice))),
};

/// The rows of the Skip tab. [points] are the game points, null while they
/// are read. [chores] are the slice's chore names, of which the cutscenes
/// (`*_cs_*`) and environments (`env_*`) show under their scenes. They show
/// at once when the episode has no game points and otherwise while
/// [animationsOpen]. [route] is the route row that Restart At replays.
List<UiSetting> skipRows({
  required List<DebugMenuEntry>? points,
  required List<String> chores,
  required bool animationsOpen,
  required VoidCallback onAnimations,
  required void Function(DebugMenuEntry) onPoint,
  required UiSetting route,
  required void Function(String chore) onSkip,
  required void Function(String chore) onRestartAt,
  bool newPlaythrough = false,
}) {
  final groups = <String, List<String>>{};
  for (final c in chores) {
    final cut = c.indexOf('_cs_');
    if (cut > 0) {
      (groups[c.substring(0, cut)] ??= []).add(c);
    } else if (c.startsWith('env_')) {
      (groups['Environment'] ??= []).add(c);
    }
  }
  final count = groups.values.fold(0, (n, g) => n + g.length);
  final animations = [route, ..._choreRows(groups, onSkip, onRestartAt)];
  if (points != null && points.isEmpty) return animations;
  return [
    const UiSettingHeading('points', 'Game Points'),
    if (points == null)
      const UiSettingHeading('points:reading', 'Loading the game points…')
    else
      for (final (i, d) in points.indexed)
        if (d.script case final script?)
          UiSettingButton(
            'point:$i',
            d.text,
            action: 'Start',
            onPressed: () => onPoint(d),
            description:
                'Starts the episode again at this point'
                '${newPlaythrough ? ' in a new playthrough' : ''} with the '
                'same setup as the game\'s own debug menu. Its script is '
                '${script.endsWith('.lua') ? script : '$script.lua'}.'
                '${d.command == null ? '' : '\n\n${d.command}'}',
          )
        else
          UiSettingHeading('point:$i', d.text),
    const UiSettingHeading('animationsHeading', 'Animations'),
    UiSettingButton(
      'animations',
      'By Scene',
      action: animationsOpen ? 'Hide' : 'Show',
      onPressed: onAnimations,
      description:
          'Shows or hides the slice\'s $count cutscene and environment '
          'animations under their scenes. A press on one plays the game fast '
          'until it starts.',
    ),
    if (animationsOpen) ...animations,
  ];
}

List<UiSetting> _choreRows(
  Map<String, List<String>> groups,
  void Function(String chore) onSkip,
  void Function(String chore) onRestartAt,
) => [
  for (final scene in groups.keys.toList()..sort()) ...[
    UiSettingHeading('scene:$scene', scene),
    for (final c in groups[scene]!..sort())
      UiSettingButton(
        'chore:$c',
        switch (c.indexOf('_cs_')) {
          final at when at > 0 => c.substring(at + 1),
          _ => c,
        },
        action: '',
        onPressed: () => onSkip(c),
        description:
            '$c\n\nPlays the game fast from now until this animation '
            'starts. Restart At starts the episode again and plays it '
            'fast up to this animation with the input chosen in Route.',
        actions: [UiRowAction('Restart At', () => onRestartAt(c))],
      ),
  ],
];
