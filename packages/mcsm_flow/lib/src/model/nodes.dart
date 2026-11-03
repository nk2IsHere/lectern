// Nodes and children (docs/formats/port/flow.md).

import 'conditions.dart';
import 'ids.dart';
import 'props.dart';
import 'rule.dart';

/// The kinds of child a node or folder owns; [json] is the flow's name.
enum ChildKind {
  folder('folder', 'DlgFolderChild'),
  choice('choice', 'DlgChoice'),
  preChoice('preChoice', 'DlgChoicesChildPre'),
  postChoice('postChoice', 'DlgChoicesChildPost'),
  conditionalCase('case', 'DlgConditionalCase'),
  sequenceElement('sequenceElement', 'DlgNodeSequence::Element'),
  parallelElement('parallelElement', 'DlgNodeParallel::PElement');

  const ChildKind(this.json, this.mirrorClass);
  final String json, mirrorClass;

  static ChildKind fromJson(String s) => values.firstWhere(
    (k) => k.json == s,
    orElse: () => throw FormatException('unknown child kind $s'),
  );
}

/// A `DlgChild`: its own chain head id, the link to the chain's first node,
/// and the parent node or folder.
final class FlowChild {
  const FlowChild({
    required this.kind,
    required this.id,
    required this.link,
    required this.name,
    required this.visibility,
    required this.props,
    required this.parent,
    this.conditions = const [],
    this.repeat,
    this.playPosition,
  });

  final ChildKind kind;
  final int id;
  final FlowLink link;
  final FlowSym name;
  final FlowVisibility visibility;
  final FlowObjectProps props;
  final FlowLink parent;

  /// A choice's condition set.
  final List<FlowCondition> conditions;

  /// A sequence element's `mRepeat` and `mPlayPosition`.
  final int? repeat, playPosition;

  factory FlowChild.fromJson(Object? j) {
    final m = j as Map<String, Object?>;
    return FlowChild(
      kind: ChildKind.fromJson(m['kind'] as String),
      id: idFromJson(m['id']),
      link: FlowLink.fromJson(m['link']),
      name: FlowSym.fromJson(m['name']),
      visibility: FlowVisibility.fromJson(m['visibility']),
      props: FlowObjectProps.fromJson(m['props']),
      parent: FlowLink.fromJson(m['parent']),
      conditions: [
        for (final c in (m['conditions'] as List?) ?? const [])
          FlowCondition.fromJson(c),
      ],
      repeat: m['repeat'] as int?,
      playPosition: m['playPosition'] as int?,
    );
  }

  Map<String, Object?> toJson() => {
    'kind': kind.json,
    'id': idToJson(id),
    'link': link.toJson(),
    'name': name.toJson(),
    'visibility': visibility.toJson(),
    'props': props.toJson(),
    'parent': parent.toJson(),
    if (kind == ChildKind.choice)
      'conditions': [for (final c in conditions) c.toJson()],
    if (repeat != null) 'repeat': repeat,
    if (playPosition != null) 'playPosition': playPosition,
  };
}

/// The node classes the seasons' meta registries serialize (S1's 16, and
/// S2's CancelChoices and StoryBoard); [json] is the flow's name,
/// [mirrorClass] the Telltale class.
enum NodeKind {
  start('start', 'DlgNodeStart'),
  exchange('exchange', 'DlgNodeExchange'),
  choices('choices', 'DlgNodeChoices'),
  wait('wait', 'DlgNodeWait'),
  jump('jump', 'DlgNodeJump'),
  idle('idle', 'DlgNodeIdle'),
  script('script', 'DlgNodeScript'),
  logic('logic', 'DlgNodeLogic'),
  conditional('conditional', 'DlgNodeConditional'),
  text('text', 'DlgNodeText'),
  notes('notes', 'DlgNodeNotes'),
  marker('marker', 'DlgNodeMarker'),
  exit('exit', 'DlgNodeExit'),
  sequence('sequence', 'DlgNodeSequence'),
  parallel('parallel', 'DlgNodeParallel'),
  chore('chore', 'DlgNodeChore'),
  cancelChoices('cancelChoices', 'DlgNodeCancelChoices'),
  storyBoard('storyBoard', 'DlgNodeStoryBoard');

