// The look's editor as the tool beside the running game. The rows of the settings
// come from the mod's part beside the game (VibrantPlayer).
import 'package:flutter/widgets.dart' show Widget;
import 'package:mcsm_ui/mcsm_ui.dart';
import 'package:mcsm_vibrant_mod/mcsm_vibrant_mod.dart';

import 'editor/look_editor.dart';

class VibrantEditorTool extends UiSettingsExtension {
  @override
  Widget? tool(UiToolHost host) => switch (vibrantFolder()) {
    null => null,
    final folder => LookEditor(
      host: host,
      folder: '$folder/look',
      file: vibrantEditsFile(),
    ),
  };
}
