import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_tool/src/game/game_folder.dart';
import 'package:mcsm_tool/src/game/game_metadata.dart';
import 'package:mcsm_tool/src/game/game_migrate.dart';
import 'package:mcsm_tool/src/game/game_migrate_work.dart';
import 'package:mcsm_tool/src/game/game_migrations.dart';
import 'package:mcsm_tool/src/game/game_remake.dart';
import 'package:mcsm_tool/src/game/game_update.dart' show GameSlice;
import 'package:test/test.dart';

/// A refresh of parts of an episode over a copy of only the folders that the
/// parts write, on synthetic game folders of both forms, and the slice
/// arguments that the overlays record.
void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('game_refresh'));
  tearDown(() => tmp.deleteSync(recursive: true));

  void write(String rel, String text) => (File(
    '${tmp.path}/$rel',
  )..parent.createSync(recursive: true)).writeAsStringSync(text);

  /// A game folder of S1 with ep1 and ep2 in [form], made from slices that
  /// record their arguments; ep1 holds its own texture and record.
  Future<String> folder(String form, {bool packed = false}) async {
    for (final e in ['ep1', 'ep2']) {
      write(
        '$form/slices/$e/manifest.json',
        '{"slice": "$e", "arguments": ["--episode=M$e", "--views"]}',
      );
      write('$form/slices/$e/textures/shared.png', 'same');
      write('$form/slices/$e/json/x.json', 'record of $e');
    }
    write('$form/slices/ep1/textures/own.png', 'mine');
    final game = '${tmp.path}/$form/game';
    await buildGameFolder(game, [
      for (final e in ['ep1', 'ep2'])
        (season: 's1', name: e, dir: '${tmp.path}/$form/slices/$e'),
    ]);
    if (packed) {
      for (final o in ['s1', 'ep1', 'ep2']) {
        packOverlay('$game/$o');
      }
    }
    return game;
  }

  /// A slicer that writes the textures of a `--only=textures` slice, and a
  /// mesh outside them, and records each call.
  Future<int> Function(List<String>) slicer(List<List<String>> calls) =>
      (args) async {
        calls.add(args);
        final out = args.firstWhere((a) => a.startsWith('--out=')).substring(6);
        final at = '$out/slices/ep1';
        for (final (rel, text) in [
          ('manifest.json', '{"slice": "ep1"}'),
          ('textures/shared.png', 'same'),
          ('textures/own.png', 'mine again'),
          ('textures/new.png', 'new'),
          ('meshes/m.glb', 'mesh'),
        ]) {
          (File(
            '$at/$rel',
          )..parent.createSync(recursive: true)).writeAsStringSync(text);
        }
        return 0;
      };

  ToolWork work(String game, List<List<String>> calls, String form) => ToolWork(
    game: game,
    installs: {
      's1': '${tmp.path}/installs/s1',
      's2': '${tmp.path}/installs/s2',
    },
    sliceOf: _ep1,
    runSlicer: slicer(calls),
    out: StringBuffer(),
    progress: (_) {},
    staging: '${tmp.path}/$form/staging',
    commit: 'abcd1234',
  );

  /// Every path of [episode]'s view with its text.
  Map<String, String> view(String episode) {
    SliceOverlays.forget(episode);
    return {
      for (final p in slicePaths(episode))
        if (!p.startsWith('cooked/'))
          p: sliceGameFile(episode, p)!.readAsString(),
    };
  }

  test("an episode's metadata keeps no slicer arguments", () async {
    final game = await folder('files');
    expect(overlayMetadata('$game/ep1')!.containsKey('slice'), isFalse);
    // The game folder's manifest leaves them out.
    expect(
      sliceGameFile('$game/ep1', 'manifest.json')!.readAsString(),
      isNot(contains('arguments')),
    );
  });

  test('a refresh of the textures puts only their folder in place, '
      'packed as a folder does', () async {
    final views = <String, Map<String, String>>{};
    for (final packed in [false, true]) {
      final form = packed ? 'packed' : 'files';
      final game = await folder(form, packed: packed);
      final ep = '$game/ep1';
      final calls = <List<String>>[];
      expect(
        await work(game, calls, form).refresh('ep1', ['textures']),
        isTrue,
      );
      expect(calls.single.skip(2).toList(), [
        '--episode=Mep1',
        '--views',
        '--only=textures',
        '--out=${tmp.path}/$form/staging/parts/ep1/textures',
        '--into=folder',
      ]);
      final v = views[form] = view(ep);
      expect(v['textures/own.png'], 'mine again', reason: form);
      expect(v['textures/new.png'], 'new', reason: form);
      expect(v['json/x.json'], 'record of ep1', reason: form);
      expect(v.containsKey('meshes/m.glb'), isFalse, reason: form);
      // The texture that its season holds stays the season's.
      expect(overlayGameFile(ep, 'textures/shared.png'), isNull, reason: form);
      expect(PackedLayer.packedAt(ep), packed, reason: form);
      if (packed) {
        // The record of what it reads from its season is a loose file.
        expect(
          [for (final e in Directory(ep).listSync()) e.path.split('/').last]
            ..sort(),
          ['cooked', 'cooked.zip', 'ep1.zip', 'metadata.yml'],
        );
      }
      final meta = overlayMetadata(ep);
      expect(provenanceOf(meta).last.step, contains('refreshed textures'));
      expect(meta!.containsKey('slice'), isFalse);
      expect(Directory('${tmp.path}/$form/staging/copy').listSync(), isEmpty);
    }
    expect(views['packed'], views['files']);
  });

  test('a take of part of an episode refuses a file outside it', () async {
    final game = await folder('files');
    final copy = '${tmp.path}/copy';
    copyEpisode('$game/ep1', copy, only: const ['textures']);
    expect(Directory(copy).listSync().map((e) => e.path.split('/').last), [
      'textures',
    ]);
    write('copy/json/y.json', 'y');
    expect(
      () => mergeEpisode(
        '$game/ep1',
        copy,
        (at: null, step: 'taken'),
        only: const ['textures'],
      ),
      throwsArgumentError,
    );
  });

  test('a female overlay migrates with its episode\'s slice and the other '
      'Jesse', () async {
    final game = await folder('files');
    // The female overlay as a take puts it beside its episode, without
    // recorded arguments.
    write('files/game/ep1_female/manifest.json', '{"slice": "ep1_female"}');
    write(
      'files/game/ep1_female/metadata.yml',
      metadataText('ep1_female.', dependencies: const ['s1'], format: 0),
    );
    final calls = <List<String>>[];
    const registry = [
      Migration(
        from: 0,
        to: 1,
        kind: MigrationKind.refresh,
        parts: ['textures'],
        why: '',
      ),
    ];
    final plans = [
      for (final p in migrationPlans(game, registry: registry, current: 1))
        if (p.$1.name == 'ep1_female') p,
    ];
    expect(plans.single.$2.parts, ['textures']);
    final w = ToolWork(
      game: game,
      installs: {
        's1': '${tmp.path}/installs/s1',
        's2': '${tmp.path}/installs/s2',
      },
      sliceOf: _ep1,
      runSlicer: (args) async {
        calls.add(args);
        Directory(
          args.firstWhere((a) => a.startsWith('--out=')).substring(6),
        ).createSync(recursive: true);
        return 0;
      },
      out: StringBuffer(),
      progress: (_) {},
      staging: '${tmp.path}/staging',
    );
    final r = await runMigrations(
      game,
      w,
      out: StringBuffer(),
      progress: (_) {},
      plans: plans,
      registry: registry,
      current: 1,
    );
    expect((r.done, r.failed), (1, 0));
    expect(calls.single.skip(2).take(3), [
      '--episode=Mep1',
      '--views',
      '--option=female',
    ]);
    expect(overlayFormat(overlayMetadata('$game/ep1_female')), 1);
  });

  test("a migration's balance packs the season's new versions into its "
      'archive, where they replace the old ones', () async {
    final game = await folder('packed', packed: true);
    // Both episodes refreshed: each holds the new version loose.
    for (final e in ['ep1', 'ep2']) {
      write('packed/game/$e/textures/shared.png', 'new');
    }
    final out = StringBuffer();
    final w = ToolWork(
      game: game,
      installs: const {},
      sliceOf: _ep1,
      runSlicer: (_) async => 0,
      out: out,
      progress: (_) {},
      staging: '${tmp.path}/staging',
    );
    await w.balance('s1');
    expect(out.toString(), contains('s1: archives written again'));
    final season = '$game/s1';
    expect(
      Directory(season).listSync().map((e) => baseNameOf(e.path)).toSet(),
      {'metadata.yml', 's1.zip'},
    );
    final archive = PackedLayer.at(season)!.archive!;
    expect(archive.names(), contains('textures/shared.png'));
    for (final e in ['ep1', 'ep2']) {
      expect(view('$game/$e')['textures/shared.png'], 'new', reason: e);
      expect(
        PackedLayer.at('$game/$e')!.archive!.names(),
        isNot(contains('textures/shared.png')),
        reason: e,
      );
    }
    // A balanced season with nothing loose is not written again.
    final stamp = File('$season/s1.zip').lastModifiedSync();
    final again = StringBuffer();
    await ToolWork(
      game: game,
      installs: const {},
      sliceOf: _ep1,
      runSlicer: (_) async => 0,
      out: again,
      progress: (_) {},
      staging: '${tmp.path}/staging',
    ).balance('s1');
    expect(again.toString(), isNot(contains('archives written again')));
    expect(File('$season/s1.zip').lastModifiedSync(), stamp);
  });
}

/// The slices of the test's game folder: `ep1` and its female Jesse's.
GameSlice? _ep1(String name) => switch (name) {
  'ep1' => (season: 's1', name: 'ep1', args: ['--episode=Mep1', '--views']),
  'ep1_female' => (
    season: 's1',
    name: 'ep1_female',
    args: ['--episode=Mep1', '--views', '--option=female'],
  ),
  _ => null,
};
