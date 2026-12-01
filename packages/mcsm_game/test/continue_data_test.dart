@Tags(['slicedata'])
library;

import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:test/test.dart';

final _slice =
    Platform.environment['MCSM_EP101_SLICE'] ??
    convertedSlice('ep101', season: 's1');

/// Save/load spec R1–R2 on the episode slice: a new game's checkpoints reach
/// the disk through S1's own Save calls, and a new process continues from
/// them as the main menu's Continue does (SaveLoad_AutoLoad).
void main() {
  String q(GameSession s, String expr) {
    final r = s.lua.sm.doString('return tostring($expr)');
    return r.isEmpty ? '?' : r.first;
  }

  test('continue from the prologue autosave on disk, in a new session', () {
    final dir = Directory.systemTemp.createTempSync('mcsm_store');
    addTearDown(() => dir.deleteSync(recursive: true));
    final a =
        GameSession(_slice, timeSeed: fixedTimeSeed, store: UserStore(dir.path))
          ..bootEpisode('Minecraft101')
          ..controls.focused = true;
    while (a.runtime.time < 5) {
      a.tick(1 / 30);
    }
    expect(a.resources.saveGames.keys, contains('_saveslot1_autosave.bundle'));
    expect(
      File('${dir.path}/bundles/_saveslot1_autosave.bundle.json').existsSync(),
      isTrue,
      reason: 'the game Save()s its checkpoint bundle',
    );
    final b = GameSession(
      _slice,
      timeSeed: fixedTimeSeed,
      store: UserStore(dir.path),
    );
    expect(b.bootContinue('Minecraft101'), isTrue);
    b.controls.focused = true;
    for (var i = 0; i < 10; i++) {
      b.tick(1 / 30);
    }
    expect(b.currentScript, 'TheEnd.lua');
    expect(q(b, 'Game_GetLoaded()'), 'true');
    // A named save loads the same way (SaveLoad_Load).
    final c = GameSession(
      _slice,
      timeSeed: fixedTimeSeed,
      store: UserStore(dir.path),
    );
    expect(
      c.bootContinue('Minecraft101', save: '_saveslot1_autosave.bundle'),
      isTrue,
    );
    for (var i = 0; i < 10; i++) {
      c.tick(1 / 30);
    }
    expect(q(c, 'Game_GetLoaded()'), 'true');
    expect(
      GameSession(
        _slice,
        timeSeed: fixedTimeSeed,
        store: UserStore(dir.path),
      ).bootContinue('Minecraft101', save: 'nope.bundle'),
      isFalse,
    );
  }, skip: File('$_slice/manifest.json').existsSync() ? false : 'no slice');

  test('continue with an empty store starts a new game', () {
    final dir = Directory.systemTemp.createTempSync('mcsm_store');
    addTearDown(() => dir.deleteSync(recursive: true));
    final s = GameSession(
      _slice,
      timeSeed: fixedTimeSeed,
      store: UserStore(dir.path),
    );
    expect(s.bootContinue('Minecraft101'), isFalse);
    for (var i = 0; i < 10; i++) {
      s.tick(1 / 30);
    }
    expect(s.resources.saveGames.keys, contains('_saveslot1_autosave.bundle'));
  }, skip: File('$_slice/manifest.json').existsSync() ? false : 'no slice');

  test('a save into a store on disk sends its preview file to the player, '
      'a read-only store none', () {
    final dir = Directory.systemTemp.createTempSync('mcsm_store');
    addTearDown(() => dir.deleteSync(recursive: true));
    List<String> previews(UserStore store) {
      final s = GameSession(_slice, timeSeed: fixedTimeSeed, store: store)
        ..bootEpisode('Minecraft101')
        ..controls.focused = true;
      final x = FrameExtractor(s);
      final got = <String>[];
      x.extract();
      while (s.runtime.time < 5) {
        s.tick(1 / 30);
        got.addAll(x.extract().savePreviews);
      }
      return got;
    }

    expect(previews(UserStore(dir.path)), [
      UserStore.previewPath(dir.path, '_saveslot1_autosave.bundle'),
    ]);
    expect(previews(UserStore(dir.path, writable: false)), isEmpty);
  }, skip: File('$_slice/manifest.json').existsSync() ? false : 'no slice');
}
