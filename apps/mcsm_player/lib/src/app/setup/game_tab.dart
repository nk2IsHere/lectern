// The tab Game of the main menu's Settings with the player's version, its
// updates, the installs, the game folder, the import of episodes from
// another computer and a row of each optional option's episodes, such as the
// female Jesse's.
import 'dart:async';

import 'package:file_selector/file_selector.dart';
import 'package:mcsm_game/mcsm_game.dart' show playerBuildVersion;
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_ui/mcsm_ui.dart';

import '../menu/game_catalog.dart';
import '../update/update_rows.dart';
import '../update/updater.dart';
import 'setup_controller.dart';
import 'setup_declared.dart';
import 'setup_import.dart';
import 'setup_texts.dart';
import 'setup_update.dart';

/// The overlays to update of each catalog that the menu read, listed once
/// per read of the game folder.
final _pendingOf = Expando<List<String>>();

/// The menu's page of the Game Setup, which the tab Game opens.
const setupMenuPage = 'setup';

/// The rows of the tab Game over the game folder's [catalog]. [open] shows
/// the Game Setup's tab of that index. [pending] holds the overlays to
/// update, by default those of the game folder ([overlaysToUpdate]).
/// [confirm] asks before a removal. [tool] is the `mcsm` tool that an
/// option's row runs, by default the player's own.
UiSettingsTab gameTab(
  Map<int, List<CatalogEntry>> catalog, {
  required void Function(int tab) open,
  required SetupController setup,
  required void Function(String header, String message, void Function() ok)
  confirm,
  String? home,
  Updater? updater,
  bool checkOn = true,
  void Function(bool on)? onCheckOn,
  void Function()? quit,
  List<String>? pending,
  Future<List<String>> Function()? pickFolders,
  String? tool,
}) {
  final episodes = [
    for (final l in catalog.values)
      for (final e in l)
        if (e.isEpisode) e,
  ];
  final seasons = {for (final e in episodes) e.season}.toList()..sort();
  // The bytes of an option's overlays of the seasons in the game folder.
  int bytesOf(DeclaredOption o) => [
    for (final s in seasons) optionEstimate(s, o.option).balancedBytes!,
  ].fold(0, (a, b) => a + b);
  // One row of each optional option that the setup makes, with its label.
  final optional = [
    for (final o in setupOptions())
      if (o.optional) o,
  ];
  return UiSettingsTab('game', 'Game', [
    const UiSettingInfo('version', 'Version', value: playerBuildVersion),
    if (updater != null)
      ...updateRows(
        updater,
        checkOn: checkOn,
        onCheckOn: onCheckOn ?? (_) {},
        game: gameDir(),
        quit: quit ?? () {},
      ),
    UiSettingButton(
      'installs',
      'Installed Games',
      action: 'Change',
      onPressed: () => open(0),
      description: seasons.length == declaredSeasons().length
          ? 'Shows the games installed on this computer and their checks.'
          : 'Shows the games installed on this computer and their checks. '
                'Add ${[for (final s in declaredSeasons())
                  if (!seasons.contains(s)) seasonName(s)].join(' and ')} from there.',
    ),
    gameFolderRow(
      pending: pending ?? (_pendingOf[catalog] ??= overlaysToUpdate(gameDir())),
      update: setup.update,
      running: setup.updating,
      onUpdate: () => unawaited(setup.updateGameFolder()),
      onShow: () => open(3),
      conversion: setup.state.conversion,
      onConversion: () => open(2),
      description:
          'Lectern keeps the converted game in '
          '${shortPath(gameDir(), home: home)}.',
    ),
    importRow(
      p: setup.imports,
      running: setup.importing,
      onChoose: () => unawaited(() async {
        final folders = await (pickFolders ?? _pickFolders)();
        if (folders.isNotEmpty) await setup.importEpisodes(folders);
      }()),
      onShowLog: () => unawaited(setup.showLog()),
      busy: setup.importing || !setup.toolRunning
          ? null
          : setup.updating
          ? 'Lectern is updating the game folder. Import episodes when that '
                'is done.'
          : 'Lectern is converting the game. Import episodes when that is '
                'done.',
    ),
    for (final o in optional)
      if (episodes.any((e) => e.holds(o.option)))
        UiSettingButton(
          o.option,
          o.label,
          action: 'Remove',
          onPressed: () => confirm(
            'Remove ${o.label}',
            'Lectern deletes the episodes for ${optionWords(o)} and frees '
                'about ${gb(bytesOf(o))}. The other episodes stay as they '
                'are.',
            () => unawaited(setup.removeOption(o.option, tool: tool)),
          ),
          description:
              'Removes the episodes for ${optionWords(o)} and frees about '
              '${gb(bytesOf(o))}.',
        )
      else
        UiSettingButton(
          o.option,
          o.label,
          action: 'Add',
          onPressed: () => open(setup.addOption(o.option, tool: tool) ? 2 : 1),
          description: optionText(o, bytesOf(o)),
        ),
  ]);
}

Future<List<String>> _pickFolders() async => [
  ...(await getDirectoryPaths(confirmButtonText: 'Import')).nonNulls,
];
