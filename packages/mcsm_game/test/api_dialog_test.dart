import 'package:mcsm_flow/mcsm_flow.dart';
import 'package:mcsm_game/mcsm_game.dart' show symbolOfLua;
import 'package:test/test.dart';

import 'support/session_fixture.dart';

FlowLink _l(int id) => FlowLink(id == 0 ? nullDlgObjId : id, 1);
NodeHeader _h(int id, int next, {String? name, FlowObjectProps? props}) =>
    NodeHeader(
      id: id,
      name: name == null ? FlowSym.zero : FlowSym(symbolOfLua(name), name),
      next: _l(next),
      props: props ?? FlowObjectProps.none,
    );
StartNode _start(int id, String name, int next) =>
    StartNode(_h(id, next, name: name), prodReportProps: FlowPropertySet());
ExchangeNode _exchange(int id, String chore, int next, {int? langId}) =>
    ExchangeNode(
      _h(id, next),
      priority: 9900.7,
      chore: FlowHandle(symbolOfLua(chore), chore),
      entries: [if (langId != null) (id: 1, type: 1)],
      lines: langId == null
          ? null
          : ExchangeLines(
              nextUid: 2,
              lines: [
                ExchangeLine(key: 1, uid: 1, id: id + 500, langId: langId),
              ],
            ),
    );

FlowChild _choice(int id, int first, int parent, {int? text}) => FlowChild(
  kind: ChildKind.choice,
  id: id,
  link: _l(first),
  name: FlowSym.zero,
  visibility: FlowVisibility.always,
  parent: _l(parent),
  conditions: const [InputCondition(nullDlgObjId)],
  props: text == null
      ? FlowObjectProps.none
      : FlowObjectProps(
          flags: 1,
          user: FlowPropertySet(
            props: [
              FlowProp(kDisplayTextSym, 'LanguageResProxy', {
                r'$type': 'LanguageResProxy',
                'mID': text,
              }),
            ],
          ),
        ),
);

const kDisplayTextSym = FlowSym(0xbf8120cd40f4b410, 'Choice Display Text');

FlowDoc testFlow() => FlowDoc(
  dlog: 't.dlog',
  id: 0x99,
  version: 1,
  defaultFolder: 0x98,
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
    _start(1, 'go', 2),
    _exchange(2, 'long.chore', 0),
    _start(10, 'sc', 11),
    ScriptNode(
      _h(11, 12),
      script: 'SELF_NIL = (self == nil); SCRIPT_G = 1',
      blocking: false,
      executeOnRetire: false,
    ),
    WaitNode(_h(12, 0), conditions: const [InputCondition(nullDlgObjId)]),
    _start(20, 'ch', 21),
    ChoicesNode(
      _h(21, 12),
      choices: [_choice(0x50, 30, 21, text: 9), _choice(0x51, 31, 21)],
      preChoice: const [],
      postChoice: const [],
    ),
    _exchange(30, 'short.chore', 0, langId: 8),
    TextNode(_h(31, 0), langId: 1),
    _start(40, 'ev', 41),
    TextNode(
      _h(
        41,
        0,
        props: FlowObjectProps(
          flags: 1,
          user: FlowPropertySet(
            parents: [
              FlowHandle(symbolOfLua('module_x.prop'), 'module_x.prop'),
            ],
            props: [
              FlowProp(FlowSym(symbolOfLua('Hint'), 'Hint'), 'String', 'hello'),
            ],
          ),
        ),
      ),
      langId: 1,
    ),
  ],
);

