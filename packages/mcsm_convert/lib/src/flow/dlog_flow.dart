// A dlog's typed-JSON mirror → our flow format (docs/formats/flow.md).

import 'package:mcsm_flow/mcsm_flow.dart';

/// A dlog the converter can't represent: the mirror path and the reason.
class ConversionError implements Exception {
  ConversionError(this.path, this.reason);
  final String path, reason;

  @override
  String toString() => 'ConversionError: $path: $reason';
}

/// The flow of a dlog's typed-JSON mirror root (`metaFileToJson(f)['root']`,
/// `$type` `Dlg`). [names] names the Symbols and handles the mirror left
/// unnamed. Throws [ConversionError] on an unknown class, a `$rawString` or
/// `$f32bits` value, or a shape error.
FlowDoc dlogToFlow(
  Map<String, Object?> root, {
  String? Function(int crc)? names,
}) => _Reader(names ?? (_) => null).doc(root);

typedef _J = Map<String, Object?>;

class _Reader {
  _Reader(this.names);
  final String? Function(int crc) names;

  /// Runs [read] under [path]: errors gain the path.
  T at<T>(String path, T Function() read) {
    try {
      return read();
    } on ConversionError catch (e) {
      throw ConversionError(
        e.path.isEmpty ? path : '$path.${e.path}',
        e.reason,
      );
    } on TypeError catch (e) {
      throw ConversionError(path, 'unexpected shape ($e)');
    } on FormatException catch (e) {
      throw ConversionError(path, e.message);
    }
  }

  _J obj(Object? v, [String? type]) {
    if (v is! Map<String, Object?>) {
      throw ConversionError('', 'expected an object, got ${v.runtimeType}');
    }
    if (type != null && v[r'$type'] != type) {
      throw ConversionError('', 'expected $type, got ${v[r'$type']}');
    }
    return v;
  }

  int i(_J m, String k) => switch (m[k]) {
    final int v => v,
    final v => throw ConversionError(k, 'expected an int, got $v'),
  };

  bool b(_J m, String k) => switch (m[k]) {
    final bool v => v,
    final v => throw ConversionError(k, 'expected a bool, got $v'),
  };

  String s(_J m, String k) => switch (m[k]) {
    final String v => v,
    {r'$rawString': _} => throw ConversionError(
      k,
      r'non-UTF-8 string ($rawString) is not supported',
    ),
    final v => throw ConversionError(k, 'expected a string, got $v'),
  };

  double f(_J m, String k) => switch (m[k]) {
    final num v => v.toDouble(),
    {r'$f32bits': _} => throw ConversionError(
      k,
      r'float bit pattern ($f32bits) is not supported',
    ),
    final v => throw ConversionError(k, 'expected a float, got $v'),
  };

  List<Object?> list(_J m, String k) => switch (m[k]) {
    final List<Object?> v => v,
    final v => throw ConversionError(k, 'expected a list, got $v'),
  };

  List<List<Object?>> pairs(_J m, String k) => [
    for (final p in list(obj(m[k]), r'$map')) p as List<Object?>,
  ];

  FlowSym sym(Object? v) {
    final m = obj(v);
    final crc = parseHex64(m[r'$sym'] as String);
    return FlowSym(crc, m['name'] as String? ?? (crc == 0 ? null : names(crc)));
  }

  FlowHandle handle(Object? v) {
    final m = obj(v);
    final crc = parseHex64(m[r'$handle'] as String);
    return FlowHandle(
      crc,
      m['file'] as String? ?? (crc == 0 ? null : names(crc)),
    );
  }

  int objId(Object? v) =>
      parseHex64((obj(v, 'DlgObjID')['mID'] as Map)[r'$sym'] as String);

  int owner(Object? v) => objId(obj(v, 'DlgObjIDOwner')['mDlgObjID']);

  FlowLink link(Object? v) {
    final m = obj(v, 'DlgNodeLink');
    return FlowLink(
      owner(m['Baseclass_DlgObjIDOwner']),
      i(m, 'mRequiredCCType'),
    );
  }

