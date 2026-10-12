import 'package:mcsm_chore/mcsm_chore.dart' show TypeCrc;
import 'package:mcsm_chore/testing.dart';
import 'package:test/test.dart';

import 'support/session_fixture.dart';

/// A LanguageRes resource for line [id] (`<id>.lang`), active 0.5–1.5 s.
Map<String, Object?> lineResource(String nameCrc) => resource(
  resName: nameCrc,
  typeCrc: TypeCrc.languageRes,
  resLength: 2,
  values: [
    kv('float', 'contribution', [
      sample(0.5, 0.0),
      sample(0.5, 1.0),
      sample(1.5, 1.0),
      sample(1.5, 0.0),
    ]),
  ],
);

void main() {
  late SessionFixture f;
  setUp(() {
    f = SessionFixture(
      prepare: (fx) {
        // 7: 'Hi.' (the fixture's landb, crc bbbb000000000007); 12: hidden.
        fx.json('json/landb/z_english.landb.json', {
          'root': {
            'mLanguageResources': {
              r'$map': [
                [
                  12,
                  {
                    'mResName': {
                      r'$sym': 'dddd000000000012',
                      'name': '12.lang',
                    },
                    'mID': 12,
                    'mhAnimation': {r'$handle': '0000000000000000', 'file': ''},
                    'mResolvedLocalData': {
                      'mPrefix': 'NARR',
                      'mText': 'Secret',
                    },
                    'mFlags': 4,
                  },
                ],
              ],
            },
          },
        });
        for (final (name, crc) in [
          ('line.chore', 'bbbb000000000007'),
          ('hidden.chore', 'dddd000000000012'),
        ]) {
          fx.chore(
            name,
            chore(
              name,
              2,
              [lineResource(crc)],
              [
                ('Hero', [0]),
              ],
            ),
          );
        }
      },
    );
    f.run('''
      function OnCreate(id)
        rec("create", id, PHASE(), SubtitleGetText(id), SubtitleGetLangResID(id),
            SubtitleGetDlgInstanceID(id), SubtitleGetAgentName(id))
      end
      function OnDestroy(id) rec("destroy", id, PHASE()) end
      SubtitleSetCreateCallback("OnCreate")
      SubtitleSetDestroyCallback("OnDestroy")
    ''');
  });
  tearDown(() => f.close());

  test(
    'create and destroy follow the line window, as threads in the periodics',
    () {
      f.run('ChorePlay("line")');
      f.tick(70);
      expect(f.out, [
        'create 1 periodics Hi. 7 0 JESSE',
        'destroy 1 periodics',
      ]);
    },
  );

  test('killing the chore mid-line destroys the subtitle at once', () {
    f.run('c = ChorePlay("line")');
    f.tick(25);
    f.run('ControllerKill(c); rec("killed")');
    expect(f.out.skip(1), ['destroy 1 ', 'killed']);
  });

  test('a setter replaces the callback; ids count from 1', () {
    f.run('''
      function Other(id) rec("other", id) end
      SubtitleSetCreateCallback("Other")
      ChorePlay("line"); ChorePlay("line")
    ''');
    f.tick(25);
    expect(f.out, ['other 2', 'other 1']);
  });

  test('a hidden line calls nothing', () {
    f.run('ChorePlay("hidden")');
    f.tick(70);
    expect(f.out, isEmpty);
  });

  test('unknown ids read empty', () {
    f.run(
      'rec(SubtitleGetText(99), SubtitleGetLangResID(99), SubtitleGetDlgInstanceID(99))',
    );
    expect(f.out, ['  nil']);
  });
}
