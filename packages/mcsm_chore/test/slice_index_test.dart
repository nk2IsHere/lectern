import 'dart:convert';
import 'dart:io';

import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:test/test.dart';

import 'package:mcsm_chore/testing.dart';

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('slice_index'));
  tearDown(() => dir.deleteSync(recursive: true));

  void write(String path, Object json) {
    File('${dir.path}/$path')
      ..createSync(recursive: true)
      ..writeAsStringSync(jsonEncode(json));
  }

  void slice() {
    write('manifest.json', {
      'agents': [
        {
          'name': 'Olivia',
          'kind': 'character',
          'skeleton': 'skM1_olivia.skl',
          'translation': [1.0, 0.0, 0.0],
          'rotation': [0.0, 0.0, 0.0, 1.0],
        },
        {'name': 'cam_A', 'kind': 'camera', 'skeleton': null},
      ],
      'references': [
        {
          'ref': 'aaaa000000000001',
          'kind': 'SoundEventData',
          'event': 'event:/x',
        },
      ],
    });
    write('skeletons/skM1_olivia.json', {
      'joints': [
        {
          'name': 'r',
          'parent': -1,
          'localPos': [0.0, 1.0, 0.0],
          'localQuat': [0.0, 0.0, 0.0, 1.0],
          'resourceGroups': {'AG_Root': 1.0},
        },
        {
          'name': 'h',
          'parent': 0,
          'localPos': [0.0, 0.5, 0.0],
          'localQuat': [0.0, 0.0, 0.0, 1.0],
          'resourceGroups': {'AG_Face': 0.5},
        },
      ],
    });
    write('json/chore/a.chore.json', file(chore('a.chore', 2, [], [])));
    File('${dir.path}/animations/skM1_olivia/walk.glb')
      ..createSync(recursive: true)
      ..writeAsBytesSync(
        glbBytes(nodes: ['r', 'h'], animations: [], extras: {'length': 1.0}),
      );
    write('json/landb/x_english.landb.json', {
      'root': {
        'mLanguageResources': {
          r'$map': [
            [
              7,
              {
                'mResName': {r'$sym': 'bbbb000000000007', 'name': '7.lang'},
                'mID': 7,
                'mhAnimation': {r'$handle': '0000000000000000', 'file': ''},
                'mResolvedLocalData': {'mPrefix': 'OLIVIA', 'mText': 'Hi.'},
                'mFlags': 72,
              },
            ],
            [
              8,
              {
                'mResName': {r'$sym': 'bbbb000000000008', 'name': '8.lang'},
                'mID': 8,
                'mhAnimation': {r'$handle': '1234', 'file': '5.anm'},
                'mResolvedLocalData': {'mPrefix': 'JESSE', 'mText': 'Yo.'},
                'mFlags': 72,
              },
            ],
          ],
        },
      },
    });
  }

  test('agents, skeletons, chores, clips, lines and events', () {
    slice();
    final s = SliceIndex(dir.path);
    expect(s.agent('olivia')!.name, 'Olivia');
    expect(s.agent('Olivia')!.skeleton, 'skM1_olivia');
    expect(s.agent('cam_A')!.skeleton, isNull);
    final sk = s.skeleton('skM1_olivia')!;
    expect(sk.joints.map((j) => j.name), ['r', 'h']);
    expect(sk.joints[1].resourceGroups, {'AG_Face': 0.5});
    expect(sk.joints[0].rest.translation.y, 1);
    expect(s.chore('a.chore')!.name, 'a.chore');
    expect(identical(s.chore('a.chore'), s.chore('a.chore')), isTrue);
    expect(s.chore('missing.chore'), isNull);
    expect(s.clip('skM1_olivia', 'walk.anm')!.joints, ['r', 'h']);
    expect(s.clip('skM1_olivia', 'nope.anm'), isNull);
    final l = s.line('bbbb000000000007')!;
    expect((l.id, l.speaker, l.text, l.clip), (7, 'OLIVIA', 'Hi.', '7'));
    // A line borrowing another recording plays that clip.
    expect(s.line('bbbb000000000008')!.clip, '5');
    expect(s.eventPath('aaaa000000000001'), 'event:/x');
  });

  group('errors name the file (plan global constraint)', () {
    test('a missing manifest', () {
      expect(
        () => SliceIndex(dir.path),
        throwsA(
          isA<FormatException>().having(
            (e) => '$e',
            'msg',
            contains('manifest.json'),
          ),
        ),
      );
    });

    test('a malformed chore and a broken clip', () {
      slice();
      File(
        '${dir.path}/json/chore/bad.chore.json',
      ).writeAsStringSync('{"root": {"\$type": "Chore"}}');
      final s = SliceIndex(dir.path);
      expect(
        () => s.chore('bad.chore'),
        throwsA(
          isA<FormatException>().having(
            (e) => '$e',
            'msg',
            contains('bad.chore.json'),
          ),
        ),
      );
      File(
        '${dir.path}/animations/skM1_olivia/broken.glb',
      ).writeAsBytesSync([1, 2, 3]);
      expect(
        () => s.clip('skM1_olivia', 'broken.anm'),
        throwsA(
          isA<FormatException>().having(
            (e) => '$e',
            'msg',
            contains('broken.glb'),
          ),
        ),
      );
    });
  });
}
