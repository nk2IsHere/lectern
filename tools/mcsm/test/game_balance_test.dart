import 'dart:io';
import 'dart:isolate';

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_tool/src/game/game_balance.dart';
import 'package:mcsm_tool/src/game/game_folder.dart';
import 'package:mcsm_tool/src/game/game_metadata.dart';
import 'package:mcsm_tool/src/game/game_migrate.dart';
import 'package:mcsm_tool/src/game/game_season_balance.dart';
import 'package:mcsm_tool/src/game/game_update.dart';
import 'package:test/test.dart';

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('game_balance'));
  tearDown(() => tmp.deleteSync(recursive: true));

  void write(String rel, String text) => (File(
    '${tmp.path}/$rel',
  )..parent.createSync(recursive: true)).writeAsStringSync(text);

  test(
    'the version most episodes hold goes to the season, reads unchanged',
    () async {
      for (final e in ['ep1', 'ep2', 'ep3']) {
        write('slices/$e/manifest.json', '{"slice": "$e"}');
        write('slices/$e/animations/clip.glb', 'old');
        write('slices/$e/animations/clip.json', 'old sidecar');
        write('slices/$e/textures/t.png', 'same');
      }
      final game = '${tmp.path}/game';
      await buildGameFolder(game, [
        for (final e in ['ep1', 'ep2', 'ep3'])
          (season: 's1', name: e, dir: '${tmp.path}/slices/$e'),
      ]);
      // ep1 and ep2 remade: their new clip (both files) their own.
      for (final e in ['ep1', 'ep2']) {
        write('game/$e/animations/clip.glb', 'new');
        write('game/$e/animations/clip.json', 'new sidecar');
      }
      String reads(String e, String p) =>
          sliceGameFile('$game/$e', p)!.readAsString();
      final before = {
        for (final e in ['ep1', 'ep2', 'ep3'])
          for (final p in ['animations/clip.glb', 'animations/clip.json'])
            '$e $p': reads(e, p),
      };
      expect(gameSeasons(game), ['s1']);
      expect(seasonEpisodes(game, 's1'), ['ep1', 'ep2', 'ep3']);
      final dry = await balanceSeason(game, 's1', dryRun: true);
      expect(File('$game/ep1/animations/clip.glb').existsSync(), isTrue);
      expect((dry.moved, dry.removed, dry.added), (1, 4, 2));
      final b = await balanceSeason(game, 's1');
      expect((b.moved, b.removed, b.added), (1, 4, 2));
      expect(File('$game/s1/animations/clip.glb').readAsStringSync(), 'new');
      expect(File('$game/ep1/animations/clip.glb').existsSync(), isFalse);
      expect(
        File('$game/ep3/animations/clip.json').readAsStringSync(),
        'old sidecar',
      );
      for (final MapEntry(:key, :value) in before.entries) {
        final [e, p] = key.split(' ');
        expect(reads(e, p), value, reason: key);
      }
      // Balanced, it has nothing more to do.
      final again = await balanceSeason(game, 's1');
      expect((again.moved, again.removed, again.added), (0, 0, 0));
    },
  );

  test('a packed season takes new versions into its archive, packed '
      'episodes drop theirs from their archives', () async {
    for (final e in ['ep1', 'ep2', 'ep3']) {
      write('slices/$e/manifest.json', '{"slice": "$e"}');
      write('slices/$e/animations/clip.glb', 'old');
      write('slices/$e/animations/clip.json', 'old sidecar');
      write('slices/$e/textures/t.png', 'same');
    }
    final game = '${tmp.path}/game';
    await buildGameFolder(game, [
      for (final e in ['ep1', 'ep2', 'ep3'])
        (season: 's1', name: e, dir: '${tmp.path}/slices/$e'),
    ]);
    // ep1 and ep2 remade into their archives.
    for (final e in ['ep1', 'ep2']) {
      write('game/$e/animations/clip.glb', 'new');
      write('game/$e/animations/clip.json', 'new sidecar');
    }
    for (final o in ['s1', 'ep1', 'ep2', 'ep3']) {
      packOverlay('$game/$o');
    }
    String reads(String e, String p) =>
        sliceGameFile('$game/$e', p)!.readAsString();
    final before = {
      for (final e in ['ep1', 'ep2', 'ep3'])
        for (final p in ['animations/clip.glb', 'animations/clip.json'])
          '$e $p': reads(e, p),
    };
    final b = await balanceSeason(game, 's1');
    expect((b.moved, b.removed, b.added), (1, 4, 2));
    // The season's archive holds its new versions, no file is loose.
    expect(File('$game/s1/animations/clip.glb').existsSync(), isFalse);
    expect(
      overlayGameFile('$game/s1', 'animations/clip.glb')!.readAsString(),
      'new',
    );
    for (final e in ['ep1', 'ep2', 'ep3']) {
      expect(Directory('$game/$e/animations').existsSync(), isFalse);
    }
    expect(
      PackedLayer.at('$game/ep1')!.archive!.names(),
      isNot(contains('animations/clip.glb')),
    );
    expect(
      PackedLayer.at('$game/ep3')!.archive!.names(),
      containsAll(['animations/clip.glb', 'animations/clip.json']),
    );
    for (final MapEntry(:key, :value) in before.entries) {
      final [e, p] = key.split(' ');
      expect(reads(e, p), value, reason: key);
    }
    final again = await balanceSeason(game, 's1');
    expect((again.moved, again.removed, again.added), (0, 0, 0));
  });

  test(
    'a balance reads overlays that another process put in place anew',
    () async {
      for (final e in ['ep1', 'ep2', 'ep3']) {
        write('slices/$e/manifest.json', '{"slice": "$e"}');
        write('slices/$e/animations/clip.glb', 'old');
        write('slices/$e/textures/t.png', 'same');
      }
      final game = '${tmp.path}/game';
      await buildGameFolder(game, [
        for (final e in ['ep1', 'ep2', 'ep3'])
          (season: 's1', name: e, dir: '${tmp.path}/slices/$e'),
      ]);
      for (final e in ['ep1', 'ep2']) {
        write('game/$e/animations/clip.glb', 'new');
      }
      for (final o in ['s1', 'ep1', 'ep2', 'ep3']) {
        packOverlay('$game/$o');
      }
      String reads(String e) =>
          sliceGameFile('$game/$e', 'animations/clip.glb')!.readAsString();
      // This isolate reads each episode and keeps its archive's index.
      expect(
        [
          for (final e in ['ep1', 'ep2', 'ep3']) reads(e),
        ],
        ['new', 'new', 'old'],
      );
      // ep3 remade into its archive by another isolate, as a run of
      // `game update --jobs` remakes each episode in a process of its own.
      write('game/ep3/animations/clip.glb', 'new');
      await Isolate.run(() => packOverlay('$game/ep3'));
      final b = await balanceSeason(game, 's1');
      expect(b.moved, 1);
      for (final e in ['ep1', 'ep2', 'ep3']) {
        expect(reads(e), 'new', reason: e);
      }
    },
  );

  /// A season of three packed episodes, ep1 and ep2 remade with a new clip
  /// into their archives.
  Future<String> remadeSeason() async {
    for (final e in ['ep1', 'ep2', 'ep3']) {
      write('slices/$e/manifest.json', '{"slice": "$e"}');
      write('slices/$e/animations/clip.glb', 'old');
      write('slices/$e/textures/t.png', 'same');
    }
    final game = '${tmp.path}/game';
    await buildGameFolder(game, [
      for (final e in ['ep1', 'ep2', 'ep3'])
        (season: 's1', name: e, dir: '${tmp.path}/slices/$e'),
    ]);
    for (final e in ['ep1', 'ep2']) {
      write('game/$e/animations/clip.glb', 'new');
    }
    for (final o in ['s1', 'ep1', 'ep2', 'ep3']) {
      packOverlay('$game/$o');
    }
    return game;
  }

  test('a balance after a stop drops the files and archives that the stop '
      'left half written', () async {
    final game = await remadeSeason();
    // A placement and a pack that a stop cut short.
    write('game/s1/animations/clip.glb.balance-part', 'ne');
    write('game/ep1/ep1.zip.pack', 'PK');
    String reads(String e) =>
        sliceGameFile('$game/$e', 'animations/clip.glb')!.readAsString();
    final lines = <String>[];
    // A progress that holds the standard output, which no isolate message
    // can hold, as the tool's does.
    final sink = stdout;
    final b = await balanceAndPack(
      game,
      's1',
      out: StringBuffer(),
      progress: (l) {
        lines.add(l);
        if (l.isEmpty) sink.writeln(l);
      },
    );
    expect(b.moved, 1);
    expect(
      File('$game/s1/animations/clip.glb.balance-part').existsSync(),
      isFalse,
    );
    expect(File('$game/ep1/ep1.zip.pack').existsSync(), isFalse);
    // The season took the new clip into its archive.
    expect(Directory('$game/s1/animations').existsSync(), isFalse);
    expect(
      overlayGameFile('$game/s1', 'animations/clip.glb')!.readAsString(),
      'new',
    );
    expect(
      [
        for (final e in ['ep1', 'ep2', 'ep3']) reads(e),
      ],
      ['new', 'new', 'old'],
    );
    expect(lines.first, 's1 balancing reading');
    expect(
      lines,
      containsAll(['s1 balancing placing', 's1 balancing checking']),
    );
    expect(lines.last, 's1 balancing records');
  });

  test('a mark waits for the balance and stays through other writes of '
      'the metadata', () async {
    final game = await remadeSeason();
    expect(isUnbalanced(game, 's1'), isFalse);
    markUnbalanced(game, 's1');
    expect(isUnbalanced(game, 's1'), isTrue);
    final format = overlayFormat(overlayMetadata('$game/s1'));
    writeMigrationState('$game/s1', format: format);
    expect(isUnbalanced(game, 's1'), isTrue);
    await balanceMarked(
      game,
      's1',
      commit: 'abcd1234',
      out: StringBuffer(),
      progress: (_) {},
    );
    final meta = overlayMetadata('$game/s1');
    expect(seasonUnbalanced(meta), isFalse);
    expect(lastMade(meta), 'abcd1234');
    expect(provenanceOf(meta).last.step, contains('1 units to the season'));
    expect(overlayFormat(meta), format);
  });

  test('an episode that reads part of a unit from the season keeps that '
      'part when the season takes another version', () async {
    for (final e in ['ep1', 'ep2', 'ep3']) {
      write('slices/$e/manifest.json', '{"slice": "$e"}');
      write('slices/$e/animations/clip.glb', 'old');
      write('slices/$e/animations/clip.json', 'old sidecar');
    }
    final game = '${tmp.path}/game';
    await buildGameFolder(game, [
      for (final e in ['ep1', 'ep2', 'ep3'])
        (season: 's1', name: e, dir: '${tmp.path}/slices/$e'),
    ]);
    // ep3 reads the clip alone, as the treehouse reads some of a font's
    // pages.
    final assets = File('$game/ep3/$assetsFile');
    assets.writeAsStringSync(
      assets.readAsStringSync().replaceAll(',"animations/clip.json"', ''),
    );
    SliceOverlays.forget('$game/ep3');
    expect(slicePaths('$game/ep3'), isNot(contains('animations/clip.json')));
    for (final e in ['ep1', 'ep2']) {
      write('game/$e/animations/clip.glb', 'new');
      write('game/$e/animations/clip.json', 'new sidecar');
    }
    final b = await balanceSeason(game, 's1');
    expect(b.moved, 1);
    expect(
      sliceGameFile('$game/ep3', 'animations/clip.glb')!.readAsString(),
      'old',
    );
    expect(
      sliceGameFile('$game/ep1', 'animations/clip.glb')!.readAsString(),
      'new',
    );
  });

  test(
    "a font's pages in the folder of its name are units of their own",
    () async {
      for (final e in ['ep1', 'ep2', 'ep3']) {
        write('slices/$e/manifest.json', '{"slice": "$e"}');
        write('slices/$e/fonts/big.fnt', 'old font');
        write('slices/$e/fonts/big/0.png', 'page');
      }
      final game = '${tmp.path}/game';
      await buildGameFolder(game, [
        for (final e in ['ep1', 'ep2', 'ep3'])
          (season: 's1', name: e, dir: '${tmp.path}/slices/$e'),
      ]);
      for (final e in ['ep1', 'ep2']) {
        write('game/$e/fonts/big.fnt', 'new font');
      }
      final b = await balanceSeason(game, 's1');
      expect(b.moved, 1);
      for (final e in ['ep1', 'ep2', 'ep3']) {
        expect(
          sliceGameFile('$game/$e', 'fonts/big/0.png')!.readAsString(),
          'page',
          reason: e,
        );
      }
      expect(File('$game/s1/fonts/big/0.png').existsSync(), isTrue);
    },
  );

  test('an episode that spells a path in another case than the season drops '
      'its copy of the same bytes', () async {
    for (final e in ['ep1', 'ep2', 'ep3']) {
      write('slices/$e/manifest.json', '{"slice": "$e"}');
    }
    write('slices/ep1/json/ui_quickTimeEvent.chore.json', 'chore');
    for (final e in ['ep2', 'ep3']) {
      write('slices/$e/json/ui_quicktimeEvent.chore.json', 'chore');
    }
    final game = '${tmp.path}/game';
    await buildGameFolder(game, [
      for (final e in ['ep1', 'ep2', 'ep3'])
        (season: 's1', name: e, dir: '${tmp.path}/slices/$e'),
    ]);
    // A first conversion's episodes hold their own copies of the season's
    // files.
    for (final e in ['ep2', 'ep3']) {
      write('game/$e/json/ui_quicktimeEvent.chore.json', 'chore');
    }
    final b = await balanceSeason(game, 's1');
    expect(b.removed, 2);
    for (final e in ['ep2', 'ep3']) {
      expect(
        sliceGameFile(
          '$game/$e',
          'json/ui_quicktimeEvent.chore.json',
        )!.readAsString(),
        'chore',
        reason: e,
      );
    }
  });

  test('the records of an episode that reads the same bytes at the same '
      'paths stay current, and a respelled path is listed', () async {
    for (final e in ['ep1', 'ep2', 'ep3']) {
      write('slices/$e/manifest.json', '{"slice": "$e"}');
      write('slices/$e/json/a.chore.json', 'old');
    }
    write('slices/ep1/json/ui_quickTimeEvent.chore.json', 'chore');
    for (final e in ['ep2', 'ep3']) {
      write('slices/$e/json/ui_quicktimeEvent.chore.json', 'chore');
    }
    final game = '${tmp.path}/game';
    await buildGameFolder(game, [
      for (final e in ['ep1', 'ep2', 'ep3'])
        (season: 's1', name: e, dir: '${tmp.path}/slices/$e'),
    ]);
    // ep1 and ep2 remade after ep3's records were cooked, and each episode's
    // own copy of the chore in its own spelling.
    for (final e in ['ep1', 'ep2']) {
      write('game/$e/json/a.chore.json', 'new');
    }
    for (final e in ['ep2', 'ep3']) {
      write('game/$e/json/ui_quicktimeEvent.chore.json', 'chore');
    }
    for (final e in ['ep1', 'ep2', 'ep3']) {
      for (final k in cookedNames) {
        write(
          'game/$e/cooked/$k.json',
          k == 'schedule' ? '{"files": [], "scenes": {}}' : '{}',
        );
      }
    }
    final made = DateTime.utc(2026), remade = DateTime.utc(2026, 3);
    for (final f in Directory(game).listSync(recursive: true)) {
      if (f is! File) continue;
      final rel = f.path.substring(game.length + 1);
      f.setLastModifiedSync(switch (rel) {
        'ep1/json/a.chore.json' || 'ep2/json/a.chore.json' => remade,
        _ when rel.startsWith('ep3/cooked/') => DateTime.utc(2026, 2),
        _ when rel.contains('/cooked/') => DateTime.utc(2026, 4),
        _ => made,
      });
    }
    for (final o in ['s1', 'ep1', 'ep2', 'ep3']) {
      packOverlay('$game/$o');
    }
    final newest = seasonNewest(game, 's1');
    for (final e in ['ep1', 'ep2', 'ep3']) {
      expect(staleRecords('$game/$e', newest), isEmpty, reason: e);
    }
    final b = await balanceSeason(game, 's1');
    expect(b.moved, 1);
    expect(b.respelled, {'ep2', 'ep3'});
    expect(
      overlayGameFile('$game/s1', 'json/a.chore.json')!.readAsString(),
      'new',
    );
    // The season's new file has the time of its newest record before.
    expect(overlayGameFile('$game/s1', 'json/a.chore.json')!.modified, made);
    expect(seasonNewest(game, 's1'), newest);
    for (final e in ['ep1', 'ep2', 'ep3']) {
      expect(staleRecords('$game/$e', newest), isEmpty, reason: e);
    }
  });
}
