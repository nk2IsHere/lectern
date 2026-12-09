import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:test/test.dart';

/// Routes recorded on another computer hold that computer's slice path.
void main() {
  late Directory tmp;
  late String data;
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('portable_slice');
    data = tmp.path.replaceAll(r'\', '/');
    for (final rel in [
      'converted/game/ep201/metadata.yml',
      'converted/game/ep101_female/metadata.yml',
      'converted/s1/slices/adv_forestTreehouse/manifest.json',
    ]) {
      (File(
        '$data/$rel',
      )..parent.createSync(recursive: true)).writeAsStringSync('');
    }
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  String resolve(String path, List<String> notes) =>
      resolveSlice(path, data: data, note: notes.add);

  const foreign = {
    'macOS': '/Users/someone/Desktop/mcsm/data/converted/game/ep201',
    'Linux': '/mnt/storage/mcsm/data/converted/game/ep201/',
    'Windows': r'Q:\mcsm\data\converted\game\ep201',
    'Windows with forward slashes': 'Q:/mcsm/data/converted/game/ep201',
  };
  for (final MapEntry(key: os, value: path) in foreign.entries) {
    test('a $os path is the overlay of the same name here', () {
      final notes = <String>[];
      expect(resolve(path, notes), '$data/converted/game/ep201');
      expect(notes, hasLength(1));
      expect(notes.single, contains('$data/converted/game/ep201'));
    });
  }

  test('an old slice folder of another computer is the overlay here', () {
    final notes = <String>[];
    expect(
      resolve(r'Q:\mcsm\data\converted\s1\slices\ep101_female', notes),
      '$data/converted/game/ep101_female',
    );
    expect(
      resolve('/Users/x/data/converted/s1/slices/adv_forestTreehouse', notes),
      '$data/converted/s1/slices/adv_forestTreehouse',
    );
    expect(notes, hasLength(2));
  });

  test('a bare overlay name is the overlay without a note', () {
    final notes = <String>[];
    expect(resolve('ep201', notes), '$data/converted/game/ep201');
    expect(notes, isEmpty);
  });

  test("an episode's base is refused with the layers to play", () {
    File('$data/converted/game/ep102/metadata.yml')
      ..createSync(recursive: true)
      ..writeAsStringSync('dependencies: [s1]\noptions: [male, female]\n');
    expect(
      () => resolve('ep102', []),
      throwsA(
        isA<NotPlayable>().having(
          (e) => e.message,
          'message',
          'ep102 is the base of an episode, which does not play alone. Play '
              'one of its layers: ep102_male or ep102_female.',
        ),
      ),
    );
    expect(() => resolve('ep103', []), throwsA(isA<NotPlayable>()));
    expect(resolve('ep102_male', []), 'ep102_male');
  });

  test('a folder that exists stays as it is', () {
    final notes = <String>[];
    final here = '$data/converted/s1/slices/adv_forestTreehouse';
    expect(resolve(here, notes), here);
    expect(notes, isEmpty);
  });

  test('an unknown name stays as it is', () {
    final notes = <String>[];
    expect(
      resolve('/Users/x/data/converted/game/ep999', notes),
      '/Users/x/data/converted/game/ep999',
    );
    expect(notes, isEmpty);
  });

  test('a recording keeps the name of an overlay of the game folder', () {
    expect(recordedSlice('$data/converted/game/ep201', data: data), 'ep201');
    expect(
      resolveSlice(
        recordedSlice('$data/converted/game/ep201/', data: data),
        data: data,
      ),
      '$data/converted/game/ep201',
    );
    final work = '$data/work/slice-x/ep201';
    expect(recordedSlice(work, data: data), work);
    final old = '$data/converted/s1/slices/adv_forestTreehouse';
    expect(recordedSlice(old, data: data), old);
  });
}
