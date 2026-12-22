@TestOn('!windows')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_player/src/app/mods/mod_texture_job.dart';

void main() {
  late Directory tmp;
  late PlayerMod mod;

  /// A tool of shell [lines] in place of `mcsm`.
  ModTextureJob job(String lines) {
    final f = File('${tmp.path}/tool')
      ..writeAsStringSync('#!/bin/sh\n$lines\n');
    Process.runSync('chmod', ['+x', f.path]);
    return ModTextureJob(tool: f.path, game: '${tmp.path}/game');
  }

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('texture_job');
    File('${tmp.path}/mods/pack/metadata.yml')
      ..parent.createSync(recursive: true)
      ..writeAsStringSync('title: Pack\napi: 1\ndependencies: [s2]\n');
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

  test('a failed run gives its first line and no unfinished folder', () async {
    final j = job(
      'mkdir -p "${mod.prepared}.part"; '
      'echo "The disk is full." >&2; exit 1',
    );
    expect(await j.run(mod), isFalse);
    expect(j.failure, 'The disk is full.');
    expect(Directory('${mod.prepared}.part').existsSync(), isFalse);
  });

  test('cancel closes the input of the tool', () async {
    final j = job('echo "progress: 1/9 textures/a.png"; cat; exit 1');
    j.addListener(() {
      if (j.done == 1) j.cancel();
    });
    expect(await j.run(mod).timeout(const Duration(seconds: 20)), isFalse);
    expect(j.failure, isNull);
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

  test('a missing tool is a failure', () async {
    final j = ModTextureJob(tool: '${tmp.path}/none', game: tmp.path);
    expect(await j.run(mod), isFalse);
    expect(j.failure, contains('did not start'));
  });
}
