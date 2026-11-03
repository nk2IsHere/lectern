// A hand-written typed-JSON dlog mirror, in the shapes `metaFileToJson` gives
// for S1 dlogs (no game data).
import 'package:mcsm_flow/mcsm_flow.dart' show hex64, nullDlgObjId;

typedef J = Map<String, Object?>;

J sym(int crc, [String? name]) => {r'$sym': hex64(crc), 'name': ?name};
J handle(int crc, [String? file]) => {r'$handle': hex64(crc), 'file': ?file};

J objId(int id) => {
  r'$type': 'DlgObjID',
  'mID': sym(id, id == nullDlgObjId ? '_*_**_TheEnd_**_*_' : null),
};
J owner(int id) => {r'$type': 'DlgObjIDOwner', 'mDlgObjID': objId(id)};
J link(int id, [int cc = 1]) => {
  r'$type': 'DlgNodeLink',
  'Baseclass_DlgObjIDOwner': owner(id),
  'mRequiredCCType': cc,
};
J task([int id = 0]) => {r'$type': 'TaskOwner', 'mTaskID': id};

J ps(List<J> props, {List<J> parents = const [], int flags = 0}) => {
  r'$type': 'PropertySet',
  'version': 2,
  'flags': flags,
  'parents': parents,
  'props': props,
};
J prop(String type, J key, Object? value) => {
  'type': type,
  'key': key,
  'value': value,
};

J vis({bool diesOff = false, String script = '', J? rule}) => {
  r'$type': 'DlgVisibilityConditions',
  'mbDiesOff': diesOff,
  'mFlags': rule == null ? 0 : 1,
  'mDownstreamVisCond': {
    r'$type': 'DlgDownstreamVisibilityConditions',
    'mNodeTypeFlags': 0,
    'mMaxNumNodeEvals': -999,
  },
  'mScriptVisCond': script,
  if (rule != null) r'$extra': {'rule': rule},
};
J objProps({J? user}) => {
  r'$type': 'DlgObjectProps',
  'mFlags': user == null ? 0 : 1,
  if (user != null) r'$extra': {'user': user},
};

J group(
  int type,
  List<(String, J)> items, {
  int op = 1,
  List<J> groups = const [],
}) => {
  r'$type': 'LogicGroup',
  'mOperator': op,
  'mItems': {
    r'$map': [
      for (final (a, i) in items) [a, i],
    ],
  },
  'mLogicGroups': groups,
  'mGroupOperator': 1,
  'mType': type,
  'mName': '0',
};
J item(
  String agent,
  J key,
  String type,
  Object? value, {
  int comparison = 0,
  bool negate = false,
  int? action,
}) => {
  r'$type': 'LogicGroup::LogicItem',
  'Baseclass_PropertySet': ps([prop(type, key, value)]),
  'mName': agent,
  'mKeyNegateList': {
    r'$map': [
      [key, negate],
    ],
  },
  'mKeyComparisonList': {
    r'$map': [
      [key, comparison],
    ],
  },
  'mKeyActionList': {
    r'$map': [
      if (action != null) [key, action],
    ],
  },
};
J rule({
  J? conditions,
  J? actions,
  int flags = 3,
  String prefix = 'template:  ',
}) => {
  r'$type': 'Rule',
  'mName': '',
  'mRuntimePropName': prefix,
  'mFlags': flags,
  'mConditions': conditions ?? group(1, []),
  'mActions': actions ?? group(2, []),
  'mElse': group(2, []),
  'mAgentCategory': '',
};

J condInput() => {
  r'$type': 'DlgConditionInput',
  'Baseclass_DlgCondition': {
    r'$type': 'DlgCondition',
    'Baseclass_DlgObjIDOwner': owner(nullDlgObjId),
  },
};
J condTime(int cls, double seconds) => {
  r'$type': 'DlgConditionTime',
  'Baseclass_DlgCondition': {
    r'$type': 'DlgCondition',
    'Baseclass_DlgObjIDOwner': owner(nullDlgObjId),
  },
  'mDurationClass': cls,
  'mSeconds': seconds,
};
J condRule(J r) => {
  r'$type': 'DlgConditionRule',
  'Baseclass_DlgCondition': {
    r'$type': 'DlgCondition',
    'Baseclass_DlgObjIDOwner': owner(nullDlgObjId),
  },
  'mRule': r,
};

