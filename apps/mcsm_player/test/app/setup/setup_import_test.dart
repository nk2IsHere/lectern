import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_player/src/app/setup/setup_controller.dart';
import 'package:mcsm_player/src/app/setup/setup_data.dart';
import 'package:mcsm_player/src/app/setup/setup_estimate.dart'
    show overlayBytes;
import 'package:mcsm_player/src/app/setup/setup_import.dart';
import 'package:mcsm_player/src/app/setup/setup_progress.dart';

/// The import of episodes from another computer: its plan, the lines of
/// `mcsm game import`, the row of Settings, Game, its stops and its guard
/// of the overlays in work, over game folders of S2 with Ep201 and with a
/// fake tool.
void main() {
  late Directory tmp;
  late String game, usb;
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('mcsm_import');
    game = '${tmp.path}/game';
    usb = '${tmp.path}/usb/game';
    for (final g in [game, usb]) {
      _overlay(g, 's2', 'format: $gameFormat\ncontents: "c0"\n');
      _episode(g, 'ep201');
    }
    _episode(usb, 'ep202');
    _episode(usb, 'ep202_female', deps: '[ep202, s2]');
    _episode(usb, 'ep203');
  });
  tearDown(() {
    busyOverlays.clear();
    tmp.deleteSync(recursive: true);
  });

  test('a game folder brings the episodes that this one lacks', () {
    final plan = planImport(game, [usb]);
    expect(plan.overlays.map((o) => o.name), [
      'ep202',
      'ep202_female',
      'ep203',
    ]);
    expect(plan.kept, ['ep201']);
    expect(plan.seasons, isEmpty);
    // Each rebuilt overlay counts at least an S2 episode before a balance.
    expect(
      plan.bytes,
      greaterThanOrEqualTo(3 * (overlayBytes[2]!.male ~/ episodeCountOf(2))),
    );
    final empty = planImport('${tmp.path}/new', [usb]);
    expect(empty.seasons.map((s) => s.name), ['s2']);
    expect(empty.overlays, hasLength(4));
    final one = planImport(game, ['$usb/ep203']);
    expect(one.overlays.map((o) => o.name), ['ep203']);
  });

  test("the tool's lines move each episode to the final check", () {
    final p = ImportProgress(planImport(game, [usb]), from: '/Volumes/USB');
    expect(p.states, {'ep202': 'Waiting', 'ep203': 'Waiting'});
    for (final l in [
      'progress: import 1/4 ep201',
      'ep201: this game folder has it; kept (--replace takes it)',
      'progress: import 2/4 ep202',
      'progress: ep202 rebuilding',
      'ep202: rebased over s2, 410 files of its own',
      'progress: ep202 compiling Metal libraries',
    ]) {
      p.take(l);
    }
    expect(p.current, 'ep202');
    expect(p.states['ep202'], '37 %');
    var row = importRow(p: p, running: true, onChoose: () {});
    expect((row.action, row.plain), ('Importing 1 of 2', true));
    expect(row.description, contains('/Volumes/USB'));
    for (final l in [
      'ep202: Metal libraries added, 1032',
      'ep202: taken in',
      'progress: import 3/4 ep202_female',
      'progress: ep202_female rebuilding',
      'ep202_female: rebased over s2, 12 files of its own',
      'ep202_female: taken in',
      'progress: import 4/4 ep203',
      'progress: ep203 rebuilding',
      'ep203: 12 files that it reads from s2 are not in this game folder '
          '(a.glb); to be made again from the install',
      'ep203: left out',
      'import: 2 taken, 1 kept, 1 left out',
    ]) {
      p.take(l);
    }
    expect(p.finished, isTrue);
    expect(p.taken, ['ep202', 'ep202_female']);
    expect(p.states, {'ep202': 'Done', 'ep203': 'Left out'});
    p.unplayable = const [];
    row = importRow(p: p, running: false, onChoose: () {}, onShowLog: () {});
    expect(row.action, 'Choose');
    expect(
      row.description,
      'Lectern took in one episode of /Volumes/USB. The episode select lists '
      'them now. Season Two, Episode 1 was on this computer already and '
      'stayed as it was. '
      'Lectern left out Season Two, Episode 3. It needs files of its season '
      'that this computer does not have. Choose the whole game folder of the '
      'other computer.',
    );
    expect(row.actions.map((a) => a.label), ['Show Log']);
  });

  test('the row waits for another run and refuses a full disk', () async {
    final idle = importRow(
      p: null,
      running: false,
      onChoose: () {},
      busy: 'Lectern is updating the game folder.',
    );
    expect((idle.action, idle.enabled), ('Choose', false));
    final c = SetupController(state: const SetupState());
    await c.importEpisodes(
      [usb],
      game: game,
      tool: '${tmp.path}/none',
      log: File('${tmp.path}/logs/setup.log'),
      freeBytes: (_) async => 1000000000,
    );
    expect(c.imports!.stopped, startsWith('The disk of '));
    expect(c.imports!.stopped, contains('has 1 GB free'));
    expect(File('${tmp.path}/logs/setup.log').existsSync(), isFalse);
    final row = importRow(p: c.imports, running: false, onChoose: () {});
    expect(row.example, isNull);
  });

  test('a stop says where and why, and the overlays in work are busy until '
      'each is taken in', () async {
    final busyAt = <String, Set<String>>{};
    final c = SetupController(state: const SetupState());
    var changes = 0;
    c.folderChanged.addListener(() => changes++);
    c.addListener(() {
      final cur = c.imports?.current;
      if (cur != null) busyAt.putIfAbsent(cur, () => {...busyOverlays});
    });
    final tool = _tool(tmp, [
      'progress: import 1/4 ep201',
      'ep201: this game folder has it; kept (--replace takes it)',
      'progress: import 2/4 ep202',
      'progress: ep202 rebuilding',
      'ep202: rebased over s2, 410 files of its own',
      'ep202: taken in',
      'progress: import 3/4 ep202_female',
      'progress: ep202_female rebuilding',
      'Unhandled exception:',
      'FileSystemException: Cannot open file, path = x (OS Error: Input/output '
          'error, errno = 5)',
    ], code: 255);
    await c.importEpisodes(
      [usb],
      game: game,
      tool: tool,
      log: File('${tmp.path}/logs/setup.log'),
      freeBytes: (_) async => 1 << 50,
    );
    expect(
      File('${tmp.path}/args.txt').readAsStringSync().trim(),
      'game import --out=$game --stop-with-stdin $usb',
    );
    // Ep201 is this folder's and is never busy.
    expect(busyAt['ep202'], {'ep202', 'ep202_female', 'ep203'});
    expect(busyAt['ep202_female'], {'ep202_female', 'ep203'});
    expect(busyOverlays, isEmpty);
    expect(changes, 2);
    final p = c.imports!;
    expect(
      p.stopped,
      'The import stopped at Season Two, Episode 2 with the error '
      '"FileSystemException: Cannot open file, path = x (OS Error: '
      'Input/output error, errno = 5)". The episodes taken in so far are '
      'kept. Show Log has the details.',
    );
    expect(p.states['ep202'], 'Stopped');
    expect(p.check, 'Stopped');
    expect(c.importing, isFalse);
    final row = importRow(p: p, running: false, onChoose: () {});
    expect((row.action, row.description), ('Choose', p.stopped));
    expect(
      importStopText(StopKind.diskFull, at: 'ep203', disk: '~/g'),
      startsWith(
        'The import stopped at Season Two, Episode 3. The disk of '
        '~/g is full.',
      ),
    );
  });

  test(
    'the final check finds an episode taken in that does not play',
    () async {
      // The fake tool leaves Ep203 made over another season.
      final tool = _tool(tmp, [
        'progress: import 1/1 ep203',
        'progress: ep203 rebuilding',
        '\$ cp -R $usb/ep203 $game/ep203',
        '\$ sed -i.x s/c0/c9/ $game/ep203/metadata.yml',
        'ep203: rebased over s2, 4 files of its own',
        'ep203: taken in',
        'import: 1 taken, 0 kept, 0 left out',
      ]);
      final c = SetupController(state: const SetupState());
      await c.importEpisodes(
        ['$usb/ep203'],
        game: game,
        tool: tool,
        log: File('${tmp.path}/logs/setup.log'),
        freeBytes: (_) async => 1 << 50,
      );
      final p = c.imports!;
      expect(p.unplayable, ['ep203']);
      expect(p.check, 'Failed');
      expect(
        importDoneText(p),
        endsWith(
          'Lectern does not play Season Two, Episode 3 as it is. Update '
          'Game Folder makes it right.',
        ),
      );
    },
  );
}

void _overlay(String game, String name, String meta) =>
    File('$game/$name/${SliceOverlays.metadataFile}')
      ..createSync(recursive: true)
      ..writeAsStringSync(meta);

/// An episode of S2 with a manifest, made over the season `c0` unless
/// [base].
void _episode(
  String game,
  String name, {
  String deps = '[s2]',
  String base = 'c0',
}) {
  _overlay(
    game,
    name,
    'format: $gameFormat\ndependencies: $deps\nbase: {s2: "$base"}\n',
  );
  File('$game/$name/manifest.json').writeAsStringSync('{}');
}

/// A fake `mcsm` that records its arguments, prints [lines] and exits with
/// [code]. A line that starts with `$ ` runs as a command.
String _tool(Directory tmp, List<String> lines, {int code = 0}) {
  final f = File('${tmp.path}/mcsm')
    ..writeAsStringSync(
      '#!/bin/sh\n'
      'echo "\$@" > ${tmp.path}/args.txt\n'
      '${[for (final l in lines) l.startsWith(r'$ ') ? l.substring(2) : "echo '$l'"].join('\n')}\n'
      'exit $code\n',
    );
  Process.runSync('chmod', ['+x', f.path]);
  return f.path;
}
