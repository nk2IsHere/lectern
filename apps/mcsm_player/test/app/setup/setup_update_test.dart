import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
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
}