  int task(Object? v) => i(obj(v, 'TaskOwner'), 'mTaskID');

  FlowPropertySet ps(Object? v) {
    final m = obj(v, 'PropertySet');
    return FlowPropertySet(
      version: i(m, 'version'),
      flags: i(m, 'flags'),
      parents: [for (final p in list(m, 'parents')) handle(p)],
      props: [
        for (final p in list(m, 'props'))
          FlowProp(
            sym(obj(p)['key']),
            (p as Map)['type'] as String,
            p['value'],
          ),
      ],
      embedded: m['embedded'],
    );
  }

  FlowObjectProps objProps(Object? v) {
    final m = obj(v, 'DlgObjectProps');
    final x = (m[r'$extra'] as Map?)?.cast<String, Object?>() ?? const {};
    FlowPropertySet? set(String k) =>
        x[k] == null ? null : at(k, () => ps(x[k]));
    return FlowObjectProps(
      flags: i(m, 'mFlags'),
      user: set('user'),
      production: set('production'),
      tool: set('tool'),
    );
  }

  FlowObjectProps propsOwner(Object? v) =>
      objProps(obj(v, 'DlgObjectPropsOwner')['mDlgObjectProps']);

  FlowVisibility vis(Object? v) {
    final m = obj(v, 'DlgVisibilityConditions');
    final d = obj(m['mDownstreamVisCond'], 'DlgDownstreamVisibilityConditions');
    final x = (m[r'$extra'] as Map?)?.cast<String, Object?>();
    return FlowVisibility(
      diesOff: b(m, 'mbDiesOff'),
      flags: i(m, 'mFlags'),
      downstreamNodeTypeFlags: i(d, 'mNodeTypeFlags'),
      downstreamMaxNodeEvals: i(d, 'mMaxNumNodeEvals'),
      script: s(m, 'mScriptVisCond'),
      rule: x?['rule'] == null ? null : at('rule', () => rule(x!['rule'])),
    );
  }

  FlowVisibility visOwner(Object? v) =>
      vis(obj(v, 'DlgVisibilityConditionsOwner')['mVisCond']);

  FlowRule rule(Object? v) {
    final m = obj(v, 'Rule');
    return FlowRule(
      name: s(m, 'mName'),
      runtimePropName: s(m, 'mRuntimePropName'),
      flags: i(m, 'mFlags'),
      conditions: at('mConditions', () => group(m['mConditions'])),
      actions: at('mActions', () => group(m['mActions'])),
      elseActions: at('mElse', () => group(m['mElse'])),
      agentCategory: s(m, 'mAgentCategory'),
    );
  }

  LogicGroup group(Object? v) {
    final m = obj(v, 'LogicGroup');
    return LogicGroup(
      operator: i(m, 'mOperator'),
      items: [
        for (final p in pairs(m, 'mItems'))
          at('mItems[${p[0]}]', () => item(p[0] as String, p[1])),
      ],
      groups: [
        for (final (n, g) in list(m, 'mLogicGroups').indexed)
          at('mLogicGroups[$n]', () => group(g)),
      ],
      groupOperator: i(m, 'mGroupOperator'),
      type: i(m, 'mType'),
      name: s(m, 'mName'),
    );
  }

  LogicItem item(String agent, Object? v) {
    final m = obj(v, 'LogicGroup::LogicItem');
    return LogicItem(
      agent: agent,
      name: s(m, 'mName'),
      props: ps(m['Baseclass_PropertySet']),
      negate: [
        for (final p in pairs(m, 'mKeyNegateList')) (sym(p[0]), p[1] as bool),
      ],
      comparison: [
        for (final p in pairs(m, 'mKeyComparisonList'))
          (sym(p[0]), p[1] as int),
      ],
      action: [
        for (final p in pairs(m, 'mKeyActionList')) (sym(p[0]), p[1] as int),
      ],
    );
  }

