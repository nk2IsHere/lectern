// The inverse of dlogToFlow: a flow back to the dlog's typed-JSON mirror. It
// exists to prove the flow format lossless (tools/mcsm flow_gamedata_test).

import 'package:mcsm_flow/mcsm_flow.dart';

typedef _J = Map<String, Object?>;

/// The mirror root [doc] came from, without the decorative names (`name` on
/// `$sym`, `file` on `$handle`); compare it with [stripMirrorNames] of the
/// original.
Map<String, Object?> flowToDlogMirror(FlowDoc doc) => {
  r'$type': 'Dlg',
  'Baseclass_DlgObjIDOwner': _owner(doc.id),
  'Baseclass_TaskOwner': _task(doc.taskId),
  'mName': doc.dlog,
  'mVersion': doc.version,
  'mDefFolderID': _objId(doc.defaultFolder),
  'mLangDB': doc.extra['langDB'],
  'mProjectID': doc.projectId,
  'mResourceLocationID': _sym(doc.resourceLocation),
  'mChronology': doc.chronology,
  'mFlags': doc.flags,
  'mDependencies': doc.extra['dependencies'],
  'mProdReportProps': _ps(doc.prodReportProps),
  'mJiraRecordManager': doc.extra['jiraRecordManager'],
  'mbHasToolOnlyData': doc.hasToolOnlyData,
  r'$extra': {
    'folders': [for (final f in doc.folders) _folder(f)],
    'nodes': [for (final n in doc.nodes) _node(n)],
    if (doc.toolFlag != null) 'toolFlag': doc.toolFlag,
  },
};

/// [json] without the decorative names: `name` beside `$sym`, `file` beside
/// `$handle` (the converter may name more than the mirror did).
Object? stripMirrorNames(Object? json) => switch (json) {
  final Map<String, Object?> m when m.containsKey(r'$sym') => {
    for (final e in m.entries)
      if (e.key != 'name') e.key: stripMirrorNames(e.value),
  },
  final Map<String, Object?> m when m.containsKey(r'$handle') => {
    for (final e in m.entries)
      if (e.key != 'file') e.key: stripMirrorNames(e.value),
  },
  final Map<String, Object?> m => {
    for (final e in m.entries) e.key: stripMirrorNames(e.value),
  },
  final List<Object?> l => [for (final e in l) stripMirrorNames(e)],
  _ => json,
};

_J _sym(FlowSym s) => {r'$sym': hex64(s.crc)};
_J _handle(FlowHandle h) => {r'$handle': hex64(h.crc)};
_J _objId(int id) => {
  r'$type': 'DlgObjID',
  'mID': {r'$sym': hex64(id)},
};
_J _owner(int id) => {r'$type': 'DlgObjIDOwner', 'mDlgObjID': _objId(id)};
_J _link(FlowLink l) => {
  r'$type': 'DlgNodeLink',
  'Baseclass_DlgObjIDOwner': _owner(l.id),
  'mRequiredCCType': l.cc,
};
_J _task(int id) => {r'$type': 'TaskOwner', 'mTaskID': id};

_J _ps(FlowPropertySet p) => {
  r'$type': 'PropertySet',
  'version': p.version,
  'flags': p.flags,
  'parents': [for (final h in p.parents) _handle(h)],
  'props': [
    for (final x in p.props)
      {'type': x.type, 'key': _sym(x.key), 'value': x.value},
  ],
  if (p.embedded != null) 'embedded': p.embedded,
};

_J _objProps(FlowObjectProps p) {
  final extra = {
    if (p.user != null) 'user': _ps(p.user!),
    if (p.production != null) 'production': _ps(p.production!),
    if (p.tool != null) 'tool': _ps(p.tool!),
  };
  return {
    r'$type': 'DlgObjectProps',
    'mFlags': p.flags,
    if (extra.isNotEmpty) r'$extra': extra,
  };
}

_J _propsOwner(FlowObjectProps p) => {
  r'$type': 'DlgObjectPropsOwner',
  'mDlgObjectProps': _objProps(p),
};

_J _vis(FlowVisibility v) => {
  r'$type': 'DlgVisibilityConditions',
  'mbDiesOff': v.diesOff,
  'mFlags': v.flags,
  'mDownstreamVisCond': {
    r'$type': 'DlgDownstreamVisibilityConditions',
    'mNodeTypeFlags': v.downstreamNodeTypeFlags,
    'mMaxNumNodeEvals': v.downstreamMaxNodeEvals,
  },
  'mScriptVisCond': v.script,
  if (v.rule != null) r'$extra': {'rule': _rule(v.rule!)},
};

