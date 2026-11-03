// Hand-built flows for the tests (no game data).
import 'package:mcsm_flow/mcsm_flow.dart';

FlowLink link(int id, [int cc = 1]) => FlowLink(id, cc);
const none = FlowLink(nullDlgObjId, 1);
FlowSym sym(int crc, [String? name]) => FlowSym(crc, name);

NodeHeader hdr(
  int id, {
  FlowSym name = FlowSym.zero,
  FlowLink prev = none,
  FlowLink next = none,
  int flags = 0,
  int chainContext = 2,
  FlowVisibility visibility = FlowVisibility.always,
  FlowObjectProps props = FlowObjectProps.none,
}) => NodeHeader(
  id: id,
  name: name,
  prev: prev,
  next: next,
  flags: flags,
  chainContext: chainContext,
  visibility: visibility,
  props: props,
);

FlowPropertySet ps(
  List<FlowProp> props, {
  List<FlowHandle> parents = const [],
}) => FlowPropertySet(props: props, parents: parents);

/// A one-item group: [agent].[key] (type [type]) = [value].
LogicGroup logicGroup(
  int type,
  String agent,
  FlowSym key,
  String valueType,
  Object? value, {
  int comparison = 0,
  bool negate = false,
  int? action,
  int operator = 1,
  List<LogicGroup> groups = const [],
}) => LogicGroup(
  operator: operator,
  items: [
    LogicItem(
      agent: agent,
      name: agent,
      props: ps([FlowProp(key, valueType, value)]),
      negate: [(key, negate)],
      comparison: [(key, comparison)],
      action: [if (action != null) (key, action)],
    ),
  ],
  groups: groups,
  groupOperator: 1,
  type: type,
  name: '0',
);

LogicGroup emptyGroup(int type) => LogicGroup(
  operator: 1,
  items: const [],
  groups: const [],
  groupOperator: 1,
  type: type,
  name: '0',
);

FlowRule rule({
  LogicGroup? conditions,
  LogicGroup? actions,
  LogicGroup? elseActions,
  int flags = 3,
}) => FlowRule(
  name: '',
  runtimePropName: 'template:  ',
  flags: flags,
  conditions: conditions ?? emptyGroup(1),
  actions: actions ?? emptyGroup(2),
  elseActions: elseActions ?? emptyGroup(2),
  agentCategory: '',
);

FlowChild child(
  ChildKind kind,
  int id,
  int first,
  int parent, {
  FlowSym name = FlowSym.zero,
  FlowVisibility visibility = FlowVisibility.always,
  FlowObjectProps props = FlowObjectProps.none,
  List<FlowCondition> conditions = const [],
  int? repeat,
  int? playPosition,
}) => FlowChild(
  kind: kind,
  id: id,
  link: link(first),
  name: name,
  visibility: visibility,
  props: props,
  parent: link(parent),
  conditions: conditions,
  repeat: repeat,
  playPosition: playPosition,
);

FlowDoc doc(
  List<FlowNode> nodes, {
  List<FlowFolder> folders = const [],
  String dlog = 'test.dlog',
}) => FlowDoc(
  dlog: dlog,
  id: 0x1111,
  version: 1,
  defaultFolder: 0x2222,
  projectId: 175,
  resourceLocation: const FlowSym(0x3333),
  chronology: 1,
  flags: 4,
  hasToolOnlyData: true,
  toolFlag: false,
  taskId: 0,
  prodReportProps: FlowPropertySet(flags: 33554432),
  extra: const {
    'langDB': null,
    'dependencies': null,
    'jiraRecordManager': null,
  },
  folders: folders,
  nodes: nodes,
);

