@Tags(['gamedata'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:test/test.dart';

/// The re-sliced treehouse (4d-2): the input maps, the reticle and pause-menu
/// scenes, and the Lua-named animations.
final _slice =
    Platform.environment['MCSM_SLICE'] ??
    convertedSlice('adv_forestTreehouse', season: 's1');

void main() {
  final skip = File('$_slice/manifest.json').existsSync()
      ? false
      : 'no slice at $_slice';

  test(
    'the slice carries the mount\'s input maps, ui_reticle, the pause menu and Lua-named clips',
    () {
      final imaps = sliceListing(
        _slice,
        'json/imap',
      ).where((f) => f.path.endsWith('.imap.json')).toList();
      expect(imaps, hasLength(28));
      final dialog =
          jsonDecode(
                File(
                  sliceFile(_slice, 'json/imap/Dialog.imap.json'),
                ).readAsStringSync(),
              )
              as Map;
      final events = ((dialog['root'] as Map)['mMappedEvents'] as List)
          .cast<Map>();
      expect(
        events
            .where((e) => e['mInputCode'] == 0x330 && e['mEvent'] == 1)
            .map((e) => e['mScriptFunction']),
        ['Dialog_OnMouseL'],
      );
      // Added scenes are records and manifest scenes (only the game scene has
      // an .fscene).
      final manifest =
          jsonDecode(File('$_slice/manifest.json').readAsStringSync()) as Map;
      final scenes = [
        for (final s in manifest['scenes'] as List) (s as Map)['name'],
      ];
      for (final s in ['ui_reticle', 'ui_menuPause', 'ui_bgMusic_menuPause']) {
        expect(
          File(sliceFile(_slice, 'json/scene/$s.scene.json')).existsSync(),
          isTrue,
          reason: s,
        );
        expect(scenes, contains('$s.scene'));
      }
      final clip =
          jsonDecode(
                File(
                  sliceFile(
                    _slice,
                    'animations/_props/ui_action_arrowCurved.json',
                  ),
                ).readAsStringSync(),
              )
              as Map;
      expect(clip['length'], greaterThan(0));
    },
    skip: skip,
  );
}