  FlowCondition cond(Object? v) {
    final m = obj(v);
    final id = owner(
      obj(
        m['Baseclass_DlgCondition'],
        'DlgCondition',
      )['Baseclass_DlgObjIDOwner'],
    );
    return switch (m[r'$type']) {
      'DlgConditionInput' => InputCondition(id),
      'DlgConditionTime' => TimeCondition(
        id,
        durationClass: i(m, 'mDurationClass'),
        seconds: f(m, 'mSeconds'),
      ),
      'DlgConditionRule' => RuleCondition(
        id,
        rule: at('mRule', () => rule(m['mRule'])),
      ),
      final t => throw ConversionError('', 'unknown condition class $t'),
    };
  }

  FlowChild child(Object? v) {
    final m = obj(v);
    final type = m[r'$type'];
    final kind = ChildKind.values
        .where((k) => k.mirrorClass == type)
        .firstOrNull;
    if (kind == null) throw ConversionError('', 'unknown child class $type');
    final c = obj(m['Baseclass_DlgChild'], 'DlgChild');
    final head = obj(c['Baseclass_DlgChainHead'], 'DlgChainHead');
    return FlowChild(
      kind: kind,
      id: owner(head['Baseclass_DlgObjIDOwner']),
      link: link(head['mLink']),
      name: sym(c['mName']),
      visibility: at(
        'visibility',
        () => visOwner(c['Baseclass_DlgVisibilityConditionsOwner']),
      ),
      props: at('props', () => propsOwner(c['Baseclass_DlgObjectPropsOwner'])),
      parent: link(c['mParent']),
      conditions: [
        if (kind == ChildKind.choice)
          for (final (n, x) in list(m, 'Baseclass_DlgConditionSet').indexed)
            at('conditions[$n]', () => cond(x)),
      ],
      repeat: kind == ChildKind.sequenceElement ? i(m, 'mRepeat') : null,
      playPosition: kind == ChildKind.sequenceElement
          ? i(m, 'mPlayPosition')
          : null,
    );
  }

  List<FlowChild> children(List<Object?> l) => [
    for (final (n, c) in l.indexed) at('[$n]', () => child(c)),
  ];

  List<FlowChild> childSet(_J m, String k, String type) =>
      at(k, () => children(list(obj(m[k], type), 'Baseclass_DlgChildSet')));

  NodeHeader header(Object? v) {
    final m = obj(v, 'DlgNode');
    return NodeHeader(
      id: owner(m['Baseclass_DlgObjIDOwner']),
      name: sym(m['mName']),
      prev: link(m['mPrev']),
      next: link(m['mNext']),
      flags: i(m, 'mFlags'),
      chainContext: i(m, 'mChainContextTypeID'),
      visibility: at(
        'visibility',
        () => visOwner(m['Baseclass_DlgVisibilityConditionsOwner']),
      ),
      props: at('props', () => propsOwner(m['Baseclass_DlgObjectPropsOwner'])),
      taskId: task(m['Baseclass_TaskOwner']),
    );
  }

  FlowCriteria criteria(Object? v) {
    final m = obj(v, 'DlgNodeCriteria');
    int e(String k) => i(obj(m[k]), 'mVal');
    return FlowCriteria(
      testType: e('mTestType'),
      flagsThreshold: e('mFlagsThreshold'),
      criteriaThreshold: e('mCriteriaThreshold'),
      defaultResult: e('mDefaultResult'),
      classFlags: i(m, 'mClassFlags'),
      classIds: [for (final c in list(m, 'mClassIDs')) c as int],
    );
  }

  ExchangeLines lines(Object? v) {
    final m = obj(v, 'DlgLineCollection');
    return ExchangeLines(
      nextUid: i(
        obj(m['Baseclass_UID::Generator'], 'UID::Generator'),
        'miNextUniqueID',
      ),
      lines: [
        for (final p in pairs(m, 'mLines'))
          () {
            final l = obj(p[1], 'DlgLine');
            return ExchangeLine(
              key: p[0] as int,
              uid: i(
                obj(l['Baseclass_UID::Owner'], 'UID::Owner'),
                'miUniqueID',
              ),
              id: owner(l['Baseclass_DlgObjIDOwner']),
              langId: i(obj(l['mLangResProxy'], 'LanguageResProxy'), 'mID'),
            );
          }(),
      ],
    );
  }

