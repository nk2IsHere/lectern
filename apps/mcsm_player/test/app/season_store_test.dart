import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_game/mcsm_game.dart' show hex64, symbolOfLua;
import 'package:mcsm_player/src/app/launch/season_store.dart';

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('season_store'));
  tearDown(() => tmp.deleteSync(recursive: true));

  test("a slice's season comes from its manifest's head", () {
    final s = Directory('${tmp.path}/slice')..createSync();
    File('${s.path}/manifest.json').writeAsStringSync(
      '{\n "slice": "ep201",\n "season": "s2",\n "assets": []\n}',
    );
    expect(sliceSeasonName(s.path), 's2');
    File('${s.path}/manifest.json').writeAsStringSync('{"slice": "ep101"}');
    expect(sliceSeasonName(s.path), 's1');
  });

  test("the season's store is made once from the shared one when that "
      "holds the season's slots, its prefs without the DLC map", () {
    final from = '${tmp.path}/default', to = '${tmp.path}/s2';
    Directory('$from/bundles').createSync(recursive: true);
    Directory('$from/props').createSync();
    File(
      '$from/bundles/_saveslot1_autosave.bundle.json',
    ).writeAsStringSync('{"set": "Minecraft201"}');
    File('$from/store.json').writeAsStringSync('{"created": []}');
    final dlc = hex64(symbolOfLua('DLC'));
    File('$from/props/prefs.prop.json').writeAsStringSync(
      jsonEncode({
        'name': 'prefs.prop',
        'set': {
          'props': [
            {
              'key': {r'$sym': dlc},
              'value': {'Episode8': {}},
            },
            {
              'key': {r'$sym': '0011223344556677'},
              'value': true,
            },
          ],
        },
      }),
    );
    seedSeasonStore(to, from: from, episodeSetPrefix: 'Minecraft20');
    expect(
      File('$to/bundles/_saveslot1_autosave.bundle.json').existsSync(),
      isTrue,
    );
    expect(File('$to/store.json').existsSync(), isTrue);
    final prefs =
        jsonDecode(File('$to/props/prefs.prop.json').readAsStringSync()) as Map;
    final keys = [
      for (final p in (prefs['set'] as Map)['props'] as List)
        (p as Map)['key'][r'$sym'],
    ];
    expect(keys, ['0011223344556677']);
    // Once: an existing store is left alone.
    File('$to/store.json').writeAsStringSync('mine');
    seedSeasonStore(to, from: from, episodeSetPrefix: 'Minecraft20');
    expect(File('$to/store.json').readAsStringSync(), 'mine');
  });

  test("a shared store with another season's slots seeds nothing", () {
    final from = '${tmp.path}/default', to = '${tmp.path}/s2';
    Directory('$from/bundles').createSync(recursive: true);
    File(
      '$from/bundles/_saveslot1_autosave.bundle.json',
    ).writeAsStringSync('{"set": "Minecraft104"}');
    seedSeasonStore(to, from: from, episodeSetPrefix: 'Minecraft20');
    expect(Directory(to).existsSync(), isFalse);
  });
}
