import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_tool/src/game/game_metadata.dart';
import 'package:mcsm_tool/src/game/game_stage.dart';
import 'package:mcsm_tool/src/game/game_update.dart';
import 'package:test/test.dart';

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('game_update'));
  tearDown(() => tmp.deleteSync(recursive: true));

  void write(String rel, String text) => (File(
    '${tmp.path}/$rel',
  )..parent.createSync(recursive: true)).writeAsStringSync(text);

  test("a season's hold holds its episodes' remakes", () {
    write('game/s2/metadata.yml', 'hold: "captures first"\n');
    write('game/ep201/metadata.yml', 'dependencies: [s2]\n');
    write('game/ep201/manifest.json', '{}');
    expect(holdOf('${tmp.path}/game/ep201'), 's2: captures first');
  });

  test('a refused remake is a step of the provenance, the hold kept', () {
    write(
      'game/ep201/metadata.yml',
      'hold: "look first"\ndependencies: [s2]\n'
          'provenance:\n  - at: aaaaaaaa\n    step: "made"\n',
    );
    final ep = '${tmp.path}/game/ep201';
    recordStep(ep, (at: 'bbbbbbbb', step: 'left as it was'));
    final m = overlayMetadata(ep);
    expect(lastMade(m), 'bbbbbbbb');
    expect(m!['hold'], 'look first');
    expect(SliceOverlays.dependenciesOf(m), ['s2']);
  });

  test('a commit of digits alone reads back as a commit', () {
    write('game/ep1/metadata.yml', 'dependencies: [s1]\n');
    final ep = '${tmp.path}/game/ep1';
    recordStep(ep, (at: '62025268', step: 'cooked'));
    expect(lastMade(overlayMetadata(ep)), '62025268');
    // As an earlier writer left it, unquoted.
    write(
      'game/ep1/metadata.yml',
      'dependencies: [s1]\nprovenance:\n  - at: 62025268\n    step: "x"\n',
    );
    expect(lastMade(overlayMetadata(ep)), '62025268');
  });

  test('cooked records are stale when missing or older than the records', () {
    write('game/s1/metadata.yml', '# the season\n');
    write('game/ep1/metadata.yml', 'dependencies: [s1]\n');
    write('game/ep1/manifest.json', '{}');
    final ep = '${tmp.path}/game/ep1';
    for (final k in cookedNames) {
      write('game/ep1/cooked/$k.json', '{}');
    }
    final old = DateTime(2020);
    for (final f in Directory(ep).listSync(recursive: true).whereType<File>()) {
      if (!f.path.contains('/cooked/')) f.setLastModifiedSync(old);
    }
    expect(staleRecords(ep, 0), isEmpty);
    // A record edited after the cook.
    write('game/ep1/json/prop/x.prop.json', '{}');
    expect(staleRecords(ep, 0), cookedNames);
    // The season's newer than the cook too.
    expect(
      staleRecords(ep, DateTime(2100).millisecondsSinceEpoch),
      cookedNames,
    );
  });

  test(
    'a make cooks the records before the scenes, the schedule after',
    () async {
      final calls = <List<String>>[];
      final made = await makeSlice(
        (season: 's1', name: 'ep1', args: const ['--episode=1']),
        installs: {
          's1': '${tmp.path}/installs/s1',
          's2': '${tmp.path}/installs/s2',
        },
        staging: '${tmp.path}/staging',
        runSlicer: (args) async {
          calls.add(args);
          return 0;
        },
        progress: (_) {},
      );
      expect(made, '${tmp.path}/staging/slices/ep1');
      expect(calls.map((c) => c.take(2).join(' ')), [
        'slice ${tmp.path}/installs/s1',
        'cook $made',
        'cook $made',
        'cook $made',
      ]);
      expect(calls[1].skip(2), ['--agents', '--symbols', '--branches']);
      expect(calls[2].skip(2), ['--programs', '--progress']);
      expect(calls[3].skip(2), ['--schedule']);
    },
  );

  test('a staged slice whose cook finished is taken again', () async {
    final calls = <List<String>>[];
    final lines = <String>[];
    Future<String?> make(
      Map<String, String> installs, {
      String commit = 'abc',
    }) => makeSlice(
      (season: 's1', name: 'ep1', args: const ['--episode=1']),
      installs: installs,
      staging: '${tmp.path}/staging',
      commit: commit,
      runSlicer: (args) async {
        calls.add(args);
        if (args.first == 'slice') {
          Directory(
            '${tmp.path}/staging/slices/ep1',
          ).createSync(recursive: true);
        }
        return 0;
      },
      progress: lines.add,
    );
    final installs = {'s1': '${tmp.path}/installs/s1'};
    final made = await make(installs);
    expect(File('$made.$madeOk').existsSync(), isTrue);
    calls.clear();
    lines.clear();
    expect(await make(installs), made);
    expect(calls, isEmpty);
    expect(lines, ['ep1 taking the staged slice']);
    // Another install makes it again.
    expect(await make({'s1': '${tmp.path}/other'}), made);
    expect(calls.first.take(2), ['slice', '${tmp.path}/other']);
    // So does another commit of the tool.
    calls.clear();
    expect(await make({'s1': '${tmp.path}/other'}, commit: 'def'), made);
    expect(calls.first.first, 'slice');
  });

  test('a staged slice without its mark is deleted, its mark first', () {
    final staging = '${tmp.path}/staging';
    final s = (season: 's1', name: 'ep1', args: const ['--episode=1']);
    final installs = {'s1': '${tmp.path}/installs/s1'};
    final record = stagedRecord(
      s,
      installs: installs,
      intoArchive: true,
      commit: 'abc',
    );
    for (final n in ['ep1', 'ep2', 'ep3']) {
      Directory('$staging/slices/$n').createSync(recursive: true);
    }
    File('$staging/slices/ep1.$madeOk').writeAsStringSync(record);
    File('$staging/slices/ep3.$madeOk').writeAsStringSync('half');
    // A mark whose folder is gone, as a stop within a deletion leaves.
    File('$staging/slices/ep4.$madeOk').writeAsStringSync(record);
    final swept = sweepStaging(staging, {'ep1': record, 'ep3': record});
    expect(swept.kept, ['ep1']);
    expect(swept.dropped, ['ep2', 'ep3', 'ep4']);
    expect(
      Directory('$staging/slices').listSync().map((e) => baseNameOf(e.path)),
      unorderedEquals(['ep1', 'ep1.$madeOk']),
    );
  });

  test('records older than the season are written again with their bytes', () {
    final ep = '${tmp.path}/game/ep1';
    final old = DateTime(2026), season = DateTime(2026, 2);
    for (final k in cookedNames) {
      File('$ep/cooked/$k.json')
        ..createSync(recursive: true)
        ..writeAsStringSync('{"$k": 1}')
        ..setLastModifiedSync(old);
    }
    restampRecords(ep, season.millisecondsSinceEpoch);
    for (final k in cookedNames) {
      final f = File('$ep/cooked/$k.json');
      expect(f.readAsStringSync(), '{"$k": 1}');
      expect(f.lastModifiedSync().isAfter(season), isTrue);
    }
    expect(Directory('$ep/cooked').listSync().length, cookedNames.length);
  });
}