/// One node of every kind, every child and condition kind, a rule visibility,
/// nested groups, user props with parents and Exchange lines.
FlowDoc everyKindDoc() {
  final key = sym(0x5c2f62fae7369974, '1 - Reuben Choice');
  final sel = sym(0xaab30d105f8b30be, 'Game Selectable');
  final display = sym(0xbf8120cd40f4b410, 'Choice Display Text');
  final user = FlowObjectProps(
    flags: 1,
    user: ps(
      [
        FlowProp(display, 'LanguageResProxy', {
          r'$type': 'LanguageResProxy',
          'mID': 367345863,
        }),
      ],
      parents: [
        const FlowHandle(
          0x5656c32b333d4ae3,
          'module_dlg_choice_presentation.prop',
        ),
      ],
    ),
  );
  final nested = rule(
    conditions: logicGroup(
      1,
      'logic_game',
      key,
      'int32',
      1,
      comparison: 2,
      negate: true,
      groups: [logicGroup(1, 'Reuben', sel, 'bool', true, operator: 2)],
    ),
    actions: logicGroup(2, 'logic_game', key, 'int32', 3, action: 1),
  );
  final criteria = const FlowCriteria(
    testType: 1,
    flagsThreshold: 1,
    criteriaThreshold: 1,
    defaultResult: 2,
    classFlags: 0,
    classIds: [4, 7],
  );
  return doc(
    folders: [
      FlowFolder(
        id: 0x2222,
        name: sym(0x9999, 'Folder'),
        props: FlowObjectProps.none,
        children: [child(ChildKind.folder, 0x100, 1, nullDlgObjId)],
        taskId: 0,
        prodReportProps: FlowPropertySet(flags: 33554432),
      ),
    ],
    [
      StartNode(
        hdr(
          1,
          name: sym(0xc520278c7d71e71e, 'cs_test'),
          prev: link(0x100),
          next: link(2),
          flags: 4,
          chainContext: 1,
        ),
        prodReportProps: FlowPropertySet(flags: 33554432),
      ),
      ScriptNode(
        hdr(
          2,
          prev: link(1, 2),
          next: link(3),
          visibility: const FlowVisibility(diesOff: true),
        ),
        script: 'Checkpoint( "cs_test", "101_chapter1" );',
        blocking: false,
        executeOnRetire: false,
      ),
      ExchangeNode(
        hdr(3, prev: link(2, 2), next: link(4), flags: 2),
        priority: 9900.0,
        chore: const FlowHandle(0x58c8a2ccf91bb6e7, 'env_test_1.chore'),
        entries: const [(id: 1, type: 1)],
        lines: const ExchangeLines(
          nextUid: 2,
          lines: [
            ExchangeLine(
              key: 1,
              uid: 1,
              id: 0x80965054fe99f6d7,
              langId: 367345956,
            ),
          ],
        ),
      ),
      ChoicesNode(
        hdr(4, prev: link(3, 2), next: link(5)),
        choices: [
          child(
            ChildKind.choice,
            0x200,
            20,
            4,
            props: user,
            conditions: [InputCondition(nullDlgObjId)],
          ),
        ],
        preChoice: [child(ChildKind.preChoice, 0x201, nullDlgObjId, 4)],
        postChoice: [child(ChildKind.postChoice, 0x202, 21, 4)],
      ),
      IdleNode(
        hdr(5, prev: link(4, 2), next: link(6)),
        idle: const FlowHandle(0x77, 'bg_test_blocker.chore'),
        overrideOptionTime: 1,
        overrideOptionStyle: 1,
        transitionTimeOverride: 0.25,
        transitionStyleOverride: 4,
        slot: 1,
      ),
      WaitNode(
        hdr(6, prev: link(5, 2), next: link(7)),
        conditions: [
          TimeCondition(nullDlgObjId, durationClass: 2, seconds: 1.0),
          RuleCondition(nullDlgObjId, rule: nested),
        ],
      ),
      JumpNode(
        hdr(7, prev: link(6, 2)),
        jumpToLink: none,
        jumpToName: FlowSym.zero,
        targetClass: 3,
        behavior: 1,
        choiceTransparency: 0,
        visibilityBehavior: 1,
        jumpToDlg: FlowHandle.none,
      ),
      LogicNode(hdr(8, next: link(9)), rule: nested),
      ConditionalNode(
        hdr(9, prev: link(8), next: link(10)),
        cases: [
          child(
            ChildKind.conditionalCase,
            0x300,
            30,
            9,
            visibility: FlowVisibility(
              flags: 1,
              rule: rule(
                conditions: logicGroup(1, 'logic_game', key, 'int32', 1),
                flags: 5,
              ),
            ),
          ),
          child(
            ChildKind.conditionalCase,
            0x301,
            31,
            9,
            visibility: const FlowVisibility(
              script: 'not PlayerChoice_IsFemale()',
            ),
          ),
        ],
      ),
      TextNode(
        hdr(10, prev: link(9), next: link(11), chainContext: 3),
        langId: 367345936,
      ),
      NotesNode(
        hdr(11, prev: link(10), next: link(12)),
        note: 'Freewalk to the chests.',
      ),
      MarkerNode(hdr(12, prev: link(11), next: link(13))),
      ExitNode(hdr(13, prev: link(12))),
      SequenceNode(
        hdr(14, next: link(15)),
        elements: [
          child(
            ChildKind.sequenceElement,
            0x400,
            40,
            14,
            repeat: 2,
            playPosition: 1,
          ),
          child(
            ChildKind.sequenceElement,
            0x401,
            41,
            14,
            repeat: 2,
            playPosition: 1,
          ),
        ],
        playbackMode: 1,
        lifetimeMode: 3,
        criteria: criteria,
      ),
      ParallelNode(
        hdr(15, prev: link(14), next: link(16)),
        elements: [child(ChildKind.parallelElement, 0x500, 50, 15)],
        criteria: criteria,
      ),
      ChoreNode(
        hdr(16, prev: link(15)),
        chore: const FlowHandle(0x88, 'amb_test.chore'),
        priority: 100,
        looping: true,
      ),
      CancelChoicesNode(hdr(17, next: link(18)), cancelGroup: 1),
      StoryBoardNode(
        hdr(18, prev: link(17)),
        storyBoardImage: sym(0xcf82326b32810097),
      ),
    ],
  );
}

