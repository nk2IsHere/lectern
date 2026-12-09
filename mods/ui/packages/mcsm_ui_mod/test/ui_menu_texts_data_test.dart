@Tags(['slicedata'])
library;

import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_ui_mod/mcsm_ui_mod.dart';
import 'package:test/test.dart';

/// An S1 episode's stack finds the mod's S1 menu texts: a description of
/// each of S1's eight episodes under S2's node names.
void main() {
  final slice = convertedSlice('ep101_male');
  final repo = mcsmRepo();
  final skip = !Directory(slice).existsSync()
      ? 'no converted ep101'
      : repo == null || !File('$repo/mods/ui/s1/menu_texts.yml').existsSync()
      ? 'no mods/ui/s1/menu_texts.yml in the repository'
      : !File('$slice/../ui.yml').existsSync()
      ? 'the game folder does not point to the UI mod'
      : false;

  test("S1's episodes each have a description", () {
    final t = UiMenuTexts.of(slice);
    for (var n = 1; n <= 8; n++) {
      final d = t['episodes_descriptionEpisode$n'];
      expect(d, isNotNull, reason: 'episode $n');
      expect(d!.length, inInclusiveRange(80, 260), reason: 'episode $n');
      expect(d, isNot(contains('\n')), reason: 'episode $n');
    }
  }, skip: skip);
}
