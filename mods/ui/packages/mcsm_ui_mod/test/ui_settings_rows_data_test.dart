@Tags(['slicedata'])
library;

import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_ui_mod/mcsm_ui_mod.dart';
import 'package:test/test.dart';

/// An episode's stack of each season finds the mod's rows of that season:
/// Mouse Sensitivity on the Controls page.
void main() {
  final repo = mcsmRepo();
  for (final slice in ['ep101', 'ep201']) {
    final dir = convertedSlice(slice);
    final skip = !Directory(dir).existsSync()
        ? 'no converted $slice'
        : repo == null ||
              !File('$repo/mods/ui/s1/${UiSettingsRows.file}').existsSync()
        ? 'no settings rows of the UI mod in the repository'
        : !File('$dir/../ui.yml').existsSync()
        ? 'the game folder does not point to the UI mod'
        : false;
    test("$slice's season puts Mouse Sensitivity on Controls", () {
      final rows = UiSettingsRows.of(dir);
      expect(
        [for (final r in rows) (r.page, r.option, r.after)],
        [('ui_menuControls', 'mouseSensitivity', null)],
      );
    }, skip: skip);
  }
}
