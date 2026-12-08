import 'dart:convert';
import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_tool/src/game/game_folder.dart';
import 'package:mcsm_tool/src/game/game_metadata.dart';
import 'package:mcsm_tool/src/game/game_remake.dart';
import 'package:mcsm_tool/src/game/game_update.dart';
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
    // The manifests had no record of the files: the build added one, so
    // each episode lists its own.
    expect(slicePaths('$game/ep1'), [
      'animations/clip.glb',
      // Its asset list, the cook's agents and symbol names and the record of
      // what it reads from its season, beside the slice's files.
      'assets.json',
      'audio/banks/b/bank.json',
      'audio/banks/b/events.json',
      'cooked/agents.json',
      'cooked/base.json',
      'cooked/symbols.json',
      'manifest.json',
      'textures/shared.png',
    ]);
    // Every file reads back through the lookup as the slice's.
    for (final s in sources) {
      expect(await checkGameEpisode(game, s), isEmpty, reason: s.name);
    }
    expect(
      sliceGameFile('$game/ep1', 'audio/banks/b/events.json')!.readAsString(),
      'events',
    );
  });

  test('a packed slice checks against its episode', () async {
    for (final e in ['ep1', 'ep2']) {
      write('slices/$e/manifest.json', '{"slice": "$e"}');
      write('slices/$e/textures/shared.png', 'same');
    }
    write('slices/ep2/animations/clip.glb', 'ep2 clip');
    final game = '${tmp.path}/game';
    final sources = [
      for (final e in ['ep1', 'ep2'])
        (season: 's1', name: e, dir: '${tmp.path}/slices/$e'),
    ];
    await buildGameFolder(game, sources);
    for (final s in sources) {
      packOverlay(s.dir);
      expect(PackedLayer.packedAt(s.dir), isTrue);
      expect(await checkGameEpisode(game, s), isEmpty, reason: s.name);
    }
    write('game/ep2/animations/clip.glb', 'other clip');
    SliceOverlays.forget('$game/ep2');
    expect(await checkGameEpisode(game, sources[1]), [
      'differs: animations/clip.glb',
    ]);
  });

  test('a new overlay is started on its season and taken whole', () async {
    write('slices/ep1/manifest.json', '{"slice": "ep1"}');
    write('slices/ep1/textures/shared.png', 'same');
    final game = '${tmp.path}/game';
    await buildGameFolder(game, [
      (season: 's1', name: 'ep1', dir: '${tmp.path}/slices/ep1'),
    ]);
    write('female/manifest.json', '{"slice": "ep1_female"}');
    write('female/textures/shared.png', 'same');
    write('female/textures/jesse.png', 'her');
    final ep = '$game/ep1_female';
    startOverlay(ep, 's1');
    await mergeEpisode(ep, '${tmp.path}/female', (at: 'abcd1234', step: 'x'));
    expect(SliceOverlays.dependenciesOf(overlayMetadata(ep)!), ['s1']);
    expect(lastMade(overlayMetadata(ep)), 'abcd1234');
    expect(File('$ep/textures/jesse.png').readAsStringSync(), 'her');
    // What its season holds stays there.
    expect(File('$ep/textures/shared.png').existsSync(), isFalse);
    expect(sliceGameFile(ep, 'textures/shared.png')!.readAsString(), 'same');
    // An existing overlay keeps its metadata.
    startOverlay(ep, 's2');
    expect(SliceOverlays.dependenciesOf(overlayMetadata(ep)!), ['s1']);
  });

  test("a slice's reslice record becomes its episode's made steps", () async {
    write('slices/ep1/manifest.json', '{}');
    write(
      'slices/ep1/RESLICE_COMMAND.txt',
      'mcsm slice s1 --episode=Minecraft101\n'
          '# 2026-11-23 (main 952d20bf): programs cooked "again"\n\n'
          '# overlay graft (fix-s1open 961c1c75)\n',
    );
    final game = '${tmp.path}/game';
    await buildGameFolder(game, [
      (season: 's1', name: 'ep1', dir: '${tmp.path}/slices/ep1'),
    ]);
    final meta = overlayMetadata('$game/ep1');
    expect(provenanceOf(meta).map((s) => s.at), [null, '952d20bf', null]);
    expect(provenanceOf(meta)[1].step, contains('"again"'));
    expect(lastMade(meta), '952d20bf');
    expect(File('$game/ep1/RESLICE_COMMAND.txt').existsSync(), isFalse);
    expect(slicePaths('$game/ep1'), [
      'assets.json',
      'cooked/agents.json',
      'cooked/base.json',
      'cooked/symbols.json',
      'manifest.json',
    ]);
  });

  test("tidy leaves the slicer's report parts to the slice report", () {
    write(
      'game/ep1/manifest.json',
      '{"slice": "ep1", "converter": "3g-r2", "profile": {"episodeSet": "M", '
          '"enabledSets": ["a"]}, "warnings": ["w"], "agents": [], '
          '"assets": [{"source": "x.anm", "kind": "animation", "outputs": '
          '["animations/s/x.glb"], "via": ["chore:c"]}, {"source": "v.wav", '
          '"kind": "voice", "outputs": ["audio/voice/v.mp3"], "numSamples": 9}], '
          '"files": {"anm": ["x.anm"], "d3dmesh": ["r.d3dmesh"]}, '
          '"references": [{"ref": "aa", "event": "event:/e"}], "unresolved": '
          '[{"ref": "Bob", "kind": "agent", "reason": "not in scene"}, '
          '{"ref": "y.anm", "kind": "handle", "reason": "named, but not in '
          'this boot"}]}',
    );
    write('game/ep1/audit.json', '{"count": 0}');
    final ep1 = '${tmp.path}/game/ep1';
    final reportAt = '${tmp.path}/reports/ep1.json';
    expect(tidyEpisode(ep1, reportTo: reportAt), isNotNull);
    final m = jsonDecode(File('$ep1/manifest.json').readAsStringSync()) as Map;
    // The agents are cooked beside it (cooked/agents.json).
    expect(m.keys, ['profile', 'unresolved']);
    expect(File('$ep1/cooked/agents.json').existsSync(), isTrue);
    expect(m['profile'], {'episodeSet': 'M'});
    // Its assets and files are its assets.json, one entry a file: a walked
    // file with its type, nothing only reports need.
    expect(sliceAssets(ep1), [
      {
        'source': 'x.anm',
        'kind': 'animation',
        'outputs': ['animations/s/x.glb'],
        'type': 'anm',
      },
      {
        'source': 'v.wav',
        'kind': 'voice',
        'outputs': ['audio/voice/v.mp3'],
      },
      {'source': 'r.d3dmesh', 'type': 'd3dmesh'},
    ]);
    expect(
      File('$ep1/assets.json').readAsLinesSync().length,
      5,
      reason: 'one entry a line',
    );
    // The player's missing names stay.
    expect(m['unresolved'], [
      {
        'ref': 'y.anm',
        'kind': 'handle',
        'reason': 'named, but not in this boot',
      },
    ]);
    expect(File('$ep1/audit.json').existsSync(), isFalse);
    final report = jsonDecode(File(reportAt).readAsStringSync()) as Map;
    expect(report.keys.toSet(), {
      'warnings',
      'audit',
      'references',
      'unresolved',
      'via',
    });
    // In form, it stays as it is.
    expect(tidyEpisode(ep1, reportTo: reportAt), isNull);
  });

  test('a file and its sidecars stay together', () async {
    for (final e in ['ep1', 'ep2', 'ep3']) {
      write('slices/$e/manifest.json', '{}');
      write('slices/$e/animations/s/clip.json', 'same sidecar');
    }
    write('slices/ep1/animations/s/clip.glb', 'common');
    write('slices/ep2/animations/s/clip.glb', 'common');
    write('slices/ep3/animations/s/clip.glb', 'ep3 clip');
    final game = '${tmp.path}/game';
    final sources = [
      for (final e in ['ep1', 'ep2', 'ep3'])
        (season: 's1', name: e, dir: '${tmp.path}/slices/$e'),
    ];
    await buildGameFolder(game, sources);
    // ep3's clip differs, so its sidecar goes with it, though the same.
    expect(
      File('$game/ep3/animations/s/clip.json').readAsStringSync(),
      'same sidecar',
    );
    for (final s in sources) {
      expect(await checkGameEpisode(game, s), isEmpty, reason: s.name);
    }
  });

  test('two spellings of one file count as one path', () async {
    // Each slice has its boot, so none counts as a mod on the others.
    for (final e in ['ep1', 'ep2', 'ep3']) {
      write('slices/$e/manifest.json', '{}');
    }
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
    await mergeEpisode('$game/ep1', made, (at: 'abcd1234', step: 'remade'));
    expect(lastMade(overlayMetadata('$game/ep1')), 'abcd1234');
    expect(SliceOverlays.dependenciesOf(overlayMetadata('$game/ep1')), ['s1']);
    // The shared file stays the season's alone; the new one is ep1's.
    expect(File('$game/ep1/textures/shared.png').existsSync(), isFalse);
    expect(
      sliceGameFile('$game/ep1', 'animations/new.glb')!.readAsString(),
      'new clip',
    );
    expect(
      sliceGameFile('$game/ep1', 'textures/shared.png')!.readAsString(),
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

  test('a take of a copy keeps its cooked records fresh', () async {
    write('slices/ep1/manifest.json', '{"slice": "ep1"}');
    write('slices/ep1/json/prop/x.prop.json', '{}');
    final game = '${tmp.path}/game';
    await buildGameFolder(game, [
      (season: 's1', name: 'ep1', dir: '${tmp.path}/slices/ep1'),
    ]);
    final ep = '$game/ep1', copy = '${tmp.path}/copy';
    final old = DateTime(2020);
    for (final f in Directory(
      game,
    ).listSync(recursive: true).whereType<File>()) {
      f.setLastModifiedSync(old);
    }
    for (final k in cookedNames) {
      write('game/ep1/cooked/$k.json', '{}');
    }
    expect(staleRecords(ep, 0), isEmpty);
    // A cook in the copy changes no record, so the take changes none.
    copyEpisode(ep, copy);
    write('copy/cooked/shaders/x.frag', 'cooked');
    await mergeEpisode(ep, copy, (at: 'abcd1234', step: 'cooked again'));
    expect(staleRecords(ep, 0), isEmpty);
  });

  test("a copy and take leave a mod's files in the mod", () async {
    write('slices/ep1/manifest.json', '{"slice": "ep1"}');
    write('slices/ep1/scripts/Own.luac', 'own');
    final game = '${tmp.path}/game';
    await buildGameFolder(game, [
      (season: 's1', name: 'ep1', dir: '${tmp.path}/slices/ep1'),
    ]);
    write('mod/metadata.yml', 'dependencies: [s1]');
    write('mod/s1/scripts/Menu.lua', 'mod');
    write('game/ui.yml', 'path: ${tmp.path}/mod');
    final ep = '$game/ep1', copy = '${tmp.path}/copy';
    SliceOverlays.forget(ep);
    expect(slicePaths(ep), contains('scripts/Menu.lua'));
    copyEpisode(ep, copy);
    expect(File('$copy/scripts/Own.luac').existsSync(), isTrue);
    expect(File('$copy/scripts/Menu.lua').existsSync(), isFalse);
    await mergeEpisode(ep, copy, (at: 'abcd1234', step: 'taken'));
    expect(File('$ep/scripts/Menu.lua').existsSync(), isFalse);
    expect(slicePaths(ep), contains('scripts/Menu.lua'));
    // The check compares the slice with the episode without its mods.
    final slice = (season: 's1', name: 'ep1', dir: '${tmp.path}/slices/ep1');
    expect(await checkGameEpisode(game, slice), isEmpty);
    expect(slicePaths(ep), contains('scripts/Menu.lua'));
  });

  test('a remake into an archive goes in over a packed season', () async {
    for (final e in ['ep1', 'ep2']) {
      write('slices/$e/manifest.json', '{"slice": "$e"}');
      write('slices/$e/textures/shared.png', 'same');
    }
    final game = '${tmp.path}/game';
    final sources = [
      for (final e in ['ep1', 'ep2'])
        (season: 's1', name: e, dir: '${tmp.path}/slices/$e'),
    ];
    await buildGameFolder(game, sources);
    final old = DateTime(2020);
    for (final f in Directory(
      game,
    ).listSync(recursive: true).whereType<File>()) {
      f.setLastModifiedSync(old);
    }
    for (final k in cookedNames) {
      write('game/ep1/cooked/$k.json', '{}');
    }
    for (final o in ['s1', 'ep1', 'ep2']) {
      packOverlay('$game/$o');
    }
    for (final s in sources) {
      expect(await checkGameEpisode(game, s), isEmpty, reason: s.name);
    }
    final ep = '$game/ep1';
    expect(staleRecords(ep, 0), isEmpty);
    // A packed remake that keeps the shared texture and adds a clip.
    write('made/manifest.json', '{"slice": "ep1", "again": true}');
    write('made/textures/shared.png', 'same');
    write('made/animations/new.glb', 'new clip ' * 100);
    final made = '${tmp.path}/made';
    packOverlay(made);
    expect(await remakeChanges(ep, made), isEmpty);
    await mergeEpisode(ep, made, (at: 'abcd1234', step: 'remade'));
    expect(
      [for (final e in Directory(ep).listSync()) e.path.split('/').last]
        ..sort(),
      ['cooked.zip', 'ep1.zip', 'metadata.yml'],
    );
    final layer = PackedLayer.at(ep)!;
    expect(layer.archive!.names(), [
      'manifest.json',
      'assets.json',
      'animations/new.glb',
    ]);
    final clip = sliceGameFile(ep, 'animations/new.glb')!;
    expect(clip.crc, overlayGameFile(made, 'animations/new.glb')!.crc);
    expect(clip.readAsString(), 'new clip ' * 100);
    expect(sliceGameFile(ep, 'textures/shared.png')!.readAsString(), 'same');
    // The take cooks the agents and the symbols where the slice has none.
    expect(staleRecords(ep, 0), ['branches', 'schedule']);
    write('game/ep1/json/prop/x.prop.json', '{}');
    SliceOverlays.forget(ep);
    expect(staleRecords(ep, 0), cookedNames);
    File('$ep/json/prop/x.prop.json').deleteSync();
    // A copy holds the packed view, and a take of it into a folder makes
    // the episode a folder again.
    final copy = '${tmp.path}/copy';
    copyEpisode(ep, copy);
    expect(File('$copy/textures/shared.png').readAsStringSync(), 'same');
    expect(File('$copy/animations/new.glb').lengthSync(), 900);
    await mergeEpisode(ep, copy, (
      at: 'abcd1234',
      step: 'taken',
    ), intoArchive: false);
    expect(PackedLayer.packedAt(ep), isFalse);
    expect(
      File('$ep/animations/new.glb').readAsStringSync(),
      'new clip ' * 100,
    );
    expect(File('$ep/textures/shared.png').existsSync(), isFalse);
  });
}
