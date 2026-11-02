// Visibility blocks and condition sets (docs/formats/port/flow.md).

import 'ids.dart';
import 'rule.dart';

/// `DlgVisibilityConditions`: the rule (present iff `flags & 1`), the Lua
/// condition text verbatim, `mbDiesOff` and the downstream conditions.
final class FlowVisibility {
  const FlowVisibility({
    this.diesOff = false,
    this.flags = 0,
    this.downstreamNodeTypeFlags = 0,
    this.downstreamMaxNodeEvals = -999,
    this.script = '',
    this.rule,
  });

  final bool diesOff;
  final int flags, downstreamNodeTypeFlags, downstreamMaxNodeEvals;
  final String script;
  final FlowRule? rule;

  static const always = FlowVisibility();

  factory FlowVisibility.fromJson(Object? j) {
    final m = j as Map<String, Object?>;
    final d = m['downstream'] as Map<String, Object?>;
    return FlowVisibility(
      diesOff: m['diesOff'] as bool,
      flags: m['flags'] as int,
      downstreamNodeTypeFlags: d['nodeTypeFlags'] as int,
      downstreamMaxNodeEvals: d['maxNodeEvals'] as int,
      script: m['script'] as String,
      rule: m['rule'] == null ? null : FlowRule.fromJson(m['rule']),
    );
  }

  Map<String, Object?> toJson() => {
    'diesOff': diesOff,
    'flags': flags,
    'downstream': {
      'nodeTypeFlags': downstreamNodeTypeFlags,
      'maxNodeEvals': downstreamMaxNodeEvals,
    },
    'script': script,
    if (rule != null) 'rule': rule!.toJson(),
  };
}

/// One condition of a `DlgConditionSet` (Choice children, Wait nodes).
sealed class FlowCondition {
  const FlowCondition(this.id);

  /// The condition's DlgObjID (the null id in every S1 dlog).
  final int id;

  factory FlowCondition.fromJson(Object? j) {
    final m = j as Map<String, Object?>;
    final id = idFromJson(m['id']);
    return switch (m['kind']) {
      'input' => InputCondition(id),
      'time' => TimeCondition(
        id,
        durationClass: m['durationClass'] as int,
        seconds: (m['seconds'] as num).toDouble(),
      ),
      'rule' => RuleCondition(id, rule: FlowRule.fromJson(m['rule'])),
      final k => throw FormatException('unknown condition kind $k'),
    };
  }

  Map<String, Object?> toJson();
}

/// `DlgConditionInput`: satisfied once the player picks it (`DlgSelectChoice`).
final class InputCondition extends FlowCondition {
  const InputCondition(super.id);

  @override
  Map<String, Object?> toJson() => {'kind': 'input', 'id': idToJson(id)};
}

/// `DlgConditionTime`: class 1 timed ([seconds]), class 2 indefinitely.
final class TimeCondition extends FlowCondition {
  const TimeCondition(
    super.id, {
    required this.durationClass,
    required this.seconds,
  });
  final int durationClass;
  final double seconds;

  @override
  Map<String, Object?> toJson() => {
    'kind': 'time',
    'id': idToJson(id),
    'durationClass': durationClass,
    'seconds': seconds,
  };
}

/// `DlgConditionRule`: satisfied while its rule's conditions test true.
final class RuleCondition extends FlowCondition {
  const RuleCondition(super.id, {required this.rule});
  final FlowRule rule;

  @override
  Map<String, Object?> toJson() => {
    'kind': 'rule',
    'id': idToJson(id),
    'rule': rule.toJson(),
  };
}
