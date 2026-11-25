import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_tool/src/game/game_folder.dart';
import 'package:mcsm_tool/src/game/game_remake.dart';
import 'package:test/test.dart';

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('game_folder'));
  tearDown(() => tmp.deleteSync(recursive: true));

  void write(String rel, String text) => (File(
    '${tmp.path}/$rel',
  )..parent.createSync(recursive: true)).writeAsStringSync(text);

  test('two episodes share what is the same and keep what differs', () async {
    for (final e in ['ep1', 'ep2', 'ep3']) {
      write('slices/$e/manifest.json', '{"slice": "$e"}');
      write('slices/$e/textures/shared.png', 'same');
      write('slices/$e/audio/banks/b/bank.json', 'bank');
      write('slices/$e/audio/banks/b/events.json', 'events');
    }
    // ep3's own clip and its own version of the bank (one file differs).
    write('slices/ep3/animations/clip.glb', 'ep3 clip');
    write('slices/ep1/animations/clip.glb', 'common clip');
    write('slices/ep2/animations/clip.glb', 'common clip');
    write('slices/ep3/audio/banks/b/events.json', 'ep3 events');
    final game = '${tmp.path}/game';
    final sources = [
      for (final e in ['ep1', 'ep2', 'ep3'])
        (season: 's1', name: e, dir: '${tmp.path}/slices/$e'),
    ];
    await buildGameFolder(game, sources);
    // The season holds the shared and the most held versions once.
    expect(File('$game/s1/textures/shared.png').readAsStringSync(), 'same');
    expect(
      File('$game/s1/animations/clip.glb').readAsStringSync(),
      'common clip',
    );
    // ep3 keeps its clip and its whole bank; every episode its manifest.
    final ep3 = '$game/ep3';
    expect(File('$ep3/animations/clip.glb').readAsStringSync(), 'ep3 clip');
    expect(File('$ep3/audio/banks/b/bank.json').readAsStringSync(), 'bank');
    expect(File('$game/ep1/manifest.json').existsSync(), isTrue);
    expect(File('$game/s1/manifest.json').existsSync(), isFalse);
    // Every file reads back through the lookup as the slice's.
    for (final s in sources) {
      expect(await checkGameEpisode(game, s), isEmpty, reason: s.name);
    }
    expect(
      File(
        sliceFile('$game/ep1', 'audio/banks/b/events.json'),
      ).readAsStringSync(),
      'events',
    );
  });

  test('two spellings of one file count as one path', () async {
    write('slices/ep1/json/chore/Idle.chore.json', 'a');
    write('slices/ep2/json/chore/idle.chore.json', 'a');
    write('slices/ep3/json/chore/IDLE.chore.json', 'other');
    final game = '${tmp.path}/game';
    final sources = [
      for (final e in ['ep1', 'ep2', 'ep3'])
        (season: 's1', name: e, dir: '${tmp.path}/slices/$e'),
    ];
    await buildGameFolder(game, sources);
    for (final s in sources) {
      expect(await checkGameEpisode(game, s), isEmpty, reason: s.name);
    }
  });

  test('a remake that only adds goes in over its season', () async {
    for (final e in ['ep1', 'ep2']) {
      write('slices/$e/manifest.json', '{"slice": "$e"}');
      write('slices/$e/textures/shared.png', 'same');
    }
    final game = '${tmp.path}/game';
    await buildGameFolder(game, [
      for (final e in ['ep1', 'ep2'])
        (season: 's1', name: e, dir: '${tmp.path}/slices/$e'),
    ]);
    // The remake keeps the shared texture and adds a clip.
    write('made/manifest.json', '{"slice": "ep1", "again": true}');
    write('made/textures/shared.png', 'same');
    write('made/animations/new.glb', 'new clip');
    final made = '${tmp.path}/made';
    expect(await remakeChanges('$game/ep1', made), isEmpty);
    await mergeEpisode('$game/ep1', made, 'abcd1234');
    expect(episodeMetadata('$game/ep1')!['made'], 'abcd1234');
    // The shared file stays the season's alone; the new one is ep1's.
    expect(File('$game/ep1/textures/shared.png').existsSync(), isFalse);
    expect(
      File(sliceFile('$game/ep1', 'animations/new.glb')).readAsStringSync(),
      'new clip',
    );
    expect(
      File(sliceFile('$game/ep1', 'textures/shared.png')).readAsStringSync(),
      'same',
    );
    // A copy of the episode holds its whole view.
    copyEpisode('$game/ep1', '${tmp.path}/copy');
    expect(
      File('${tmp.path}/copy/textures/shared.png').readAsStringSync(),
      'same',
    );
    expect(File('${tmp.path}/copy/metadata.yml').existsSync(), isFalse);
    // A remake that changes a file the episode sees is reported.
    write('made2/textures/shared.png', 'other');
    expect(await remakeChanges('$game/ep2', '${tmp.path}/made2'), [
      'textures/shared.png',
    ]);
  });
}
