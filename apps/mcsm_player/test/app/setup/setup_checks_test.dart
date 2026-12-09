import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_player/src/app/setup/setup_checks.dart';
import 'package:mcsm_player/src/app/setup/setup_data.dart';
import 'package:mcsm_setup/mcsm_setup.dart' show CheckState;
import 'package:prismarine_frame/prismarine_frame.dart' show cookVersion;

void main() {
  late Directory tmp;
  late String game;
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('mcsm_checks');
    game = '${tmp.path}/game';
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  void write(String rel, String text) => (File(
    '$game/$rel',
  )..parent.createSync(recursive: true)).writeAsStringSync(text);

  /// A season of [episodes] that every fast check passes on.
  void folder({List<String> episodes = const ['ep101_male', 'ep102_male']}) {
    write('s1/metadata.yml', 'format: $gameFormat\ncontents: "c0"\n');
    for (final e in episodes) {
      write(
        '$e/metadata.yml',
        'format: $gameFormat\ndependencies: [s1]\nbase: {s1: "c0"}\n',
      );
      write('$e/manifest.json', '{"slice": "$e"}');
      write('$e/$assetsFile', '[]');
      for (final r in cookedRecords) {
        write('$e/cooked/$r.json', '{}');
      }
      write(
        '$e/cooked/adv_scene/cooked.json',
        jsonEncode({'version': cookVersion}),
      );
    }
  }

  test('a sound folder passes the fast checks', () {
    folder(episodes: const ['ep101_male', 'ep101_female', 'ep102_male']);
    expect(episodeOverlays(game, 1), [
      'ep101_female',
      'ep101_male',
      'ep102_male',
    ]);
    expect(episodeOverlays(game, 2), isEmpty);
    expect(checkSeasonOpens(game, 1).state, CheckState.passed);
    expect(checkCookedCurrent(game).state, CheckState.passed);
    expect(checkFormats(game).state, CheckState.passed);
    expect(seasonSize(game, 1), greaterThan(0));
  });

  test('each fault fails its check with the overlay named', () {
    folder();
    File('$game/ep102_male/cooked/branches.json').deleteSync();
    expect(
      checkSeasonOpens(game, 1).fault,
      'ep102_male: no cooked/branches.json',
    );
    write('ep102_male/cooked/branches.json', '{');
    expect(checkSeasonOpens(game, 1).fault, startsWith('ep102_male: '));
    expect(checkSeasonOpens(game, 2).fault, 'no episode of season 2');
    write('ep101_male/cooked/adv_scene/cooked.json', '{"version": 1}');
    expect(
      checkCookedCurrent(game).fault,
      'ep101_male: cooked/adv_scene cooked by version 1',
    );
    write('ep102_male/metadata.yml', 'format: 0\ndependencies: [s1]\n');
    expect(checkFormats(game).fault, 'ep102_male: older');
  });

  test('the results come in the order of the Ready tab', () async {
    folder();
    final got = <(ReadyCheck, CheckState)>[];
    await runFastChecks(game, const [1], onResult: (c, s) => got.add((c, s)));
    expect(
      [for (final (c, _) in got) c],
      [
        ReadyCheck.season(1),
        ReadyCheck.current,
        ReadyCheck.format,
        ReadyCheck.firstScenes,
      ],
    );
    // The synthetic episode has no scenes to play.
    expect(got.last.$2, CheckState.failed);
  });
}