  const NodeKind(this.json, this.mirrorClass);
  final String json, mirrorClass;
}

/// The `DlgNode` base fields every node has.
final class NodeHeader {
  const NodeHeader({
    required this.id,
    this.name = FlowSym.zero,
    this.prev = FlowLink.none,
    this.next = FlowLink.none,
    this.flags = 0,
    this.chainContext = 1,
    this.visibility = FlowVisibility.always,
    this.props = FlowObjectProps.none,
    this.taskId = 0,
  });

  final int id;
  final FlowSym name;
  final FlowLink prev, next;

  /// `DlgNode::mFlags`: bit 0 note collection, bit 1 lines, bit 2 heads a
  /// child chain.
  final int flags;

  /// `mChainContextTypeID`: 1 unspecified, 2 action, 3 data.
  final int chainContext;
  final FlowVisibility visibility;
  final FlowObjectProps props;
  final int taskId;

  factory NodeHeader.fromJson(Map<String, Object?> m) => NodeHeader(
    id: idFromJson(m['id']),
    name: FlowSym.fromJson(m['name']),
    prev: FlowLink.fromJson(m['prev']),
    next: FlowLink.fromJson(m['next']),
    flags: m['flags'] as int,
    chainContext: m['chainContext'] as int,
    visibility: FlowVisibility.fromJson(m['visibility']),
    props: FlowObjectProps.fromJson(m['props']),
    taskId: m['taskId'] as int,
  );

  Map<String, Object?> toJson(NodeKind kind) => {
    'id': idToJson(id),
    'kind': kind.json,
    'name': name.toJson(),
    'prev': prev.toJson(),
    'next': next.toJson(),
    'flags': flags,
    'chainContext': chainContext,
    'visibility': visibility.toJson(),
    'props': props.toJson(),
    'taskId': taskId,
  };
}

/// A dialog node: the shared header plus its kind's fields.
sealed class FlowNode {
  const FlowNode(this.header);
  final NodeHeader header;

  NodeKind get kind;
  int get id => header.id;
  FlowSym get name => header.name;
  FlowLink get prev => header.prev;
  FlowLink get next => header.next;
  FlowVisibility get visibility => header.visibility;
  FlowObjectProps get props => header.props;

  factory FlowNode.fromJson(Object? j) {
    final m = j as Map<String, Object?>;
    final h = NodeHeader.fromJson(m);
    List<FlowChild> children(String k) => [
      for (final c in m[k] as List) FlowChild.fromJson(c),
    ];
    double f(String k) => (m[k] as num).toDouble();
    return switch (m['kind']) {
      'start' => StartNode(
        h,
        prodReportProps: FlowPropertySet.fromJson(m['prodReportProps']),
      ),
      'exchange' => ExchangeNode(
        h,
        priority: f('priority'),
        chore: FlowHandle.fromJson(m['chore']),
        entries: [
          for (final e in m['entries'] as List)
            (id: (e as Map)['id'] as int, type: e['type'] as int),
        ],
        lines: m['lines'] == null ? null : ExchangeLines.fromJson(m['lines']),
      ),
      'choices' => ChoicesNode(
        h,
        choices: children('choices'),
        preChoice: children('preChoice'),
        postChoice: children('postChoice'),
      ),
      'wait' => WaitNode(
        h,
        conditions: [
          for (final c in m['conditions'] as List) FlowCondition.fromJson(c),
        ],
      ),
      'jump' => JumpNode(
        h,
        jumpToLink: FlowLink.fromJson(m['jumpToLink']),
        jumpToName: FlowSym.fromJson(m['jumpToName']),
        targetClass: m['targetClass'] as int,
        behavior: m['behavior'] as int,
        choiceTransparency: m['choiceTransparency'] as int,
        visibilityBehavior: m['visibilityBehavior'] as int,
        jumpToDlg: FlowHandle.fromJson(m['jumpToDlg']),
      ),
      'idle' => IdleNode(
        h,
        idle: FlowHandle.fromJson(m['idle']),
        overrideOptionTime: m['overrideOptionTime'] as int,
        overrideOptionStyle: m['overrideOptionStyle'] as int,
        transitionTimeOverride: f('transitionTimeOverride'),
        transitionStyleOverride: m['transitionStyleOverride'] as int,
        slot: m['slot'] as int,
      ),
      'script' => ScriptNode(
        h,
        script: m['script'] as String,
        blocking: m['blocking'] as bool,
        executeOnRetire: m['executeOnRetire'] as bool,
      ),
      'logic' => LogicNode(h, rule: FlowRule.fromJson(m['rule'])),
      'conditional' => ConditionalNode(h, cases: children('cases')),
      'text' => TextNode(h, langId: m['langId'] as int),
      'notes' => NotesNode(h, note: m['note'] as String),
      'marker' => MarkerNode(h),
      'exit' => ExitNode(h),
      'cancelChoices' => CancelChoicesNode(
        h,
        cancelGroup: m['cancelGroup'] as int,
      ),
      'storyBoard' => StoryBoardNode(
        h,
        storyBoardImage: FlowSym.fromJson(m['storyBoardImage']),
      ),
      'sequence' => SequenceNode(
        h,
        elements: children('elements'),
        playbackMode: m['playbackMode'] as int,
        lifetimeMode: m['lifetimeMode'] as int,
        criteria: FlowCriteria.fromJson(m['criteria']),
      ),
      'parallel' => ParallelNode(
        h,
        elements: children('elements'),
        criteria: FlowCriteria.fromJson(m['criteria']),
      ),
      'chore' => ChoreNode(
        h,
        chore: FlowHandle.fromJson(m['chore']),
        priority: m['priority'] as int,
        looping: m['looping'] as bool,
      ),
      final k => throw FormatException('unknown node kind $k'),
    };
  }

