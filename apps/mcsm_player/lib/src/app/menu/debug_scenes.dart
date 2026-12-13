// The Debug tab of an episode's More Options, which lists the buttons of
// the episode's shipped debug menu (DebugMenu_AddButton). Each is a scene of
// the episode that a press starts in a new playthrough, as the launcher's
// debug menu and `--menu-press=debug:<script>` start it.
import 'dart:isolate';

import 'package:mcsm_game/mcsm_game.dart' show DebugMenuEntry;
import 'package:mcsm_ui/mcsm_ui.dart';

import '../debug/saves.dart' show launcherData;
import 'game_catalog.dart';
import 'game_menu.dart';
import 'playthrough.dart' show nextFreeSlot;

/// The debug menus being read, by slice.
final _reading = <String>{};

/// The Debug tab of [e]'s More Options. The episode's debug menu is read
/// once on a worker isolate when the tab is first built, about a second.
UiSettingsTab debugScenesTab(GameMenuState m, CatalogEntry e) {
  final entries = m.debugMenus[e.path];
  final path = e.path;
  if (entries == null && _reading.add(path)) {
    readDebugMenu(path).then(
      (d) {
        _reading.remove(path);
        if (m.mounted) m.setDebugMenu(path, d);
      },
      onError: (Object error) {
        _reading.remove(path);
        if (m.mounted) m.setDebugMenu(path, const []);
      },
    );
  }
  return UiSettingsTab('debug', 'Debug', [
    if (entries == null)
      const UiSettingHeading('debug:reading', 'Loading the debug menu…')
    else if (entries.isEmpty)
      const UiSettingHeading('debug:none', 'This episode has no debug menu')
    else
      for (final (i, d) in debugMenuOrder(entries).indexed)
        if (d.script case final script?)
          UiSettingButton(
            'debug:$i',
            d.text,
            action: 'Start',
            onPressed: () => m.start(e, {
              'kind': 'debug',
              'script': script,
              'command': ?d.command,
              'slot': nextFreeSlot(m.widget.stores[e.season]),
            }),
            description:
                'Starts a new playthrough at this scene with the same setup '
                'as the game\'s own debug menu. Its script is '
                '${script.endsWith('.lua') ? script : '$script.lua'}.',
          )
        else
          UiSettingHeading('debug:$i', d.text),
  ]);
}

/// Reads the debug menu of the slice [path] on a worker isolate. The
/// closure that the isolate receives holds the path alone.
Future<List<DebugMenuEntry>> readDebugMenu(String path) =>
    Isolate.run(() => launcherData(path, null).debugMenu);

/// [entries] in the debug menu's reading order, down each column from the
/// left one.
List<DebugMenuEntry> debugMenuOrder(List<DebugMenuEntry> entries) => [
  ...entries,
]..sort((a, b) => a.column != b.column ? a.column - b.column : a.row - b.row);
