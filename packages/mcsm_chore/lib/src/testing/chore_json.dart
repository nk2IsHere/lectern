/// Builders for slice chore JSON (the SP2a typed mirror), for tests.
library;

import '../model/symbol.dart';

Map<String, Object?> sym(String hex, [String? name]) => {
  r'$sym': hex,
  'name': ?name,
};

Map<String, Object?> sample(double t, Object? v, [int tangent = 2]) => {
  'mTime': t,
  'mbInterpolateToNextKey': true,
  'mTangentMode': tangent,
  'mValue': v,
};

/// A KeyframedValue<[type]> named [name] with [samples].
/// The `mFlags` the converter sees for a control value named [name]: the top
/// byte is the value kind (REPORT-mouth-mixing.md §6) — Time 1, contribution
/// 2, additive 6, a blocking `absoluteNode` 4 (mover), anything else 5
/// (property).
int defaultValueFlags(String name) => switch (name.toLowerCase()) {
  'time' => 0x1100000,
  'contribution' => 0x2100000,
  'additive' => 0x6100000,
  'absolutenode' => 0x4080000,
  _ => 0x5080000,
};

Map<String, Object?> kv(
  String type,
  String name,
  List<Map<String, Object?>> samples, {
  int? flags,
}) => {
  r'$type': 'KeyframedValue<$type>',
  'Baseclass_AnimatedValueInterface<T>': {
    r'$type': 'AnimatedValueInterface<$type>',
    'Baseclass_AnimationValueInterfaceBase': {
      r'$type': 'AnimationValueInterfaceBase',
      // As the slice JSON: the Symbol, plus the name when it is known.
      'mName': RegExp(r'^[0-9a-f]{16}$').hasMatch(name)
          ? sym(name)
          : sym(symbolOf(name), name),
      'mFlags': flags ?? defaultValueFlags(name),
    },
  },
  'mSamples': samples,
};

/// A `SkeletonPoseValue` (kind 8, as every S1 chore's: flags 0x8000200,
/// named `SkeletonPose`) on [bones] (names; hashed to Symbols) with
/// [samples]: (time, per-bone (rot xyzw, trans xyz), per-bone tangent).
/// `mRecipTimeToNextSample` is filled as 0x83c280 computes it.
Map<String, Object?> skeletonPose(
  List<String> bones,
  List<(double, List<(List<double>, List<double>)>, List<int>)> samples, {
  int flags = 0x8000200,
  int boneFlags = 0x200,
}) => {
  r'$type': 'SkeletonPoseValue',
  'Baseclass_AnimationValueInterfaceBase': {
    r'$type': 'AnimationValueInterfaceBase',
    'mName': sym(symbolOf('SkeletonPose'), 'SkeletonPose'),
    'mFlags': flags,
  },
  'mBones': [
    for (final b in bones)
      {
        r'$type': 'SkeletonPoseValue::BoneEntry',
        'mName': sym(symbolOf(b)),
        'mFlags': boneFlags,
      },
  ],
  'mSamples': [
    for (final (i, (t, values, tangents)) in samples.indexed)
      {
        r'$type': 'SkeletonPoseValue::Sample',
        'mTime': t,
        'mRecipTimeToNextSample': i + 1 < samples.length
            ? (samples[i + 1].$1 - t > 1e-4 ? 1 / (samples[i + 1].$1 - t) : 0.0)
            : 1.0,
        'mValues': [
          for (final (q, tr) in values)
            {r'$type': 'Transform', 'mRot': q, 'mTrans': tr},
        ],
        'mTangents': tangents,
      },
  ],
};

/// A `CompressedPathBlockingValue` (a chore editor walk path: kind 4,
/// flags 0x4080100, named `pathDistanceNode`) for [agent] along [samples]
/// (time, rot xyzw, trans xyz, tangent), with info [keys] (time, focus
/// agent or null, damping, tangent).
Map<String, Object?> pathBlocking(
  String agent,
  List<(double, List<double>, List<double>, int)> samples, {
  List<(double, String?, double, int)> keys = const [(-1, null, 12.5, 1)],
  int flags = 0x4080100,
}) {
  Map<String, Object?> info(String? focus, double damping) => {
    r'$type': 'CompressedPathBlockingValue::CompressedPathInfoKey',
    'mFocusAgentName': focus == null
        ? sym('0000000000000000')
        : sym(symbolOf(focus), focus),
    'mFocusAgentBoneName': sym('0000000000000000'),
    'mFocusAgentOffset': [0.0, 0.0, 0.0],
    'mfDampingFactor': damping,
  };
  final transform = kv('Transform', 'pathDistanceNode', [
    for (final (t, q, tr, tangent) in samples)
      sample(t, {r'$type': 'Transform', 'mRot': q, 'mTrans': tr}, tangent),
  ], flags: flags);
  return {
    r'$type': 'CompressedPathBlockingValue',
    'Baseclass_KeyframedValue<Transform>': transform,
    'mCompressedPathInfoKeys': {
      r'$type':
          'KeyframedValue<CompressedPathBlockingValue::CompressedPathInfoKey>',
      'mMinVal': info(null, 12.5),
      'mMaxVal': info(null, 12.5),
      'mSamples': [
        for (final (t, focus, damping, tangent) in keys)
          sample(t, info(focus, damping), tangent),
      ],
    },
    'mAgentName': sym(symbolOf(agent), agent),
  };
}

