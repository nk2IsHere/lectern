@Tags(['slicedata'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_ui_mod/mcsm_ui_mod.dart';
import 'package:test/test.dart';

/// What a scene says: the lines that start, those without a voice and the
/// lines that were over as the answer came.
class _Talk {
  final lines = <String>[], quiet = <String>{};
  List<String>? before;
}

/// Plays the round of the tipped arrows of Ep106 for 30 s. Lines overlap
/// there. The first answer is given at [answer] seconds. With [asked] another
/// mod asks for the subtitle in each frame.
_Talk _tippedArrows(String slice, {double? answer, required bool asked}) {
  final mods = Directory.systemTemp.createTempSync('lines');
  addTearDown(() => mods.deleteSync(recursive: true));
  Directory('${mods.path}/asker').createSync();
  File(
    '${mods.path}/asker/metadata.yml',
  ).writeAsStringSync('title: A\napi: 1\ndependencies: [s1]\n');
  File('${mods.path}/asker/init.lua').writeAsStringSync('''
    local PrismUI, Mod = ...
    Mod.EveryTick(function() Subtitle_GetCurrentID() end)
  ''');
  File('${mods.path}/${PlayerMods.stateFile}').writeAsStringSync(
    jsonEncode({
      'mods': [
        {'id': 'asker', 'on': asked},
        {'id': 'dialog_log', 'on': false},
      ],
    }),
  );
  PlayerMods.root = mods.path;
  final talk = _Talk(), over = <String>[];
  final g = GameSession(slice, timeSeed: fixedTimeSeed, log: (_) {})
    ..controls.focused = true;
  g.bootDebugEntry(g.bootEpisodeSet, 'CreepyMansionInterior', null);
  g.drive = DriveScript([
    DriveStep(
      'GetTotalTime() > 1',
      'local id = Dialog_GetCurrentID() if id then DlgStop(id) end '
          "Game_RunDialog('cs_tippedArrows', false)",
    ),
    if (answer != null)
      DriveStep(
        'GetTotalTime() > $answer',
        'ThreadStart(Dialog_ActivateChoice, 1)',
      ),
  ]);
  final texts = <Object?, String>{};
  g.runtime.log.listen((line) {
    switch (line['type']) {
      case 'line_start':
        talk.lines.add(texts[line['id']] = '${line['text']}');
      case 'line_end':
        if (texts[line['id']] case final text?) over.add(text);
      case 'choice':
        talk.before ??= [...over];
    }
  });
  while (g.clock < 30) {
    g.tick(1 / 30);
    for (final s in g.subtitles.byId.values) {
      if (s.binding.controller.ownSoundVolume == 0) talk.quiet.add(s.text);
    }
  }
  return talk;
}

/// The lines of a scene with Original Game Fixes, beside a mod that asks the
/// game what it says.
void main() {
  // The extension runs the Lua of the player's mods.
  registerUiMod();
  tearDown(() => PlayerMods.root = null);

  final mansion = convertedSlice('ep106_male', season: 's1');
  group('lines that overlap', () {
    test('are all heard without an answer', () {
      final alone = _tippedArrows(mansion, asked: false);
      final asked = _tippedArrows(mansion, asked: true);
      expect(alone.quiet, isEmpty);
      expect(asked.quiet, isEmpty);
      expect(asked.lines, alone.lines);
    });

    test('end before an answer, and the next one stays silent', () {
      final alone = _tippedArrows(mansion, answer: 18.78, asked: false);
      final asked = _tippedArrows(mansion, answer: 18.78, asked: true);
      for (final talk in [alone, asked]) {
        expect(talk.before!.last, contains('Using potions to make arrows'));
        expect(talk.quiet.single, contains('Would you stop pointing'));
      }
      expect(asked.lines, alone.lines);
    });
  }, skip: SliceOverlays.playable(mansion) ? false : 'no slice');
}