  Map<String, Object?> toJson() => {...header.toJson(kind), ..._fields()};

  Map<String, Object?> _fields();
}

final class StartNode extends FlowNode {
  const StartNode(super.header, {required this.prodReportProps});
  final FlowPropertySet prodReportProps;
  @override
  NodeKind get kind => NodeKind.start;
  @override
  Map<String, Object?> _fields() => {
    'prodReportProps': prodReportProps.toJson(),
  };
}

/// One `DlgLine` of an Exchange: its map key, UID, DlgObjID and landb id.
final class ExchangeLine {
  const ExchangeLine({
    required this.key,
    required this.uid,
    required this.id,
    required this.langId,
  });
  final int key, uid, id, langId;
  Map<String, Object?> toJson() => {
    'key': key,
    'uid': uid,
    'id': idToJson(id),
    'langId': langId,
  };
}

/// `DlgLineCollection`.
final class ExchangeLines {
  const ExchangeLines({required this.nextUid, required this.lines});
  final int nextUid;
  final List<ExchangeLine> lines;

  factory ExchangeLines.fromJson(Object? j) {
    final m = j as Map<String, Object?>;
    return ExchangeLines(
      nextUid: m['nextUid'] as int,
      lines: [
        for (final l in m['lines'] as List)
          ExchangeLine(
            key: (l as Map)['key'] as int,
            uid: l['uid'] as int,
            id: idFromJson(l['id']),
            langId: l['langId'] as int,
          ),
      ],
    );
  }

  Map<String, Object?> toJson() => {
    'nextUid': nextUid,
    'lines': [for (final l in lines) l.toJson()],
  };
}

final class ExchangeNode extends FlowNode {
  const ExchangeNode(
    super.header, {
    required this.priority,
    required this.chore,
    required this.entries,
    this.lines,
  });

  /// `mPriority` (float); the chore plays at its truncation.
  final double priority;
  final FlowHandle chore;
  final List<({int id, int type})> entries;
  final ExchangeLines? lines;
  @override
  NodeKind get kind => NodeKind.exchange;
  @override
  Map<String, Object?> _fields() => {
    'priority': priority,
    'chore': chore.toJson(),
    'entries': [
      for (final e in entries) {'id': e.id, 'type': e.type},
    ],
    if (lines != null) 'lines': lines!.toJson(),
  };
}

