// The controls diagram of the main menu's Controls page: the season's own
// ui_diagram scene, read by its Lua in the menu's thrown-away session
// (menu_service.dart) and drawn as the in-game menus draw their scenes, for
// the keyboard and mouse or for a controller by the device in use.
import 'package:flutter/widgets.dart';
import 'package:mcsm_ui/mcsm_ui.dart';
import 'package:mcsm_ui_mod_screens/mcsm_ui_mod_screens.dart' show menuScreen;
import 'package:prismarine_ui/prismarine_ui.dart' show UiReplica;

import 'game_menu.dart';

/// The diagrams read by the session, by the bytes they came in.
final _replicas = Expando<UiReplica>();

/// The diagram of the device in use, over the page's room.
Widget controlsDiagram(GameMenuState m) {
  final bytes = m.seasons[2]?.diagrams ?? m.seasons[1]?.diagrams;
  if (bytes == null) return const SizedBox.shrink();
  final ui = _replicas[bytes] ??= UiReplica()..apply(bytes);
  return Builder(
    builder: (context) {
      final screen =
          ui.screens[UiActiveInput.of(context).pad
              ? 'diagram:pad'
              : 'diagram:kbm'];
      if (screen == null) return const SizedBox.shrink();
      return LayoutBuilder(
        builder: (context, c) => menuScreen(
          UiScreenContext(
            screen,
            (_) {},
            units: UiUnits(Offset.zero & c.biggest),
            season: UiTheme.of(context).assets.root,
          ),
        ),
      );
    },
  );
}
