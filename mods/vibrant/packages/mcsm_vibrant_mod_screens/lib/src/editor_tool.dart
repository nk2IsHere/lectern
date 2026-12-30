// The old editor of the look, beside the one that the mod gives itself (LookTool).
import 'package:flutter/widgets.dart' show Widget;
import 'package:mcsm_ui/mcsm_ui.dart';
import 'package:mcsm_vibrant_mod/mcsm_vibrant_mod.dart';

import 'editor/look_editor.dart';

class VibrantEditorTool extends UiSettingsExtension {
  @override
  String get toolTitle => 'Old Look Editor';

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