// Chain builders for executor tests: `next` 0 = the null link.
FlowLink _n(int next) => next == 0 ? none : link(next);

StartNode startN(
  int id,
  String name,
  int next, {
  FlowVisibility vis = FlowVisibility.always,
}) => StartNode(
  hdr(
    id,
    name: sym(symbolOf(name), name),
    next: _n(next),
    chainContext: 1,
    visibility: vis,
  ),
  prodReportProps: FlowPropertySet(),
);
TextNode textN(
  int id,
  int next, {
  FlowVisibility vis = FlowVisibility.always,
}) => TextNode(hdr(id, next: _n(next), visibility: vis), langId: 1);
MarkerNode markerN(
  int id,
  int next, {
  FlowVisibility vis = FlowVisibility.always,
}) => MarkerNode(hdr(id, next: _n(next), visibility: vis));
NotesNode notesN(int id, int next) =>
    NotesNode(hdr(id, next: _n(next)), note: '');
ScriptNode scriptN(
  int id,
  String text,
  int next, {
  bool blocking = false,
  bool onRetire = false,
  FlowVisibility vis = FlowVisibility.always,
}) => ScriptNode(
  hdr(id, next: _n(next), visibility: vis),
  script: text,
  blocking: blocking,
  executeOnRetire: onRetire,
);
ExchangeNode exchangeN(
  int id,
  String chore,
  int next, {
  double priority = 9900,
  FlowVisibility vis = FlowVisibility.always,
}) => ExchangeNode(
  hdr(id, next: _n(next), visibility: vis),
  priority: priority,
  chore: FlowHandle(symbolOf(chore), chore),
  entries: const [],
);
IdleNode idleN(
  int id,
  String? chore,
  int next, {
  int slot = 1,
  int optTime = 1,
  int optStyle = 1,
  double timeOverride = 0.25,
  int styleOverride = 4,
}) => IdleNode(
  hdr(id, next: _n(next)),
  idle: chore == null ? FlowHandle.none : FlowHandle(symbolOf(chore), chore),
  overrideOptionTime: optTime,
  overrideOptionStyle: optStyle,
  transitionTimeOverride: timeOverride,
  transitionStyleOverride: styleOverride,
  slot: slot,
);
WaitNode waitN(int id, List<FlowCondition> conditions, int next) =>
    WaitNode(hdr(id, next: _n(next)), conditions: conditions);
LogicNode logicN(int id, FlowRule r, int next) =>
    LogicNode(hdr(id, next: _n(next)), rule: r);
const _noCriteria = FlowCriteria(
  testType: 1,
  flagsThreshold: 1,
  criteriaThreshold: 1,
  defaultResult: 2,
  classFlags: 0,
  classIds: [],
);

