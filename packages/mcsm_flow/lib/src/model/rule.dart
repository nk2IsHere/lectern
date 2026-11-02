// Rules: Logic nodes, visibility rules, rule conditions
// (docs/formats/port/flow.md).

import 'ids.dart';
import 'props.dart';

/// `Rule`: conditions, the actions they gate, and the else actions.
final class FlowRule {
  const FlowRule({
    required this.name,
    required this.runtimePropName,
    required this.flags,
    required this.conditions,
    required this.actions,
    required this.elseActions,
    required this.agentCategory,
  });

  final String name, runtimePropName, agentCategory;
  final int flags;
  final LogicGroup conditions, actions, elseActions;

  factory FlowRule.fromJson(Object? j) {
    final m = j as Map<String, Object?>;
    return FlowRule(
      name: m['name'] as String,
      runtimePropName: m['runtimePropName'] as String,
      flags: m['flags'] as int,
      conditions: LogicGroup.fromJson(m['conditions']),
      actions: LogicGroup.fromJson(m['actions']),
      elseActions: LogicGroup.fromJson(m['else']),
      agentCategory: m['agentCategory'] as String,
    );
  }

  /// From the typed mirror's `Rule` (as the dlog converter reads it,
  /// mcsm_convert dlog_flow.dart): e.g. a chore resource's `Chore Resource-
  /// Enabled Rule` or a ChoreAgent's `mAgentEnabledRule`. Symbols keep their
  /// mirror name when it has one.
  factory FlowRule.fromMirror(Map<String, Object?> m) {
    _expect(m, 'Rule');
    return FlowRule(
      name: m['mName'] as String,
      runtimePropName: m['mRuntimePropName'] as String,
      flags: m['mFlags'] as int,
      conditions: LogicGroup.fromMirror(m['mConditions']),
      actions: LogicGroup.fromMirror(m['mActions']),
      elseActions: LogicGroup.fromMirror(m['mElse']),
      agentCategory: m['mAgentCategory'] as String,
    );
  }

  Map<String, Object?> toJson() => {
    'name': name,
    'runtimePropName': runtimePropName,
    'flags': flags,
    'conditions': conditions.toJson(),
    'actions': actions.toJson(),
    'else': elseActions.toJson(),
    'agentCategory': agentCategory,
  };
}

/// `LogicGroup`: items by agent (map order kept) and nested groups.
final class LogicGroup {
  const LogicGroup({
    required this.operator,
    required this.items,
    required this.groups,
    required this.groupOperator,
    required this.type,
    required this.name,
  });

  final int operator, groupOperator, type;
  final String name;
  final List<LogicItem> items;
  final List<LogicGroup> groups;

  factory LogicGroup.fromJson(Object? j) {
    final m = j as Map<String, Object?>;
    return LogicGroup(
      operator: m['operator'] as int,
      items: [for (final i in m['items'] as List) LogicItem.fromJson(i)],
      groups: [for (final g in m['groups'] as List) LogicGroup.fromJson(g)],
      groupOperator: m['groupOperator'] as int,
      type: m['type'] as int,
      name: m['name'] as String,
    );
  }

  /// From the typed mirror's `LogicGroup`.
  factory LogicGroup.fromMirror(Object? j) {
    final m = _expect(j, 'LogicGroup');
    return LogicGroup(
      operator: m['mOperator'] as int,
      items: [
        for (final p in _pairs(m['mItems']))
          LogicItem.fromMirror(p[0] as String, p[1]),
      ],
      groups: [
        for (final g in m['mLogicGroups'] as List) LogicGroup.fromMirror(g),
      ],
      groupOperator: m['mGroupOperator'] as int,
      type: m['mType'] as int,
      name: m['mName'] as String,
    );
  }

  Map<String, Object?> toJson() => {
    'operator': operator,
    'items': [for (final i in items) i.toJson()],
    'groups': [for (final g in groups) g.toJson()],
    'groupOperator': groupOperator,
    'type': type,
    'name': name,
  };
}

/// `LogicGroup::LogicItem`: an agent's keys with their per-key negate,
/// comparison and action codes (each map in file order).
final class LogicItem {
  const LogicItem({
    required this.agent,
    required this.name,
    required this.props,
    required this.negate,
    required this.comparison,
    required this.action,
  });

  /// The `mItems` map key.
  final String agent;

  /// `mName`.
  final String name;
  final FlowPropertySet props;
  final List<(FlowSym, bool)> negate;
  final List<(FlowSym, int)> comparison, action;

  factory LogicItem.fromJson(Object? j) {
    final m = j as Map<String, Object?>;
    List<(FlowSym, T)> pairs<T>(String k) => [
      for (final p in m[k] as List)
        (FlowSym.fromJson((p as List)[0]), p[1] as T),
    ];
    return LogicItem(
      agent: m['agent'] as String,
      name: m['name'] as String,
      props: FlowPropertySet.fromJson(m['props']),
      negate: pairs<bool>('negate'),
      comparison: pairs<int>('comparison'),
      action: pairs<int>('action'),
    );
  }

  /// From the typed mirror's `LogicGroup::LogicItem` under `mItems` key
  /// [agent].
  factory LogicItem.fromMirror(String agent, Object? j) {
    final m = _expect(j, 'LogicGroup::LogicItem');
    List<(FlowSym, T)> pairs<T>(String k) => [
      for (final p in _pairs(m[k])) (FlowSym.fromJson(p[0]), p[1] as T),
    ];
    final ps = _expect(m['Baseclass_PropertySet'], 'PropertySet');
    return LogicItem(
      agent: agent,
      name: m['mName'] as String,
      props: FlowPropertySet(
        version: ps['version'] as int,
        flags: ps['flags'] as int,
        parents: [
          for (final p in ps['parents'] as List? ?? const [])
            FlowHandle.fromJson(p),
        ],
        props: [
          for (final p in (ps['props'] as List? ?? const []).cast<Map>())
            FlowProp(
              FlowSym.fromJson(p['key']),
              p['type'] as String,
              p['value'],
            ),
        ],
        embedded: ps['embedded'],
      ),
      negate: pairs<bool>('mKeyNegateList'),
      comparison: pairs<int>('mKeyComparisonList'),
      action: pairs<int>('mKeyActionList'),
    );
  }

  Map<String, Object?> toJson() {
    List<Object?> pairs<T>(List<(FlowSym, T)> l) => [
      for (final (k, v) in l) [k.toJson(), v],
    ];
    return {
      'agent': agent,
      'name': name,
      'props': props.toJson(),
      'negate': pairs(negate),
      'comparison': pairs(comparison),
      'action': pairs(action),
    };
  }
}

Map<String, Object?> _expect(Object? v, String type) {
  if (v is! Map<String, Object?> || v[r'$type'] != type) {
    throw FormatException('expected a mirror $type', v);
  }
  return v;
}

/// A mirror map's `[key, value]` pairs (`{"$map": [...]}`).
List<List<Object?>> _pairs(Object? v) => [
  for (final p in ((v as Map)[r'$map'] as List)) (p as List).cast<Object?>(),
];
