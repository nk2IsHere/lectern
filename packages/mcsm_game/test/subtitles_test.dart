import 'package:mcsm_chore/mcsm_chore.dart' show TypeCrc;
import 'package:mcsm_chore/testing.dart';
import 'package:mcsm_flow/mcsm_flow.dart';
import 'package:mcsm_game/mcsm_game.dart' show symbolOfLua;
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

/// `say`: Start → an Exchange playing line.chore.
FlowDoc sayFlow() {
  FlowLink l(int id) => FlowLink(id == 0 ? nullDlgObjId : id, 1);
  NodeHeader h(int id, int next, {String? name}) => NodeHeader(
    id: id,
    name: name == null ? FlowSym.zero : FlowSym(symbolOfLua(name), name),
    next: l(next),
    props: FlowObjectProps.none,
  );
  return FlowDoc(
    dlog: 's.dlog',
    id: 0x77,
    version: 1,
    defaultFolder: 0x76,
    projectId: 175,
    resourceLocation: FlowSym.zero,
    chronology: 0,
    flags: 4,
    hasToolOnlyData: false,
    toolFlag: null,
    taskId: 0,
    prodReportProps: FlowPropertySet(),
    extra: const {},
    folders: const [],
    nodes: [
      StartNode(h(1, 2, name: 'say'), prodReportProps: FlowPropertySet()),
      ExchangeNode(
        h(2, 0),
        priority: 9900,
        chore: FlowHandle(symbolOfLua('line.chore'), 'line.chore'),
        entries: const [],
      ),
    ],
  );
}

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
        fx.json('flows/s.flow.json', sayFlow().toJson());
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
        'create 1 periodics Hi. 7 nil JESSE',
        'destroy 1 periodics',
      ]);
    },
  );

  test("an Exchange's lines carry its dialog's id (DlgManager+0x40 around the "
      'play, 0x626ef0), so GameDialog waits for them before a choice; a Lua '
      "play's carry none", () {
    f.run('id = DlgRun("s", "say")');
    f.tick(25);
    f.run('rec("dialog", id)');
    f.run('ChorePlay("line")');
    f.tick(25);
    expect(f.out, [
      'create 1 periodics Hi. 7 1 JESSE',
      'dialog 1',
      'create 2 periodics Hi. 7 nil JESSE',
      'destroy 1 periodics',
    ]);
  });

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