  FlowNode node(Object? v) {
    final m = obj(v);
    final t = m[r'$type'];
    if (!NodeKind.values.any((k) => k.mirrorClass == t)) {
      throw ConversionError('', 'unknown node class $t');
    }
    final h = at('Baseclass_DlgNode', () => header(m['Baseclass_DlgNode']));
    List<FlowCondition> conds() => [
      for (final (n, x) in list(m, 'Baseclass_DlgConditionSet').indexed)
        at('conditions[$n]', () => cond(x)),
    ];
    return switch (t) {
      'DlgNodeStart' => StartNode(
        h,
        prodReportProps: ps(m['mProdReportProps']),
      ),
      'DlgNodeExchange' => ExchangeNode(
        h,
        priority: f(m, 'mPriority'),
        chore: handle(m['mhChore']),
        entries: [
          for (final e in list(m, 'mEntries'))
            (
              id: i(obj(e, 'DlgNodeExchange::Entry'), 'mID'),
              type: i(e as _J, 'mType'),
            ),
        ],
        lines: switch (m[r'$extra']) {
          {'lines': final l} => at('lines', () => lines(l)),
          _ => null,
        },
      ),
      'DlgNodeChoices' => ChoicesNode(
        h,
        choices: childSet(m, 'mChoices', 'DlgChildSetChoice'),
        preChoice: childSet(m, 'mPreChoice', 'DlgChildSetChoicesChildPre'),
        postChoice: childSet(m, 'mPostChoice', 'DlgChildSetChoicesChildPost'),
      ),
      'DlgNodeWait' => WaitNode(h, conditions: conds()),
      'DlgNodeJump' => JumpNode(
        h,
        jumpToLink: link(m['mJumpToLink']),
        jumpToName: sym(m['mJumpToName']),
        targetClass: i(m, 'mJumpTargetClass'),
        behavior: i(m, 'mJumpBehavior'),
        choiceTransparency: i(m, 'mChoiceTransparency'),
        visibilityBehavior: i(m, 'mVisibilityBehavior'),
        jumpToDlg: handle(m['mhJumpToDlg']),
      ),
      'DlgNodeIdle' => IdleNode(
        h,
        idle: handle(m['mhIdle']),
        overrideOptionTime: i(m, 'mOverrideOptionTime'),
        overrideOptionStyle: i(m, 'mOverrideOptionStyle'),
        transitionTimeOverride: f(m, 'mTransitionTimeOverride'),
        transitionStyleOverride: i(m, 'mTransitionStyleOverride'),
        slot: i(m, 'mIdleSlot'),
      ),
      'DlgNodeScript' => ScriptNode(
        h,
        script: s(m, 'mScriptText'),
        blocking: b(m, 'mbBlocking'),
        executeOnRetire: b(m, 'mbExecuteOnInstanceRetire'),
      ),
      'DlgNodeLogic' => LogicNode(h, rule: at('mRule', () => rule(m['mRule']))),
      'DlgNodeConditional' => ConditionalNode(
        h,
        cases: childSet(m, 'mCases', 'DlgChildSetConditionalCase'),
      ),
      'DlgNodeText' => TextNode(
        h,
        langId: i(obj(m['mLangResProxy'], 'LanguageResProxy'), 'mID'),
      ),
      'DlgNodeNotes' => NotesNode(h, note: s(m, 'mNoteText')),
      'DlgNodeMarker' => MarkerNode(h),
      'DlgNodeExit' => ExitNode(h),
      'DlgNodeCancelChoices' => CancelChoicesNode(
        h,
        cancelGroup: i(m, 'mCancelGroup'),
      ),
      'DlgNodeStoryBoard' => StoryBoardNode(
        h,
        storyBoardImage: sym(m['mStoryBoardImage']),
      ),
      'DlgNodeSequence' => SequenceNode(
        h,
        elements: childSet(
          m,
          'mElements',
          'DlgNodeSequence::DlgChildSetElement',
        ),
        playbackMode: i(m, 'mPlaybackMode'),
        lifetimeMode: i(m, 'mLifetimeMode'),
        criteria: criteria(m['mElemUseCriteria']),
      ),
      'DlgNodeParallel' => ParallelNode(
        h,
        elements: childSet(
          m,
          'mPElements',
          'DlgNodeParallel::DlgChildSetElement',
        ),
        criteria: criteria(m['mElemUseCriteria']),
      ),
      'DlgNodeChore' => ChoreNode(
        h,
        chore: handle(m['mChore']),
        priority: i(m, 'mPriority'),
        looping: b(m, 'mLooping'),
      ),
      _ => throw StateError('unreachable'),
    };
  }