void main() {
  late SessionFixture f;
  setUp(() {
    f = SessionFixture(
      prepare: (fx) {
        fx.json('flows/t.flow.json', testFlow().toJson());
        // The Choice class defaults (GameDialog's CreateAssets: dialog_choice
        // under module_dlgProps_Choice).
        fx.json('json/prop/module_dlgProps_Choice.prop.json', {
          'root': {
            'flags': 0,
            'parents': [
              {
                r'$handle': hex64(symbolOfLua('dialog_choice.prop')),
                'file': 'dialog_choice.prop',
              },
            ],
            'props': [],
          },
        });
        fx.json('json/prop/dialog_choice.prop.json', {
          'root': {
            'flags': 0,
            'parents': [],
            'props': [
              {
                'key': {r'$sym': hex64(symbolOfLua('Choice - Index'))},
                'type': 'int32',
                'value': 0,
              },
              {
                'key': {r'$sym': hex64(symbolOfLua('Choice - Hidden'))},
                'type': 'bool',
                'value': false,
              },
            ],
          },
        });
        fx.json('json/landb/y_english.landb.json', {
          'root': {
            'mLanguageResources': {
              r'$map': [
                for (final (id, text) in [
                  (8, '[x]{Happy}Hello there'),
                  (9, 'Pick {Sad}me'),
                ])
                  [
                    id,
                    {
                      'mResName': {
                        r'$sym': 'cccc00000000000$id',
                        'name': '$id.lang',
                      },
                      'mID': id,
                      'mhAnimation': {
                        r'$handle': '0000000000000000',
                        'file': '',
                      },
                      'mResolvedLocalData': {'mPrefix': 'JESSE', 'mText': text},
                      'mFlags': 72,
                    },
                  ],
              ],
            },
          },
        });
      },
    );
  });
  tearDown(() => f.close());

  test(
    'DlgRun plays the Exchange; the current node and controller are its',
    () {
      f.run('''
      id = DlgRun("t", "go")
      rec(DlgIsRunning(id), DlgGetCurrentNode(id), DlgGetCurPlaybackController(id))
    ''');
      f.tick();
      f.run('''
      local c = DlgGetCurPlaybackController(id)
      rec(DlgGetCurrentNode(id), ControllerGetPriority(c),
          ResourceGetName(ControllerGetChore(c)), ResourceGetName(DlgGetCurrentDialog(id)))
      rec(DlgRun("t", "nope"), DlgRun("missing", "go"))
    ''');
      expect(f.out, [
        'true dlg_id: 1 nil',
        'dlg_id: 2 9900 long.chore t.dlog',
        '-1 -1',
      ]);
    },
  );

  test(
    'DlgStop(id, false) leaves a DlgWait waiter blocked; DlgStop(id) releases it at once',
    () {
      f.run('''
      a = DlgRun("t", "sc"); b = DlgRun("t", "sc")
      ThreadStart(function() DlgWait(a); rec("a released") end)
      ThreadStart(function() DlgWait(b); rec("b released") end)
      DlgStop(a, false); rec("stopped a")
      DlgStop(b); rec("stopped b")
    ''');
      expect(f.out, ['stopped a', 'b released', 'stopped b']);
    },
  );

  test('DlgRunAndWait with a missing node returns at once', () {
    f.run(
      'ThreadStart(function() DlgRunAndWait("t", "nope"); rec("back") end)',
    );
    expect(f.out, ['back']);
  });

  test("a Script node's self is nil and its globals land in _G", () {
    f.run('DlgRun("t", "sc")');
    f.tick();
    f.run('rec(SELF_NIL, SCRIPT_G)');
    expect(f.out, ['true 1']);
  });

  test(
    'DlgGetObjUserPropsValue: 0 values without user props, nil for a missing key',
    () {
      f.run('''
      rec(select("#", DlgGetObjUserPropsValue("t", "dlg_id: 40", "Hint")))
      rec(DlgGetObjUserPropsValue("t", "dlg_id: 41", "Hint"),
          DlgGetObjUserPropsValue("t", "dlg_id: 41", "Speed"),
          select("#", DlgGetObjUserPropsValue("t", "dlg_id: 41", "Nope")))
    ''');
      expect(f.out, ['0', 'hello 2.5 1']);
    },
  );

  // A Choices child shipped without user props (env_wildernessMine
  // b1dbcd3130cfacc1, whose text sits on its Conditional's cases) reads the
  // Choice class defaults, so GameDialog's InRange("Choice - Index") gets 0
  // and builds the round [INF from the original's 4-choice round and the
  // footage; see formats/telltale/engine-api/dialog.md, "User props of an
  // object"]. Nodes stay at 0 values.
  test(
    'DlgGetObjUserPropsValue: a prop-less choice reads the Choice defaults',
    () {
      f.run('''
      rec(DlgGetObjUserPropsValue("t", "dlg_id: 81", "Choice - Index"),
          DlgGetObjUserPropsValue("t", "dlg_id: 81", "Choice - Hidden"),
          select("#", DlgGetObjUserPropsValue("t", "dlg_id: 81", "Nope")),
          select("#", DlgGetObjUserPropsValue("t", "dlg_id: 2", "Choice - Index")))
    ''');
      expect(f.out, ['0 false 1 0']);
    },
  );

  test('DlgEvaluateToNode returns the node table, Type a Symbol', () {
    f.run('''
      local t = DlgEvaluateToNode("t", "ev", "text", false)
      rec(t["Node ID"], t.NodeID, ResourceGetName(t.Dlog), t.Type == "Text")
      rec(DlgEvaluateToNode("t", "ev", "exit", false))
    ''');
    expect(f.out, ['dlg_id: 41 dlg_id: 41 t.dlog true', 'nil']);
  });

  test(
    'DlgCollectNodesOfType: every visible match as node tables, else nil',
    () {
      f.run('''
      local t = DlgCollectNodesOfType("t", "ch", "choices", false)
      rec(#t, t[1]["Node ID"], t[1].Type == "Choices", ResourceGetName(t[1].Dlog))
      rec(DlgCollectNodesOfType("t", "go", "exchange", false)[1].NodeID)
      rec(DlgCollectNodesOfType("t", "ch", "exchange", false),
          DlgCollectNodesOfType("t", "go", "bogus", false),
          DlgCollectNodesOfType("t", "nope", "exchange"))
    ''');
      expect(f.out, ['1 dlg_id: 21 true t.dlog', 'dlg_id: 2', 'nil nil nil']);
    },
  );

  // A node's children as node tables, keyed 1..n (PreChoice/PostChoice by
  // name), visible ones only on request; nil for a child start or no
  // children (see formats/telltale/dialog-choices.md, "Child nodes and
  // choice display props").
  test('DlgNodeGetChildNodes: the children as node tables, else nil', () {
    f.run('''
      local t = DlgNodeGetChildNodes("t", "dlg_id: 21", true)
      rec(#t, t[1]["Node ID"], t[2].NodeID, t[1].Type == "Choice",
          ResourceGetName(t[1].Dlog))
      rec(#DlgNodeGetChildNodes("t", "dlg_id: 21"),
          DlgNodeGetChildNodes("t", "go", true),
          DlgNodeGetChildNodes("t", "dlg_id: 80", true),
          DlgNodeGetChildNodes("t", "nope"))
    ''');
    expect(f.log, isEmpty);
    expect(f.out, ['2 dlg_id: 80 dlg_id: 81 true t.dlog', '2 nil nil nil']);
  });

  // Per linked, visible choice whose chain reaches an Exchange, Logic or
  // Choices node (class-flag bit 0), the presentation keys of the choice and
  // the nodes it passes, typed; nil when none.
  test('DlgChoicesGetDisplayProps: the choices\' presentation props by id', () {
    f.run('''
      local p = DlgChoicesGetDisplayProps("t", "dlg_id: 21")
      rec(p["dlg_id: 80"]["Choice Display Text"], p["dlg_id: 81"])
      rec(DlgChoicesGetDisplayProps("t", "go"),
          DlgChoicesGetDisplayProps("t", "dlg_id: 80"),
          DlgChoicesGetDisplayProps("t", "nope"))
    ''');
    expect(f.log, isEmpty);
    expect(f.out, ['Pick {Sad}me nil', 'nil nil nil']);
  });

  test(
    'DlgGetChoices: ids, object ids, stripped First Line, raw Display Text',
    () {
      f.run('id = DlgRun("t", "ch")');
      f.tick();
      f.run('''
      local cs = DlgGetChoices(id)
      for i, c in ipairs(cs) do
        rec(i, c["Choice Object ID"], c["First Line"], c["Choice Display Text"],
            ResourceGetName(c.Dlog), type(c["Choice ID"]))
      end
    ''');
      expect(f.log, isEmpty);
      // Choice 81 links to a Text node (class-flag word 0x54, bit 0 clear)
      // that leads nowhere: registration's Evaluation A finds no bit-0 node,
      // so the exe doesn't register it (see formats/telltale/
      // dialog-choices.md, "Evaluation A"), as DlgChoicesGetDisplayProps
      // leaves it out above.
      expect(f.out, ['1 dlg_id: 80 Hello there Pick {Sad}me t.dlog number']);
    },
  );

  test(
    'dialog-begin callbacks resolve at registration and run as threads with the id',
    () {
      f.run('''
      function Begin(id) rec("begin", id, GetCurrentThread() ~= nil) end
      DlgAddCallbackDialogBegin("Begin")
      function Begin(id) rec("redefined") end
      DlgAddCallbackDialogBegin("NoSuchFunction")
      local id = DlgRun("t", "go"); rec("ran", id)
    ''');
      expect(f.out.first, startsWith('begin '));
      expect(f.out.first, endsWith(' true'));
      expect(f.out.length, 2);
    },
  );

  test('GameLogicSetAgent binds the Game Logic set', () {
    f.run('''
      rec(GameLogicGet())
      GameLogicSetAgent("Hero")
      rec(rawequal(GameLogicGet(), AgentFind("Hero").mProps))
    ''');
    expect(f.out, ['nil', 'true']);
  });

  test('DlgClearRuntimeState returns its arguments', () {
    f.run('rec(DlgClearRuntimeState(1, 2))');
    expect(f.out, ['1 2']);
  });
}