J dlgChild(int id, int first, int parent, {J? name, J? visM, J? propsM}) => {
  r'$type': 'DlgChild',
  'Baseclass_DlgChainHead': {
    r'$type': 'DlgChainHead',
    'Baseclass_DlgObjIDOwner': owner(id),
    'mLink': link(first),
  },
  'mName': name ?? sym(0),
  'Baseclass_DlgVisibilityConditionsOwner': {
    r'$type': 'DlgVisibilityConditionsOwner',
    'mVisCond': visM ?? vis(),
  },
  'Baseclass_DlgObjectPropsOwner': {
    r'$type': 'DlgObjectPropsOwner',
    'mDlgObjectProps': propsM ?? objProps(),
  },
  'mParent': link(parent),
};
J child(
  String type,
  int id,
  int first,
  int parent, {
  J? visM,
  J? propsM,
  List<J>? conds,
  int? repeat,
  int? playPosition,
}) => {
  r'$type': type,
  'Baseclass_DlgChild': dlgChild(id, first, parent, visM: visM, propsM: propsM),
  'Baseclass_DlgConditionSet': ?conds,
  'mRepeat': ?repeat,
  'mPlayPosition': ?playPosition,
};
J childSet(String type, List<J> children) => {
  r'$type': type,
  'Baseclass_DlgChildSet': children,
};

J base(
  int id, {
  J? name,
  int prev = nullDlgObjId,
  int prevCc = 1,
  int next = nullDlgObjId,
  int flags = 0,
  int cc = 2,
  J? visM,
  J? propsM,
}) => {
  r'$type': 'DlgNode',
  'Baseclass_DlgObjIDOwner': owner(id),
  'Baseclass_DlgVisibilityConditionsOwner': {
    r'$type': 'DlgVisibilityConditionsOwner',
    'mVisCond': visM ?? vis(),
  },
  'Baseclass_DlgObjectPropsOwner': {
    r'$type': 'DlgObjectPropsOwner',
    'mDlgObjectProps': propsM ?? objProps(),
  },
  'Baseclass_TaskOwner': task(),
  'mPrev': link(prev, prevCc),
  'mNext': link(next),
  'mName': name ?? sym(0),
  'mFlags': flags,
  'mChainContextTypeID': cc,
};

J node(String type, J base, [J fields = const {}]) => {
  r'$type': type,
  'Baseclass_DlgNode': base,
  ...fields,
};

J criteria() {
  J e(String t, int v) => {
    r'$type': 'DlgNodeCriteria::$t',
    'mVal': v,
    'Baseclass_EnumBase': null,
  };
  return {
    r'$type': 'DlgNodeCriteria',
    'mTestType': e('EnumTestT', 1),
    'mFlagsThreshold': e('EnumThresholdT', 1),
    'mCriteriaThreshold': e('EnumThresholdT', 1),
    'mDefaultResult': e('EnumDefaultResultT', 2),
    'mClassFlags': 0,
    'mClassIDs': [3],
  };
}

J folder(int id, List<J> children) => {
  r'$type': 'DlgFolder',
  'Baseclass_DlgObjIDOwner': owner(id),
  'Baseclass_DlgObjectPropsOwner': {
    r'$type': 'DlgObjectPropsOwner',
    'mDlgObjectProps': objProps(),
  },
  'Baseclass_DlgChildSet': children,
  'Baseclass_TaskOwner': task(),
  'mName': sym(0),
  'mProdReportProps': ps([], flags: 33554432),
};

