@Tags(['slicedata'])
library;

import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:test/test.dart';

final _slice =
    Platform.environment['MCSM_EP101_SLICE'] ??
    mcsmPath('converted/s1/slices/ep101');

/// A debug save's game save of the moment (save/load spec R4, the fallback
/// when a route no longer replays): SaveGameToBundle into its own store,
/// then LoadGame of it in a new session reruns the scene loaded.
void main() {
  test('a moment saved to its own store loads back as LoadGame does', () {
    final dir = Directory.systemTemp.createTempSync('mcsm_moment');
    addTearDown(() => dir.deleteSync(recursive: true));
    final a = GameSession(_slice, timeSeed: fixedTimeSeed)
      ..bootDebugEntry('Minecraft101', 'Wilderness', null)
      ..controls.focused = true;
    for (var i = 0; i < 300; i++) {
      a.tick(1 / 30);
    }
    final before = {...a.resources.bundles.keys};
    a.saveMoment(UserStore(dir.path));
    expect(
      a.resources.bundles.keys.toSet(),
      before,
      reason: 'the live store is untouched',
    );
    expect(
      File('${dir.path}/bundles/_mcsm_moment.bundle.json').existsSync(),
      isTrue,
    );
    final b = GameSession(
      _slice,
      timeSeed: fixedTimeSeed,
      store: UserStore(dir.path, writable: false),
    );
    expect(b.bootLoadGame('Minecraft101', '_mcsm_moment.bundle'), isTrue);
    b.controls.focused = true;
    for (var i = 0; i < 60; i++) {
      b.tick(1 / 30);
    }
    expect(b.currentScript, 'Wilderness.lua');
    expect(
      b.lua.sm.doString('return tostring(Game_GetLoaded())').first,
      'true',
    );
  }, skip: File('$_slice/manifest.json').existsSync() ? false : 'no slice');
}
