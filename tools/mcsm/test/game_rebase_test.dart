import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_tool/src/game/game_balance.dart';
import 'package:mcsm_tool/src/game/game_base.dart';
import 'package:mcsm_tool/src/game/game_folder.dart';
import 'package:mcsm_tool/src/game/game_foreign.dart';
import 'package:mcsm_tool/src/game/game_metadata.dart';
import 'package:mcsm_tool/src/game/game_migrate.dart';
import 'package:mcsm_tool/src/game/game_migrations.dart' show migrations;
import 'package:mcsm_tool/src/game/game_pack.dart';
import 'package:mcsm_tool/src/game/game_rebase.dart';
import 'package:test/test.dart';

/// Game folders made over seasons that differ, `a` from three episodes, whose
/// season takes the clip that two of them share, and `b` from fewer, whose
/// season keeps the first episode's clip. An episode copied from `a` to `b`
/// reads the wrong clip until it is rebuilt.
void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('game_rebase'));
  tearDown(() => tmp.deleteSync(recursive: true));

  void write(String rel, String text) => (File(
    '${tmp.path}/$rel',
  )..parent.createSync(recursive: true)).writeAsStringSync(text);

  void slice(String e, String clip) {
    write('slices/$e/manifest.json', '{"slice": "$e", "format": $gameFormat}');
    write('slices/$e/animations/clip.glb', clip);
    write('slices/$e/animations/clip.json', '$clip sidecar');
    write('slices/$e/textures/t.png', 'same');
    write('slices/$e/scenes/$e.fscene', 'scene of $e');
  }

  GameSource source(String e) =>
      (season: 's1', name: e, dir: '${tmp.path}/slices/$e');

  void copyDir(String from, String to) {
    for (final f in Directory(from).listSync(recursive: true)) {
      if (f is! File) continue;
      final rel = f.path.substring(from.length + 1);
      File('$to/$rel').parent.createSync(recursive: true);
      f.copySync('$to/$rel');
    }
  }

  String reads(String game, String e, String p) =>
      sliceGameFile('$game/$e', p)!.readAsString();

  Future<(String, String)> folders({required List<String> inB}) async {
    slice('ep1', 'old');
    slice('ep2', 'new');
    slice('ep3', 'new');
    final a = '${tmp.path}/a', b = '${tmp.path}/b';
    await buildGameFolder(a, [
      for (final e in ['ep1', 'ep2', 'ep3']) source(e),
    ]);
    await buildGameFolder(b, [for (final e in inB) source(e)]);
    return (a, b);
  }

  test('a made folder records its season and no episode is foreign', () async {
    final (a, _) = await folders(inB: ['ep1']);
    final id = contentsOf(overlayMetadata('$a/s1'));
    expect(id, hasLength(16));
    expect(baseOf(overlayMetadata('$a/ep2')), {'s1': id});
    expect(foreignOverlays(a), isEmpty);
    expect(overlayProblem('$a/ep2'), isNull);
    expect(readBaseRecord('$a/ep2')!.files.keys, [
      'animations/clip.glb',
      'animations/clip.json',
      'textures/t.png',
    ]);
  });

  test('an episode copied over another season is foreign, and its rebuild '
      'reads what its slice holds', () async {
    final (a, b) = await folders(inB: ['ep1', 'ep3']);
    copyDir('$a/ep2', '$b/ep2');
    // As copied it reads the season's clip of b, not its own slice's.
    expect(reads(b, 'ep2', 'animations/clip.glb'), 'old');
    expect(overlayProblem('$b/ep2'), (fit: OverlayFit.foreign, overlay: 'ep2'));
    expect(foreignOverlays(b), ['ep2']);
    // ep3 of b holds the clip that ep2 read from the season of a.
    final out = StringBuffer();
    expect(rebuildForeign(b, 'ep2', commit: null, out: out), isTrue);
    expect(out.toString(), contains('ep2: rebased over s1'));
    expect(reads(b, 'ep2', 'animations/clip.glb'), 'new');
    expect(reads(b, 'ep2', 'animations/clip.json'), 'new sidecar');
    expect(overlayProblem('$b/ep2'), isNull);
    expect(await checkGameEpisode(b, source('ep2')), isEmpty);
    expect(Directory('$b/ep2.next').existsSync(), isFalse);
    // The season of b waits for its balance, which moves the clip that two
    // of its episodes hold into it and leaves none foreign.
    expect(seasonUnbalanced(overlayMetadata('$b/s1')), isTrue);
    await balanceSeason(b, 's1');
    expect(File('$b/s1/animations/clip.glb').readAsStringSync(), 'new');
    expect(foreignOverlays(b), isEmpty);
    for (final e in ['ep1', 'ep2', 'ep3']) {
      expect(await checkGameEpisode(b, source(e)), isEmpty, reason: e);
    }
  });

  test('a file found nowhere leaves the episode to a remake, unless another '
      'game folder holds it', () async {
    final (a, b) = await folders(inB: ['ep1']);
    copyDir('$a/ep2', '$b/ep2');
    final out = StringBuffer();
    expect(rebuildForeign(b, 'ep2', commit: null, out: out), isFalse);
    expect(out.toString(), contains('2 files that it reads from s1 are not'));
    expect(overlayProblem('$b/ep2')?.fit, OverlayFit.foreign);
    expect(
      rebuildForeign(b, 'ep2', sources: [a], commit: null, out: out),
      isTrue,
    );
    expect(await checkGameEpisode(b, source('ep2')), isEmpty);
  });

  test('an episode of another game folder is taken in over this season from '
      'its own files and its season, packed or not', () async {
    for (final packed in [false, true]) {
      final (a, b) = await folders(inB: ['ep1']);
      if (packed) {
        for (final o in ['s1', 'ep1', 'ep2']) {
          packOverlay('$a/$o', order: needOrder(a, o));
        }
        packOverlay('$b/s1', order: needOrder(b, 's1'));
        packOverlay('$b/ep1', order: needOrder(b, 'ep1'));
        // Packing keeps the content ids.
        expect(foreignOverlays(a), isEmpty);
      }
      final out = StringBuffer();
      expect(
        rebuildForeign(b, 'ep2', src: '$a/ep2', commit: null, out: out),
        isTrue,
        reason: '$out',
      );
      expect(PackedLayer.packedAt('$b/ep2'), packed);
      expect(await checkGameEpisode(b, source('ep2')), isEmpty);
      expect(foreignOverlays(b), isEmpty);
      tmp.deleteSync(recursive: true);
      tmp.createSync();
    }
  });

  test('a season changed outside the tools makes its episodes foreign, and a '
      'rebuild that finds every file writes the records again', () async {
    final (a, _) = await folders(inB: ['ep1']);
    expect(staleContents(a), isEmpty);
    write('a/s1/textures/extra.png', 'added by hand');
    final stale = staleContents(a);
    expect(stale.keys, ['s1']);
    rewriteMetadata('$a/s1', contents: stale['s1']);
    expect(foreignOverlays(a), ['ep1', 'ep2', 'ep3']);
    for (final e in ['ep1', 'ep2', 'ep3']) {
      expect(rebuildForeign(a, e, commit: null, out: StringBuffer()), isTrue);
    }
    expect(foreignOverlays(a), isEmpty);
  });

  test('a stop between the two renames of a swap is put back', () async {
    final (a, _) = await folders(inB: ['ep1']);
    Directory('$a/ep2').renameSync('$a/ep2.old');
    copyDir('$a/ep2.old', '$a/ep2.next');
    Directory('$a/ep3').renameSync('$a/ep3.old');
    copyDir('$a/ep3.old', '$a/ep3.next');
    File('$a/ep3.next/metadata.yml').deleteSync();
    // A part that a stop left beside an overlay that is in place.
    copyDir('$a/ep1', '$a/ep1.next');
    File('$a/ep1.next/metadata.yml').deleteSync();
    expect(recoverSwaps(a), ['ep2', 'ep3']);
    expect(File('$a/ep2/metadata.yml').existsSync(), isTrue);
    expect(File('$a/ep3/metadata.yml').existsSync(), isTrue);
    expect(Directory(a).listSync().map((d) => baseNameOf(d.path)).toSet(), {
      's1',
      'ep1',
      'ep2',
      'ep3',
    });
    expect(foreignOverlays(a), isEmpty);
  });

  test('the migration to format 3 writes the records of a folder of format 2 '
      'and changes no game file, and an episode copied over another season '
      'before it stays foreign', () async {
    final (a, b) = await folders(inB: ['ep1']);
    copyDir('$a/ep2', '$b/ep2');
    // b as a folder of format 2: no records, and its season's id unknown.
    for (final o in ['s1', 'ep1']) {
      final f = File('$b/$o/metadata.yml');
      f.writeAsStringSync(
        f
            .readAsStringSync()
            .replaceAll('format: $gameFormat', 'format: 2')
            .replaceAll(RegExp(r'contents: .*\n'), '')
            .replaceAll(RegExp(r'base: .*\n'), ''),
      );
      if (File('$b/$o/$baseRecordFile') case final f when f.existsSync()) {
        f.deleteSync();
      }
    }
    String view(String e) => [
      for (final p in slicePaths('$b/$e'))
        if (p != baseRecordFile) '$p ${reads(b, e, p)}',
    ].join('\n');
    // ep2 as an episode of format 3, which records what it was made over.
    final ep2 = File('$b/ep2/metadata.yml');
    ep2.writeAsStringSync(
      ep2
          .readAsStringSync()
          .replaceAll('format: $gameFormat', 'format: $baseRecordFormat')
          .replaceAll('compatible: $gameFormat', 'compatible: 2'),
    );
    final before = view('ep1');
    // The steps up to format 3, the marks that write the records.
    final run = await runMigrations(
      b,
      _NoWork(),
      out: StringBuffer(),
      progress: (_) {},
      registry: [
        for (final m in migrations)
          if (m.to <= baseRecordFormat) m,
      ],
      current: baseRecordFormat,
    );
    expect(run.done, 2);
    expect(view('ep1'), before);
    expect(contentsOf(overlayMetadata('$b/s1')), hasLength(16));
    expect(foreignOverlays(b), ['ep2']);
  });
}

/// The migrations' work for marks alone.
final class _NoWork implements MigrationWork {
  @override
  Future<bool> recook(String dir, List<String> steps) async => false;
  @override
  Future<bool> refresh(String name, List<String> parts) async => false;
  @override
  Future<bool> rewrite(String name, List<String> rewriters) async => false;
  @override
  Future<bool> remake(String name) async => false;
  @override
  Future<void> balance(String season) async {}
}