final class ChoicesNode extends FlowNode {
  const ChoicesNode(
    super.header, {
    required this.choices,
    required this.preChoice,
    required this.postChoice,
  });
  final List<FlowChild> choices, preChoice, postChoice;
  @override
  NodeKind get kind => NodeKind.choices;
  @override
  Map<String, Object?> _fields() => {
    'choices': [for (final c in choices) c.toJson()],
    'preChoice': [for (final c in preChoice) c.toJson()],
    'postChoice': [for (final c in postChoice) c.toJson()],
  };
}

final class WaitNode extends FlowNode {
  const WaitNode(super.header, {required this.conditions});
  final List<FlowCondition> conditions;
  @override
  NodeKind get kind => NodeKind.wait;
  @override
  Map<String, Object?> _fields() => {
    'conditions': [for (final c in conditions) c.toJson()],
  };
}

final class JumpNode extends FlowNode {
  const JumpNode(
    super.header, {
    required this.jumpToLink,
    required this.jumpToName,
    required this.targetClass,
    required this.behavior,
    required this.choiceTransparency,
    required this.visibilityBehavior,
    required this.jumpToDlg,
  });

  /// Never read at run time.
  final FlowLink jumpToLink;
  final FlowSym jumpToName;

  /// 1 by name, 2 parent, 3 the node after the parent's first Wait.
  final int targetClass;

  /// 1 jump, 2 jump and return, 3 return.
  final int behavior;

  /// Editor-only (never read by the executor).
  final int choiceTransparency;

  /// 1 ignore, 2 obey the target's visibility.
  final int visibilityBehavior;
  final FlowHandle jumpToDlg;
  @override
  NodeKind get kind => NodeKind.jump;
  @override
  Map<String, Object?> _fields() => {
    'jumpToLink': jumpToLink.toJson(),
    'jumpToName': jumpToName.toJson(),
    'targetClass': targetClass,
    'behavior': behavior,
    'choiceTransparency': choiceTransparency,
    'visibilityBehavior': visibilityBehavior,
    'jumpToDlg': jumpToDlg.toJson(),
  };
}

final class IdleNode extends FlowNode {
  const IdleNode(
    super.header, {
    required this.idle,
    required this.overrideOptionTime,
    required this.overrideOptionStyle,
    required this.transitionTimeOverride,
    required this.transitionStyleOverride,
    required this.slot,
  });

  /// The idle chore; null clears the slot.
  final FlowHandle idle;

  /// 1 use the slot defaults, 2 use the override.
  final int overrideOptionTime, overrideOptionStyle;
  final double transitionTimeOverride;
  final int transitionStyleOverride;

  /// `mIdleSlot`: 1 the Background slot, n ≥ 2 "Idle Slot n−1".
  final int slot;
  @override
  NodeKind get kind => NodeKind.idle;
  @override
  Map<String, Object?> _fields() => {
    'idle': idle.toJson(),
    'overrideOptionTime': overrideOptionTime,
    'overrideOptionStyle': overrideOptionStyle,
    'transitionTimeOverride': transitionTimeOverride,
    'transitionStyleOverride': transitionStyleOverride,
    'slot': slot,
  };
}

final class ScriptNode extends FlowNode {
  const ScriptNode(
    super.header, {
    required this.script,
    required this.blocking,
    required this.executeOnRetire,
  });

  /// The Lua text verbatim.
  final String script;
  final bool blocking, executeOnRetire;
  @override
  NodeKind get kind => NodeKind.script;
  @override
  Map<String, Object?> _fields() => {
    'script': script,
    'blocking': blocking,
    'executeOnRetire': executeOnRetire,
  };
}

final class LogicNode extends FlowNode {
  const LogicNode(super.header, {required this.rule});
  final FlowRule rule;
  @override
  NodeKind get kind => NodeKind.logic;
  @override
  Map<String, Object?> _fields() => {'rule': rule.toJson()};
}

final class ConditionalNode extends FlowNode {
  const ConditionalNode(super.header, {required this.cases});
  final List<FlowChild> cases;
  @override
  NodeKind get kind => NodeKind.conditional;
  @override
  Map<String, Object?> _fields() => {
    'cases': [for (final c in cases) c.toJson()],
  };
}

final class TextNode extends FlowNode {
  const TextNode(super.header, {required this.langId});
  final int langId;
  @override
  NodeKind get kind => NodeKind.text;
  @override
  Map<String, Object?> _fields() => {'langId': langId};
}