/// A Sequence: playback 1 Sequential / 2 Shuffle; lifetime 1 Looping /
/// 2 SingleSequence / 3 SingleSequenceRepeatFinal.
SequenceNode sequenceN(
  int id,
  int next, {
  List<FlowChild> elements = const [],
  int playback = 1,
  int lifetime = 1,
  FlowVisibility vis = FlowVisibility.always,
}) => SequenceNode(
  hdr(id, next: _n(next), visibility: vis),
  elements: elements,
  playbackMode: playback,
  lifetimeMode: lifetime,
  criteria: _noCriteria,
);

/// A Sequence element child [id] of [parent] whose chain starts at [first]:
/// repeat 2 = eOne (1 = eIndefinitely), position 1 unspecified / 2 first /
/// 3 last.
FlowChild elemC(
  int id,
  int first,
  int parent, {
  int repeat = 2,
  int position = 1,
  FlowVisibility vis = FlowVisibility.always,
}) => child(
  ChildKind.sequenceElement,
  id,
  first,
  parent,
  visibility: vis,
  repeat: repeat,
  playPosition: position,
);

ParallelNode parallelN(
  int id,
  int next, {
  List<FlowChild> elements = const [],
  FlowVisibility vis = FlowVisibility.always,
}) => ParallelNode(
  hdr(id, next: _n(next), visibility: vis),
  elements: elements,
  criteria: _noCriteria,
);

/// A Parallel element child [id] of [parent] whose chain starts at [first].
FlowChild pelemC(
  int id,
  int first,
  int parent, {
  FlowVisibility vis = FlowVisibility.always,
}) => child(ChildKind.parallelElement, id, first, parent, visibility: vis);

ExitNode exitN(int id, {FlowVisibility vis = FlowVisibility.always}) =>
    ExitNode(hdr(id, visibility: vis));

ChoreNode choreN(
  int id,
  String chore,
  int next, {
  int priority = 100,
  bool looping = false,
}) => ChoreNode(
  hdr(id, next: _n(next)),
  chore: FlowHandle(symbolOf(chore), chore),
  priority: priority,
  looping: looping,
);

FlowVisibility visScript(String s, {bool diesOff = false}) =>
    FlowVisibility(script: s, diesOff: diesOff);
FlowVisibility visRule(FlowRule r, {String script = ''}) =>
    FlowVisibility(flags: 1, rule: r, script: script);

JumpNode jumpN(
  int id,
  int next, {
  int cls = 1,
  String? to,
  int behavior = 1,
  int vis = 2,
  FlowHandle dlg = FlowHandle.none,
  FlowLink prev = none,
}) => JumpNode(
  hdr(id, next: _n(next), prev: prev),
  jumpToLink: none,
  jumpToName: to == null ? FlowSym.zero : sym(symbolOf(to), to),
  targetClass: cls,
  behavior: behavior,
  choiceTransparency: 0,
  visibilityBehavior: vis,
  jumpToDlg: dlg,
);

ConditionalNode condN(int id, List<FlowChild> cases, int next) =>
    ConditionalNode(hdr(id, next: _n(next)), cases: cases);

/// A Conditional case child [id] of node [parent] whose chain starts at [first].
FlowChild caseC(
  int id,
  int first,
  int parent, {
  FlowVisibility vis = FlowVisibility.always,
}) => child(ChildKind.conditionalCase, id, first, parent, visibility: vis);

ChoicesNode choicesN(
  int id,
  List<FlowChild> choices,
  int next, {
  List<FlowChild> pre = const [],
  List<FlowChild> post = const [],
}) => ChoicesNode(
  hdr(id, next: _n(next)),
  choices: choices,
  preChoice: pre,
  postChoice: post,
);

const kDisplayText = FlowSym(0xbf8120cd40f4b410, 'Choice Display Text');

/// A choice child (one input condition by default) with its display text.
FlowChild choiceC(
  int id,
  int first,
  int parent, {
  int? text,
  List<FlowCondition> conditions = const [InputCondition(nullDlgObjId)],
  FlowVisibility vis = FlowVisibility.always,
}) => child(
  ChildKind.choice,
  id,
  first,
  parent,
  visibility: vis,
  conditions: conditions,
  props: text == null
      ? FlowObjectProps.none
      : FlowObjectProps(
          flags: 1,
          user: ps([
            FlowProp(kDisplayText, 'LanguageResProxy', {
              r'$type': 'LanguageResProxy',
              'mID': text,
            }),
          ]),
        ),
);