  FlowFolder folder(Object? v) {
    final m = obj(v, 'DlgFolder');
    return FlowFolder(
      id: owner(m['Baseclass_DlgObjIDOwner']),
      name: sym(m['mName']),
      props: propsOwner(m['Baseclass_DlgObjectPropsOwner']),
      children: at(
        'children',
        () => children(list(m, 'Baseclass_DlgChildSet')),
      ),
      taskId: task(m['Baseclass_TaskOwner']),
      prodReportProps: ps(m['mProdReportProps']),
    );
  }

  FlowDoc doc(_J root) => at('root', () {
    final m = obj(root, 'Dlg');
    final x = obj(m[r'$extra']);
    final folders = [
      for (final (n, fo) in list(x, 'folders').indexed)
        at(
          r'$extra.folders['
          '$n]',
          () => folder(fo),
        ),
    ];
    final nodes = [
      for (final (n, no) in list(x, 'nodes').indexed)
        at(
          r'$extra.nodes['
          '$n]',
          () => node(no),
        ),
    ];
    return FlowDoc(
      dlog: s(m, 'mName'),
      id: owner(m['Baseclass_DlgObjIDOwner']),
      version: i(m, 'mVersion'),
      defaultFolder: objId(m['mDefFolderID']),
      projectId: i(m, 'mProjectID'),
      resourceLocation: sym(m['mResourceLocationID']),
      chronology: i(m, 'mChronology'),
      flags: i(m, 'mFlags'),
      hasToolOnlyData: b(m, 'mbHasToolOnlyData'),
      toolFlag: x['toolFlag'] as bool?,
      taskId: task(m['Baseclass_TaskOwner']),
      prodReportProps: ps(m['mProdReportProps']),
      extra: {
        'langDB': m['mLangDB'],
        'dependencies': m['mDependencies'],
        'jiraRecordManager': m['mJiraRecordManager'],
      },
      folders: folders,
      nodes: nodes,
    );
  });
}

/// Names worth trying for a dlog's unnamed Symbols (node names live outside
/// the dlog): from [fileNames], the `<node>` of every chore named
/// `<dlog stem>_<node>[_<n>].chore` (the performance chores), and every quoted string literal in the
/// dlog's script and visibility texts.
Iterable<String> flowNameCandidates(
  Map<String, Object?> root,
  Iterable<String> fileNames,
) sync* {
  final stem = (root['mName'] as String? ?? '').replaceAll(
    RegExp(r'\.dlog$', caseSensitive: false),
    '',
  );
  final chore = RegExp(
    '^${RegExp.escape(stem)}_(.+?)(?:_[0-9]+)?\\.chore\$',
    caseSensitive: false,
  );
  for (final n in fileNames) {
    final m = chore.firstMatch(n);
    if (m != null) yield m[1]!;
  }
  final literal = RegExp(
    '"([^"\\\\]*)"'
    r"|'([^'\\]*)'",
  );
  Iterable<String> texts(Object? j) sync* {
    switch (j) {
      case final Map<String, Object?> m:
        for (final MapEntry(:key, :value) in m.entries) {
          if ((key == 'mScriptText' || key == 'mScriptVisCond') &&
              value is String) {
            yield value;
          } else {
            yield* texts(value);
          }
        }
      case final List<Object?> l:
        for (final x in l) {
          yield* texts(x);
        }
    }
  }

  for (final t in texts(root)) {
    for (final m in literal.allMatches(t)) {
      yield m[1] ?? m[2]!;
    }
  }
}