J dlg(List<J> folders, List<J> nodes) => {
  r'$type': 'Dlg',
  'Baseclass_DlgObjIDOwner': owner(0x643a9fc3129a2255),
  'Baseclass_TaskOwner': task(),
  'mName': 'env_test.dlog',
  'mVersion': 1,
  'mDefFolderID': objId(0xf0),
  'mLangDB': {
    r'$type': 'LanguageDB',
    'Baseclass_UID::Owner': {r'$type': 'UID::Owner', 'miUniqueID': 84},
    'mLanguageResources': {r'$map': []},
    'mFlags': 0,
  },
  'mProjectID': 175,
  'mResourceLocationID': sym(0x40fdc0820f40cc37),
  'mChronology': 20,
  'mFlags': 4,
  'mDependencies': null,
  'mProdReportProps': ps([], flags: 33554432),
  'mJiraRecordManager': null,
  'mbHasToolOnlyData': true,
  r'$extra': {'folders': folders, 'nodes': nodes, 'toolFlag': false},
};

const kReuben = 0x5c2f62fae7369974;
const kSelectable = 0xaab30d105f8b30be;
const kDisplay = 0xbf8120cd40f4b410;

/// Three folder chains covering every S1 node class, child class and
/// condition class:
/// - 1 Start → 2 Script → 3 Exchange (lines) → 4 Choices (input; pre; post)
///   → 5 Idle → 6 Wait (time 2) → 7 Jump (class 3);
/// - 10 Start → 11 Logic (nested group, negated comparison 2, action 1)
///   → 12 Conditional (rule case, script case) → 13 Text → 14 Notes
///   → 15 Marker → 16 Exit;
/// - 20 Start → 21 Sequence (2 elements) → 22 Parallel → 23 Chore
///   → 24 Wait (rule condition, time 1) → 25 Jump (by name `cs_test`, jump+return).
/// Choice and case chains: 30 Exchange (choice 0x40), 31 Idle (post 0x42),
/// 32 Exchange (case 0x50), 33 Exchange (case 0x51), 34/35 Marker (sequence
/// elements 0x60/0x61), 36 Marker (parallel element 0x70).
J sampleDlog() {
  final reuben = sym(kReuben, '1 - Reuben Choice');
  final sel = sym(kSelectable);
  final nested = rule(
    conditions: group(
      1,
      [
        (
          'logic_game',
          item('logic_game', reuben, 'int32', 1, comparison: 2, negate: true),
        ),
      ],
      groups: [
        group(1, [('Reuben', item('Reuben', sel, 'bool', true))], op: 2),
      ],
    ),
    actions: group(2, [
      ('logic_game', item('logic_game', reuben, 'int32', 3, action: 1)),
    ]),
  );
  final display = ps(
    [
      prop('LanguageResProxy', sym(kDisplay, 'Choice Display Text'), {
        r'$type': 'LanguageResProxy',
        'mID': 367345863,
      }),
    ],
    parents: [
      handle(0x5656c32b333d4ae3, 'module_dlg_choice_presentation.prop'),
    ],
  );
  return dlg(
    [
      folder(0xf0, [
        child('DlgFolderChild', 0x80, 1, nullDlgObjId),
        child('DlgFolderChild', 0x81, 10, nullDlgObjId),
        child('DlgFolderChild', 0x82, 20, nullDlgObjId),
      ]),
    ],
    [
      node(
        'DlgNodeStart',
        base(
          1,
          name: sym(0xc520278c7d71e71e),
          prev: 0x80,
          next: 2,
          flags: 4,
          cc: 1,
        ),
        {'mProdReportProps': ps([], flags: 33554432)},
      ),
      node(
        'DlgNodeScript',
        base(2, prev: 1, prevCc: 2, next: 3, visM: vis(diesOff: true)),
        {
          'mScriptText': 'Checkpoint( "cs_test", "101_chapter1" );',
          'mbBlocking': false,
          'mbExecuteOnInstanceRetire': false,
        },
      ),
      {
        r'$type': 'DlgNodeExchange',
        'mPriority': 9900.0,
        'mhChore': handle(0x58c8a2ccf91bb6e7, 'env_test_cs_test_1.chore'),
        'Baseclass_DlgNode': base(3, prev: 2, prevCc: 2, next: 4, flags: 2),
        'mEntries': [
          {r'$type': 'DlgNodeExchange::Entry', 'mID': 1, 'mType': 1},
        ],
        r'$extra': {
          'lines': {
            r'$type': 'DlgLineCollection',
            'Baseclass_UID::Generator': {
              r'$type': 'UID::Generator',
              'miNextUniqueID': 2,
            },
            'mLines': {
              r'$map': [
                [
                  1,
                  {
                    r'$type': 'DlgLine',
                    'Baseclass_UID::Owner': {
                      r'$type': 'UID::Owner',
                      'miUniqueID': 1,
                    },
                    'Baseclass_DlgObjIDOwner': owner(0x80965054fe99f6d7),
                    'mLangResProxy': {
                      r'$type': 'LanguageResProxy',
                      'mID': 367345956,
                    },
                  },
                ],
              ],
            },
          },
        },
      },
      node('DlgNodeChoices', base(4, prev: 3, prevCc: 2, next: 5), {
        'mChoices': childSet('DlgChildSetChoice', [
          child(
            'DlgChoice',
            0x40,
            30,
            4,
            propsM: objProps(user: display),
            conds: [condInput()],
          ),
        ]),
        'mPreChoice': childSet('DlgChildSetChoicesChildPre', [
          child('DlgChoicesChildPre', 0x41, nullDlgObjId, 4),
        ]),
        'mPostChoice': childSet('DlgChildSetChoicesChildPost', [
          child('DlgChoicesChildPost', 0x42, 31, 4),
        ]),
      }),
      node('DlgNodeIdle', base(5, prev: 4, prevCc: 2, next: 6, flags: 4), {
        'mhIdle': handle(0x77, 'bg_test_blocker.chore'),
        'mOverrideOptionTime': 1,
        'mOverrideOptionStyle': 1,
        'mTransitionTimeOverride': 0.25,
        'mTransitionStyleOverride': 4,
        'mIdleSlot': 1,
      }),
      node('DlgNodeWait', base(6, prev: 5, prevCc: 2, next: 7), {
        'Baseclass_DlgConditionSet': [condTime(2, 1.0)],
      }),
      node('DlgNodeJump', base(7, prev: 6, prevCc: 2, cc: 1), {
        'mJumpToLink': link(nullDlgObjId),
        'mJumpToName': sym(0),
        'mJumpTargetClass': 3,
        'mJumpBehavior': 1,
        'mChoiceTransparency': 0,
        'mVisibilityBehavior': 1,
        'mhJumpToDlg': handle(0),
      }),
      node('DlgNodeStart', base(10, prev: 0x81, next: 11, flags: 4, cc: 1), {
        'mProdReportProps': ps([], flags: 33554432),
      }),
      node('DlgNodeLogic', base(11, prev: 10, prevCc: 2, next: 12), {
        'mRule': nested,
      }),
      node(
        'DlgNodeConditional',
        base(12, prev: 11, prevCc: 2, next: 13, cc: 1),
        {
          'mCases': childSet('DlgChildSetConditionalCase', [
            child(
              'DlgConditionalCase',
              0x50,
              32,
              12,
              visM: vis(
                rule: rule(
                  conditions: group(1, [
                    ('logic_game', item('logic_game', reuben, 'int32', 1)),
                  ]),
                  flags: 5,
                  prefix: 'env_test:  ',
                ),
              ),
            ),
            child(
              'DlgConditionalCase',
              0x51,
              33,
              12,
              visM: vis(script: 'not PlayerChoice_IsFemale()'),
            ),
          ]),
        },
      ),
      node('DlgNodeText', base(13, prev: 12, next: 14, cc: 3), {
        'mLangResProxy': {r'$type': 'LanguageResProxy', 'mID': 367345936},
      }),
      node('DlgNodeNotes', base(14, prev: 13, next: 15, cc: 1), {
        'mNoteText': 'Freewalk to the chests.',
      }),
      node('DlgNodeMarker', base(15, prev: 14, next: 16)),
      node('DlgNodeExit', base(16, prev: 15, flags: 4)),
      node('DlgNodeStart', base(20, prev: 0x82, next: 21, flags: 4, cc: 1), {
        'mProdReportProps': ps([], flags: 33554432),
      }),
      node('DlgNodeSequence', base(21, prev: 20, next: 22, cc: 1), {
        'mElements': childSet('DlgNodeSequence::DlgChildSetElement', [
          child(
            'DlgNodeSequence::Element',
            0x60,
            34,
            21,
            repeat: 2,
            playPosition: 1,
          ),
          child(
            'DlgNodeSequence::Element',
            0x61,
            35,
            21,
            repeat: 2,
            playPosition: 1,
          ),
        ]),
        'mPlaybackMode': 1,
        'mLifetimeMode': 3,
        'mElemUseCriteria': criteria(),
      }),
      node('DlgNodeParallel', base(22, prev: 21, next: 23, cc: 1), {
        'mPElements': childSet('DlgNodeParallel::DlgChildSetElement', [
          child('DlgNodeParallel::PElement', 0x70, 36, 22),
        ]),
        'mElemUseCriteria': criteria(),
      }),
      {
        r'$type': 'DlgNodeChore',
        'mChore': handle(0x88, 'amb_test.chore'),
        'mPriority': 100,
        'mLooping': true,
        'Baseclass_DlgNode': base(23, prev: 22, next: 24, flags: 4),
      },
      node('DlgNodeWait', base(24, prev: 23, next: 25), {
        'Baseclass_DlgConditionSet': [condRule(nested), condTime(1, 2.5)],
      }),
      node('DlgNodeJump', base(25, prev: 24, cc: 1), {
        'mJumpToLink': link(nullDlgObjId),
        'mJumpToName': sym(0xc520278c7d71e71e),
        'mJumpTargetClass': 1,
        'mJumpBehavior': 2,
        'mChoiceTransparency': 0,
        'mVisibilityBehavior': 2,
        'mhJumpToDlg': handle(0),
      }),
      {
        r'$type': 'DlgNodeExchange',
        'mPriority': 9900.0,
        'mhChore': handle(0x99),
        'Baseclass_DlgNode': base(30, prev: 0x40, flags: 4),
        'mEntries': <J>[],
      },
      node('DlgNodeIdle', base(31, prev: 0x42, flags: 4), {
        'mhIdle': handle(0),
        'mOverrideOptionTime': 1,
        'mOverrideOptionStyle': 1,
        'mTransitionTimeOverride': 0.25,
        'mTransitionStyleOverride': 4,
        'mIdleSlot': 1,
      }),
      {
        r'$type': 'DlgNodeExchange',
        'mPriority': 9900.0,
        'mhChore': handle(0x9a),
        'Baseclass_DlgNode': base(32, prev: 0x50, flags: 4),
        'mEntries': <J>[],
      },
      {
        r'$type': 'DlgNodeExchange',
        'mPriority': 9900.0,
        'mhChore': handle(0x9b),
        'Baseclass_DlgNode': base(33, prev: 0x51, flags: 4),
        'mEntries': <J>[],
      },
      node('DlgNodeMarker', base(34, prev: 0x60, flags: 4)),
      node('DlgNodeMarker', base(35, prev: 0x61, flags: 4)),
      node('DlgNodeMarker', base(36, prev: 0x70, flags: 4)),
      // S2's two node classes (formats/s2/dialog.md).
      node('DlgNodeCancelChoices', base(37, next: 38), {'mCancelGroup': 1}),
      node('DlgNodeStoryBoard', base(38, prev: 37, cc: 1), {
        'mStoryBoardImage': sym(0xcf82326b32810097),
      }),
    ],
  );
}