_J _visOwner(FlowVisibility v) => {
  r'$type': 'DlgVisibilityConditionsOwner',
  'mVisCond': _vis(v),
};

_J _rule(FlowRule r) => {
  r'$type': 'Rule',
  'mName': r.name,
  'mRuntimePropName': r.runtimePropName,
  'mFlags': r.flags,
  'mConditions': _group(r.conditions),
  'mActions': _group(r.actions),
  'mElse': _group(r.elseActions),
  'mAgentCategory': r.agentCategory,
};

_J _group(LogicGroup g) => {
  r'$type': 'LogicGroup',
  'mOperator': g.operator,
  'mItems': {
    r'$map': [
      for (final i in g.items) [i.agent, _item(i)],
    ],
  },
  'mLogicGroups': [for (final x in g.groups) _group(x)],
  'mGroupOperator': g.groupOperator,
  'mType': g.type,
  'mName': g.name,
};

_J _item(LogicItem i) {
  _J map<T>(List<(FlowSym, T)> l) => {
    r'$map': [
      for (final (k, v) in l) [_sym(k), v],
    ],
  };
  return {
    r'$type': 'LogicGroup::LogicItem',
    'Baseclass_PropertySet': _ps(i.props),
    'mName': i.name,
    'mKeyNegateList': map(i.negate),
    'mKeyComparisonList': map(i.comparison),
    'mKeyActionList': map(i.action),
  };
}

_J _cond(FlowCondition c) {
  final base = {
    r'$type': 'DlgCondition',
    'Baseclass_DlgObjIDOwner': _owner(c.id),
  };
  return switch (c) {
    InputCondition() => {
      r'$type': 'DlgConditionInput',
      'Baseclass_DlgCondition': base,
    },
    TimeCondition() => {
      r'$type': 'DlgConditionTime',
      'Baseclass_DlgCondition': base,
      'mDurationClass': c.durationClass,
      'mSeconds': c.seconds,
    },
    RuleCondition() => {
      r'$type': 'DlgConditionRule',
      'Baseclass_DlgCondition': base,
      'mRule': _rule(c.rule),
    },
  };
}

_J _child(FlowChild c) => {
  r'$type': c.kind.mirrorClass,
  'Baseclass_DlgChild': {
    r'$type': 'DlgChild',
    'Baseclass_DlgChainHead': {
      r'$type': 'DlgChainHead',
      'Baseclass_DlgObjIDOwner': _owner(c.id),
      'mLink': _link(c.link),
    },
    'mName': _sym(c.name),
    'Baseclass_DlgVisibilityConditionsOwner': _visOwner(c.visibility),
    'Baseclass_DlgObjectPropsOwner': _propsOwner(c.props),
    'mParent': _link(c.parent),
  },
  if (c.kind == ChildKind.choice)
    'Baseclass_DlgConditionSet': [for (final x in c.conditions) _cond(x)],
  if (c.repeat != null) 'mRepeat': c.repeat,
  if (c.playPosition != null) 'mPlayPosition': c.playPosition,
};

_J _childSet(String type, List<FlowChild> l) => {
  r'$type': type,
  'Baseclass_DlgChildSet': [for (final c in l) _child(c)],
};

_J _header(NodeHeader h) => {
  r'$type': 'DlgNode',
  'Baseclass_DlgObjIDOwner': _owner(h.id),
  'Baseclass_DlgVisibilityConditionsOwner': _visOwner(h.visibility),
  'Baseclass_DlgObjectPropsOwner': _propsOwner(h.props),
  'Baseclass_TaskOwner': _task(h.taskId),
  'mPrev': _link(h.prev),
  'mNext': _link(h.next),
  'mName': _sym(h.name),
  'mFlags': h.flags,
  'mChainContextTypeID': h.chainContext,
};

_J _criteria(FlowCriteria c) {
  _J e(String t, int v) => {
    r'$type': 'DlgNodeCriteria::$t',
    'mVal': v,
    'Baseclass_EnumBase': null,
  };
  return {
    r'$type': 'DlgNodeCriteria',
    'mTestType': e('EnumTestT', c.testType),
    'mFlagsThreshold': e('EnumThresholdT', c.flagsThreshold),
    'mCriteriaThreshold': e('EnumThresholdT', c.criteriaThreshold),
    'mDefaultResult': e('EnumDefaultResultT', c.defaultResult),
    'mClassFlags': c.classFlags,
    'mClassIDs': c.classIds,
  };
}

