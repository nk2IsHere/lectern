import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_player/src/app/setup/setup_data.dart';
import 'package:mcsm_player/src/app/setup/setup_update.dart';
import 'package:mcsm_ui/mcsm_ui.dart';

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('mcsm_update'));
  tearDown(() => tmp.deleteSync(recursive: true));

  test('the overlays below the format or in a migration are listed', () {
    void overlay(String name, String meta) =>
        File('${tmp.path}/$name/${SliceOverlays.metadataFile}')
          ..createSync(recursive: true)
          ..writeAsStringSync(meta);
    overlay('s1', 'format: $gameFormat\n');
    overlay('ep101', 'format: 0\n');
    overlay('ep102', 'format: $gameFormat\nmigrating: $gameFormat\n');
    overlay('ep103', 'format: $gameFormat\n');
    Directory('${tmp.path}/loose').createSync();
    expect(overlaysToUpdate(tmp.path), ['ep101', 'ep102']);
    expect(overlaysToUpdate('${tmp.path}/none'), isEmpty);
  });

  test("the tool's lines move each episode and its female overlay", () {
    final u = UpdateProgress(['ep101', 'ep101_female', 'ep102', 's1', 'ep201']);
    expect(u.episodes.keys, ['ep101', 'ep102', 'ep201']);
    u.take('progress: 1/1 migration 1/5 ep101 recook (schedule)');
    expect(u.current, 'ep101');
    u.take('ep101: format 0 to 1 (recook (schedule))');
    expect(u.episodes['ep101'], 0.5);
    u.take('progress: 1/1 migration 2/5 ep101_female remake');
    u.take('progress: 1/1 ep101_female cooking programs');
    expect(u.episodes['ep101'], closeTo(0.75, 1e-9));
    u.take('ep101_female: format 0 to 1 (remake)');
    expect(u.episodes['ep101'], 1);
    u.take('progress: 1/1 migration 3/5 ep102 mark');
    final row = gameFolderRow(
      pending: const ['ep102'],
      update: u,
      running: true,
      onUpdate: () {},
      onShow: () {},
      description: '',
    );
    expect(row.action, 'Updating 2 of 3');
    expect(row.description, startsWith('Updates the converted game'));
    u.take('game: up to date at x');
    expect(u.finished, isTrue);
    expect(u.episodes.values, everyElement(1));
  });

  test('an overlay made over other files of its season is listed', () {
    void overlay(String name, String meta) =>
        File('${tmp.path}/$name/${SliceOverlays.metadataFile}')
          ..createSync(recursive: true)
          ..writeAsStringSync(meta);
    overlay('s1', 'format: $gameFormat\ncontents: "c0"\n');
    overlay(
      'ep101',
      'format: $gameFormat\ndependencies: [s1]\nbase: {s1: "c0"}\n',
    );
    overlay(
      'ep102',
      'format: $gameFormat\ndependencies: [s1]\nbase: {s1: "c9"}\n',
    );
    overlay('ep102.next', 'format: 0\n');
    expect(overlaysToUpdate(tmp.path), ['ep102']);
  });

  test('the lines of a rebuild and of the Metal libraries move their '
      'episode', () {
    final u = UpdateProgress(['ep202', 'ep203']);
    u.take('progress: 1/2 ep202 rebuilding');
    expect(u.current, 'ep202');
    expect(u.episodes['ep202'], closeTo(0.3, 1e-9));
    u.take('ep202: rebased over s2, 4210 files of its own');
    expect(u.episodes['ep202'], 1);
    u.take('progress: 2/2 ep203 compiling Metal libraries');
    expect(u.episodes['ep203'], closeTo(0.5, 1e-9));
    u.take('ep203: Metal libraries added, 1032');
    expect(u.episodes['ep203'], 1);
  });

  test('the row is up to date, an update to start or one in work', () {
    final shown = <String>[];
    UiSettingButton row(List<String> pending, {UpdateProgress? u}) =>
        gameFolderRow(
          pending: pending,
          update: u,
          running: false,
          onUpdate: () => shown.add('update'),
          onShow: () => shown.add('show'),
          description: 'In ~/data.',
        );
    final current = row(const []);
    expect((current.label, current.action), ('Game Folder', 'Up to date'));
    current.onPressed();
    final pending = row(const ['ep101']);
    expect((pending.label, pending.action), ('Update Game Folder', 'Update'));
    pending.onPressed();
    final stopped = row(const [
      'ep101',
    ], u: UpdateProgress(const ['ep101'])..stop('Episode 1 stopped.'));
    expect(
      (stopped.action, stopped.description),
      ('Stopped', 'Episode 1 stopped.'),
    );
    expect(shown, ['show', 'update']);
  });

  test('a conversion that runs or did not finish leads to its tab', () {
    final shown = <String>[];
    // S1's first episode made, its second waiting.
    const episodes = [SetupEpisode.made('ep101'), SetupEpisode('ep102')];
    UiSettingButton row(SetupConversion c) => gameFolderRow(
      pending: const [],
      update: null,
      running: false,
      onUpdate: () => shown.add('update'),
      onShow: () => shown.add('show'),
      description: 'In ~/data.',
      conversion: c,
      onConversion: () => shown.add('conversion'),
    );
    final running = row(
      const SetupConversion(episodes: episodes, running: true),
    );
    expect(
      (running.label, running.action, running.plain),
      ('Game Folder', 'Converting 46 %', true),
    );
    expect(running.description, contains("Game Setup's Conversion tab"));
    running.onPressed();
    final paused = row(const SetupConversion(episodes: episodes, paused: true));
    expect((paused.action, paused.plain), ('Continue', false));
    expect(
      paused.description,
      startsWith(
        'The conversion of the game is '
        'paused at 46 %.',
      ),
    );
    paused.onPressed();
    // A stop on an episode is neither running nor paused.
    expect(
      row(const SetupConversion(episodes: episodes)).description,
      startsWith('The conversion of the game is stopped'),
    );
    final done = row(
      const SetupConversion(
        episodes: [SetupEpisode.made('ep101'), SetupEpisode.made('ep102')],
      ),
    );
    expect(done.action, 'Up to date');
    done.onPressed();
    expect(shown, ['conversion', 'conversion', 'show']);
  });
}