final class NotesNode extends FlowNode {
  const NotesNode(super.header, {required this.note});
  final String note;
  @override
  NodeKind get kind => NodeKind.notes;
  @override
  Map<String, Object?> _fields() => {'note': note};
}

final class MarkerNode extends FlowNode {
  const MarkerNode(super.header);
  @override
  NodeKind get kind => NodeKind.marker;
  @override
  Map<String, Object?> _fields() => const {};
}

final class ExitNode extends FlowNode {
  const ExitNode(super.header);
  @override
  NodeKind get kind => NodeKind.exit;
  @override
  Map<String, Object?> _fields() => const {};
}

/// S2's `DlgNodeCancelChoices` (formats/s2/dialog.md).
final class CancelChoicesNode extends FlowNode {
  const CancelChoicesNode(super.header, {required this.cancelGroup});
  final int cancelGroup;
  @override
  NodeKind get kind => NodeKind.cancelChoices;
  @override
  Map<String, Object?> _fields() => {'cancelGroup': cancelGroup};
}

/// S2's `DlgNodeStoryBoard`: a tool image (formats/s2/dialog.md).
final class StoryBoardNode extends FlowNode {
  const StoryBoardNode(super.header, {required this.storyBoardImage});
  final FlowSym storyBoardImage;
  @override
  NodeKind get kind => NodeKind.storyBoard;
  @override
  Map<String, Object?> _fields() => {
    'storyBoardImage': storyBoardImage.toJson(),
  };
}

/// `DlgNodeCriteria` (Sequence and Parallel element use).
final class FlowCriteria {
  const FlowCriteria({
    required this.testType,
    required this.flagsThreshold,
    required this.criteriaThreshold,
    required this.defaultResult,
    required this.classFlags,
    required this.classIds,
  });
  final int testType,
      flagsThreshold,
      criteriaThreshold,
      defaultResult,
      classFlags;
  final List<int> classIds;

  factory FlowCriteria.fromJson(Object? j) {
    final m = j as Map<String, Object?>;
    return FlowCriteria(
      testType: m['testType'] as int,
      flagsThreshold: m['flagsThreshold'] as int,
      criteriaThreshold: m['criteriaThreshold'] as int,
      defaultResult: m['defaultResult'] as int,
      classFlags: m['classFlags'] as int,
      classIds: [for (final c in m['classIds'] as List) c as int],
    );
  }

  Map<String, Object?> toJson() => {
    'testType': testType,
    'flagsThreshold': flagsThreshold,
    'criteriaThreshold': criteriaThreshold,
    'defaultResult': defaultResult,
    'classFlags': classFlags,
    'classIds': classIds,
  };
}

final class SequenceNode extends FlowNode {
  const SequenceNode(
    super.header, {
    required this.elements,
    required this.playbackMode,
    required this.lifetimeMode,
    required this.criteria,
  });
  final List<FlowChild> elements;
  final int playbackMode, lifetimeMode;
  final FlowCriteria criteria;
  @override
  NodeKind get kind => NodeKind.sequence;
  @override
  Map<String, Object?> _fields() => {
    'elements': [for (final c in elements) c.toJson()],
    'playbackMode': playbackMode,
    'lifetimeMode': lifetimeMode,
    'criteria': criteria.toJson(),
  };
}

final class ParallelNode extends FlowNode {
  const ParallelNode(
    super.header, {
    required this.elements,
    required this.criteria,
  });
  final List<FlowChild> elements;
  final FlowCriteria criteria;
  @override
  NodeKind get kind => NodeKind.parallel;
  @override
  Map<String, Object?> _fields() => {
    'elements': [for (final c in elements) c.toJson()],
    'criteria': criteria.toJson(),
  };
}

final class ChoreNode extends FlowNode {
  const ChoreNode(
    super.header, {
    required this.chore,
    required this.priority,
    required this.looping,
  });
  final FlowHandle chore;
  final int priority;
  final bool looping;
  @override
  NodeKind get kind => NodeKind.chore;
  @override
  Map<String, Object?> _fields() => {
    'chore': chore.toJson(),
    'priority': priority,
    'looping': looping,
  };
}