Map<String, Object?> control(List<Map<String, Object?>> values) => {
  r'$type': 'Animation',
  r'$extra': {
    'values': values,
    'valueNames': [
      for (final v in values)
        ((v['Baseclass_AnimationValueInterfaceBase'] ??
                ((v['Baseclass_AnimatedValueInterface<T>'] ??
                        (v['Baseclass_KeyframedValue<Transform>']
                            as Map)['Baseclass_AnimatedValueInterface<T>'])
                    as Map)['Baseclass_AnimationValueInterfaceBase'])
            as Map)['mName'],
    ],
  },
};

Map<String, Object?> resource({
  String resName = '1111111111111111',
  String? file,
  String? typeCrc,
  double resLength = 1,
  int priority = 100,
  int flags = 0,
  bool enabled = true,
  bool agentResource = false,
  bool embedded = false,
  Map<String, Object?>? embeddedChore,
  List<Map<String, Object?>> values = const [],
  List<(String, double)> groups = const [],
  List<Map<String, Object?>> props = const [],
  List<(double, double)> blocks = const [],
}) => {
  r'$type': 'ChoreResource',
  'mResName': sym(resName, file),
  'mResLength': resLength,
  'mPriority': priority,
  'mFlags': flags,
  'mhObject': {
    r'$handle': agentResource ? '0000000000000000' : resName,
    'file': ?file,
    'typeCrc': ?typeCrc,
  },
  'mControlAnimation': control(values),
  'mBlocks': [
    for (final (a, b) in blocks)
      {
        r'$type': 'ChoreResource::Block',
        'mStartTime': a,
        'mEndTime': b,
        'mbLoopingBlock': false,
        'mScale': 1.0,
      },
  ],
  'mbNoPose': false,
  'mbEmbedded': embedded,
  'mbEnabled': enabled,
  'mbIsAgentResource': agentResource,
  'mResourceProperties': {
    r'$type': 'PropertySet',
    'parents': [],
    'props': props,
  },
  'mResourceGroupInclude': {
    r'$map': [
      for (final (g, w) in groups) [g, w],
    ],
  },
  if (embeddedChore != null)
    r'$extra': {'embeddedType': 'Chore', 'embedded': embeddedChore},
};

Map<String, Object?> chore(
  String name,
  double length,
  List<Map<String, Object?>> resources,
  List<(String, List<int>)> agents, {
  int flags = 4,
  Map<String, Map<String, Object?>> attachments = const {},
  Map<String, int> agentFlags = const {},
  Map<String, Map<String, Object?>> agentRules = const {},
}) => {
  r'$type': 'Chore',
  'mName': name,
  'mFlags': flags,
  'mLength': length,
  'mNumResources': resources.length,
  'mNumAgents': agents.length,
  r'$extra': {
    'resources': resources,
    'agents': [
      for (final (n, rs) in agents)
        {
          r'$type': 'ChoreAgent',
          'mAgentName': n,
          'mFlags': agentFlags[n] ?? 0,
          'mResources': rs,
          'mAttachment': ?attachments[n],
          'mAgentEnabledRule': ?agentRules[n],
        },
    ],
  },
};

/// A `LogicGroup` (`mType` [type]: 1 conditions, 2 actions) whose items
/// are [items]: (agent, key Symbol, type, value).
Map<String, Object?> logicGroup(
  List<(String, String, String, Object?)> items, {
  int type = 1,
}) => {
  r'$type': 'LogicGroup',
  'mOperator': 1,
  'mItems': {
    r'$map': [
      for (final (agent, key, t, v) in items)
        [
          agent,
          {
            r'$type': 'LogicGroup::LogicItem',
            'Baseclass_PropertySet': {
              r'$type': 'PropertySet',
              'version': 2,
              'flags': 0,
              'parents': [],
              'props': [
                {'type': t, 'key': sym(key), 'value': v},
              ],
            },
            'mName': agent,
            'mKeyNegateList': {
              r'$map': [
                [sym(key), false],
              ],
            },
            'mKeyComparisonList': {
              r'$map': [
                [sym(key), 0],
              ],
            },
            'mKeyActionList': {r'$map': []},
          },
        ],
    ],
  },
  'mLogicGroups': [],
  'mGroupOperator': 1,
  'mType': type,
  'mName': '0',
};

/// A `Rule` whose conditions are [conditions] (agent, key Symbol, type,
/// value), each compared for equality; no actions.
Map<String, Object?> rule([
  List<(String, String, String, Object?)> conditions = const [],
]) => {
  r'$type': 'Rule',
  'mName': '',
  'mRuntimePropName': '',
  'mFlags': 67,
  'mConditions': logicGroup(conditions),
  'mActions': logicGroup(const [], type: 2),
  'mElse': logicGroup(const [], type: 2),
  'mAgentCategory': '',
};

/// The `Chore Resource- Enabled Rule` resource property holding [r].
Map<String, Object?> enabledRuleProp(Map<String, Object?> r) => {
  'type': 'Rule',
  'key': sym(symbolOf('Chore Resource- Enabled Rule')),
  'value': r,
};

/// A `ChoreAgent::Attachment`.
Map<String, Object?> attachment({
  bool doAttach = true,
  String to = '',
  String node = '',
  List<double> pos = const [0, 0, 0],
  List<double> quat = const [0, 0, 0, 1],
  bool preserveWorldPos = true,
  bool leaveAttached = false,
}) => {
  r'$type': 'ChoreAgent::Attachment',
  'mbDoAttach': doAttach,
  'mAttachTo': to,
  'mAttachToNode': node,
  'mAttachPos': pos,
  'mAttachQuat': quat,
  'mbAttachPreserveWorldPos': preserveWorldPos,
  'mbLeaveAttachedWhenComplete': leaveAttached,
};

Map<String, Object?> file(Map<String, Object?> root) => {
  r'$file': {},
  'root': root,
};
