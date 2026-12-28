@Tags(['slicedata'])
library;

import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:test/test.dart';

final _slice =
    Platform.environment['MCSM_EP101_SLICE'] ??
    convertedSlice('ep101_male', season: 's1');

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
  }, skip: SliceOverlays.playable(_slice) ? false : 'no slice');

  test('a copy of a playthrough goes on from a save that the game wrote '
      'over', () async {
    final dir = Directory.systemTemp.createTempSync('mcsm_store');
    addTearDown(() => dir.deleteSync(recursive: true));
    GameSession session() =>
        GameSession(_slice, timeSeed: fixedTimeSeed, store: UserStore(dir.path))
          ..controls.focused = true;
    final a = session()..bootEpisode('Minecraft101');
    void play(GameSession s, double to) {
      while (s.runtime.time < to) {
        s.tick(1 / 30);
      }
    }

    // The game's own checkpoint, whose dialog the save only names.
    void saveAgain(GameSession s) => s.lua.sm.doString(
      'ThreadStart(function() SaveLoad_Checkpoint("again.dlog", "1") end)',
    );
    play(a, 5);
    saveAgain(a);
    play(a, 8);
    const slot = 'saveslot1.bundle';
    for (var i = 0; i < 100 && slotSaves(dir.path, slot).length < 2; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    final saves = slotSaves(dir.path, slot);
    expect(saves.keys, unorderedEquals([1, 2]));
    expect(saves[1]!.bundle, isNull);
    expect(saves[2]!.bundle, '_saveslot1_autosave.bundle');

    String text(String name) =>
        File(UserStore.bundlePath(dir.path, name)).readAsStringSync();
    final before = text(slot);
    final save = copyPlaythrough(
      dir.path,
      from: slot,
      to: 'saveslot2.bundle',
      save: 1,
    );
    expect(save, '_saveslot2_autosave.bundle');
    expect(text(slot), before);
    expect(slotSaves(dir.path, 'saveslot2.bundle').keys, [1]);
    final b = session();
    b.bootSlot = 'saveslot2.bundle';
    expect(b.bootContinue('Minecraft101', save: save), isTrue);
    play(b, b.runtime.time + 0.5);
    expect(q(b, 'Game_GetLoaded()'), 'true');
    expect(q(b, 'SaveLoad_GetSlotValue("Latest Serial")'), '1');
    expect(b.saveSlot, 'saveslot2.bundle');
    // It saves in its own slot.
    saveAgain(b);
    play(b, b.runtime.time + 3);
    expect(q(b, 'SaveLoad_GetSlotValue("Latest Serial")'), '2');
    expect(text(slot), before);
  }, skip: SliceOverlays.playable(_slice) ? false : 'no slice');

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
  }, skip: SliceOverlays.playable(_slice) ? false : 'no slice');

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
  }, skip: SliceOverlays.playable(_slice) ? false : 'no slice');
}
