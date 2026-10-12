// Rules: Logic nodes, visibility rules, rule conditions (docs/formats/flow.md).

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