_J _lines(ExchangeLines l) => {
  r'$type': 'DlgLineCollection',
  'Baseclass_UID::Generator': {
    r'$type': 'UID::Generator',
    'miNextUniqueID': l.nextUid,
  },
  'mLines': {
    r'$map': [
      for (final x in l.lines)
        [
          x.key,
          {
            r'$type': 'DlgLine',
            'Baseclass_UID::Owner': {
              r'$type': 'UID::Owner',
              'miUniqueID': x.uid,
            },
            'Baseclass_DlgObjIDOwner': _owner(x.id),
            'mLangResProxy': {r'$type': 'LanguageResProxy', 'mID': x.langId},
          },
        ],
    ],
  },
};

_J _node(FlowNode n) {
  final h = _header(n.header);
  final fields = switch (n) {
    StartNode() => {'mProdReportProps': _ps(n.prodReportProps)},
    ExchangeNode() => {
      'mPriority': n.priority,
      'mhChore': _handle(n.chore),
      'mEntries': [
        for (final e in n.entries)
          {r'$type': 'DlgNodeExchange::Entry', 'mID': e.id, 'mType': e.type},
      ],
      if (n.lines != null) r'$extra': {'lines': _lines(n.lines!)},
    },
    ChoicesNode() => {
      'mChoices': _childSet('DlgChildSetChoice', n.choices),
      'mPreChoice': _childSet('DlgChildSetChoicesChildPre', n.preChoice),
      'mPostChoice': _childSet('DlgChildSetChoicesChildPost', n.postChoice),
    },
    WaitNode() => {
      'Baseclass_DlgConditionSet': [for (final c in n.conditions) _cond(c)],
    },
    JumpNode() => {
      'mJumpToLink': _link(n.jumpToLink),
      'mJumpToName': _sym(n.jumpToName),
      'mJumpTargetClass': n.targetClass,
      'mJumpBehavior': n.behavior,
      'mChoiceTransparency': n.choiceTransparency,
      'mVisibilityBehavior': n.visibilityBehavior,
      'mhJumpToDlg': _handle(n.jumpToDlg),
    },
    IdleNode() => {
      'mhIdle': _handle(n.idle),
      'mOverrideOptionTime': n.overrideOptionTime,
      'mOverrideOptionStyle': n.overrideOptionStyle,
      'mTransitionTimeOverride': n.transitionTimeOverride,
      'mTransitionStyleOverride': n.transitionStyleOverride,
      'mIdleSlot': n.slot,
    },
    ScriptNode() => {
      'mScriptText': n.script,
      'mbBlocking': n.blocking,
      'mbExecuteOnInstanceRetire': n.executeOnRetire,
    },
    LogicNode() => {'mRule': _rule(n.rule)},
    ConditionalNode() => {
      'mCases': _childSet('DlgChildSetConditionalCase', n.cases),
    },
    TextNode() => {
      'mLangResProxy': {r'$type': 'LanguageResProxy', 'mID': n.langId},
    },
    NotesNode() => {'mNoteText': n.note},
    MarkerNode() || ExitNode() => <String, Object?>{},
    CancelChoicesNode() => {'mCancelGroup': n.cancelGroup},
    StoryBoardNode() => {'mStoryBoardImage': _sym(n.storyBoardImage)},
    SequenceNode() => {
      'mElements': _childSet('DlgNodeSequence::DlgChildSetElement', n.elements),
      'mPlaybackMode': n.playbackMode,
      'mLifetimeMode': n.lifetimeMode,
      'mElemUseCriteria': _criteria(n.criteria),
    },
    ParallelNode() => {
      'mPElements': _childSet(
        'DlgNodeParallel::DlgChildSetElement',
        n.elements,
      ),
      'mElemUseCriteria': _criteria(n.criteria),
    },
    ChoreNode() => {
      'mChore': _handle(n.chore),
      'mPriority': n.priority,
      'mLooping': n.looping,
    },
  };
  return {r'$type': n.kind.mirrorClass, 'Baseclass_DlgNode': h, ...fields};
}

_J _folder(FlowFolder f) => {
  r'$type': 'DlgFolder',
  'Baseclass_DlgObjIDOwner': _owner(f.id),
  'Baseclass_DlgObjectPropsOwner': _propsOwner(f.props),
  'Baseclass_DlgChildSet': [for (final c in f.children) _child(c)],
  'Baseclass_TaskOwner': _task(f.taskId),
  'mName': _sym(f.name),
  'mProdReportProps': _ps(f.prodReportProps),
};
