@TestOn('!windows')
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_player/src/app/mods/mod_texture_job.dart';
import 'package:mcsm_player/src/app/mods/mod_texture_queue.dart';

void main() {
  late Directory tmp;
  late PlayerMod mod;

  /// A tool of shell [lines] in place of `mcsm`.
  ModTextureJob job(String lines, {void Function(String)? log}) {
    final f = File('${tmp.path}/tool')
      ..writeAsStringSync('#!/bin/sh\n$lines\n');
    Process.runSync('chmod', ['+x', f.path]);
    return ModTextureJob(
      tool: f.path,
      game: '${tmp.path}/game',
      log: log ?? (_) {},
    );
  }

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('texture_job');
    File('${tmp.path}/mods/pack/metadata.yml')
      ..parent.createSync(recursive: true)
      ..writeAsStringSync('title: Pack\napi: 1\ndependencies: [s2]\n');
    PlayerMods.shipped = false;
    PlayerMods.root = '${tmp.path}/mods';
    mod = PlayerMods.all().single;
  });
  tearDown(() {
    PlayerMods.root = null;
    tmp.deleteSync(recursive: true);
  });

  test('a run gives its steps and drops what was read of the mods', () async {
    final j = job(
      r'echo "progress: 1/2 textures/a.png"; '
      r'echo "progress: 2/2 textures/b.png"; echo "$@" > "$0.args"',
    );
    final steps = <String>{};
    j.addListener(() => steps.add('${j.done}/${j.all}'));
    expect(await j.run(mod), isTrue);
    expect(steps, containsAllInOrder(['0/0', '1/2', '2/2']));
    expect(j.mod, isNull);
    expect(j.failure, isNull);
    expect(identical(PlayerMods.all().single, mod), isFalse);
    expect(
      File('${tmp.path}/tool.args').readAsStringSync().trim(),
      'mods prepare ${mod.dir} --game=${tmp.path}/game --stop-with-stdin',
    );
  });

  test('a file of the shipped game that is missing goes to the log', () async {
    final log = <String>[];
    final j = job(
      r'echo "not restored: ep107/a.chore: gone"; echo "$@" > "$0.args"',
      log: log.add,
    );
    final ours = PlayerMod(
      id: 'ours',
      dir: '${tmp.path}/app/ours',
      shipped: true,
    );
    expect(await j.run(ours), isTrue);
    expect(log.single, contains('ours: not restored: ep107/a.chore: gone'));
    expect(
      File('${tmp.path}/tool.args').readAsStringSync(),
      contains(' --mods=${tmp.path}/mods '),
    );
  });

  test('a failed run gives its first line', () async {
    final j = job('echo "The disk is full." >&2; exit 1');
    expect(await j.run(mod), isFalse);
    expect(j.failure, 'The disk is full.');
  });

  test('cancel closes the input of the tool', () async {
    final j = job('echo "progress: 1/9 textures/a.png"; cat; exit 1');
    j.addListener(() {
      if (j.done == 1) j.cancel();
    });
    expect(await j.run(mod).timeout(const Duration(seconds: 20)), isFalse);
    expect(j.failure, isNull);
  });

  test('the queue prepares each mod once and ends for one that goes', () async {
    for (final id in ['b', 'c']) {
      File('${tmp.path}/mods/$id/metadata.yml')
        ..parent.createSync(recursive: true)
        ..writeAsStringSync('title: $id\napi: 1\ndependencies: [s2]\n');
    }
    PlayerMods.forget();
    for (final id in ['c', 'b', 'pack']) {
      PlayerMods.setOn(id, true);
    }
    // The mod b waits for its input to close.
    final j = job(
      r'echo "$3" >> "$0.runs"; echo "progress: 1/4 textures/a.png"; '
      r'case "$3" in */b) cat; exit 1;; */c) echo full; exit 1;; esac',
    );
    late ModTextureQueue q;
    PlayerMod of(String id) => PlayerMods.all().firstWhere((m) => m.id == id);
    final atB = Completer<void>(), idle = Completer<void>();
    q = ModTextureQueue(
      () {
        if (q.progressOf(of('b'))?.done == 1 && !atB.isCompleted) {
          atB.complete();
        }
        // The failure stays, and nothing waits once the last mod is done.
        if (q.failureOf(of('c')) != null &&
            PlayerMods.all().every((m) => q.progressOf(m) == null) &&
            !idle.isCompleted) {
          idle.complete();
        }
      },
      job: j,
      wanted: () async => {'pack', 'b', 'c'},
    )..look();
    await atB.future.timeout(const Duration(seconds: 20));
    expect(q.progressOf(of('b')), (done: 1, all: 4));
    await q.release('b');
    await idle.future.timeout(const Duration(seconds: 20));
    expect(q.failureOf(of('b')), isNull);
    expect(q.failureOf(of('c')), 'full');
    for (final id in ['pack', 'b', 'c']) {
      expect(q.progressOf(of(id)), isNull);
    }
    final runs = File('${tmp.path}/tool.runs').readAsLinesSync();
    expect(runs, hasLength(3));
    q.close();
  });

  test('a mod that is on and has textures is wanted', () async {
    final game = '${tmp.path}/game';
    File('$game/s2/metadata.yml')
      ..parent.createSync(recursive: true)
      ..writeAsStringSync('');
    PlayerMods.setOn('pack', true);
    expect(await ModTextureJob.wanted(game: game), isEmpty);
    File('${mod.dir}/textures/a.png')
      ..parent.createSync()
      ..writeAsStringSync('');
    expect(await ModTextureJob.wanted(game: game), {'pack'});
    PlayerMods.setOn('pack', false);
    expect(await ModTextureJob.wanted(game: game), isEmpty);
  });

  test('a mod with files of the shipped game is wanted', () async {
    final game = '${tmp.path}/game';
    File('$game/ep107/metadata.yml')
      ..parent.createSync(recursive: true)
      ..writeAsStringSync('');
    File('${mod.dir}/ep107/restore.yml')
      ..parent.createSync()
      ..writeAsStringSync('- {files: [a.chore]}');
    PlayerMods.setOn('pack', true);
    expect(await ModTextureJob.wanted(game: game), {'pack'});
  });

  test('a missing tool is a failure', () async {
    final j = ModTextureJob(tool: '${tmp.path}/none', game: tmp.path);
    expect(await j.run(mod), isFalse);
    expect(j.failure, contains('did not start'));
  });
}
