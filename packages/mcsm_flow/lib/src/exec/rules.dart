// Rules (Logic nodes, visibility rules, rule conditions, RuleExecute) as
// GameApp.exe runs them (see formats/telltale/dialog-runtime.md, "Rules").
import '../model/props.dart';
import '../model/rule.dart';
import 'host.dart';
import 'symbol.dart';
import 'values.dart';

/// Unsigned 64-bit order of Symbols (the exe's `Set<Symbol>` comparator).
int _unsigned(int a, int b) =>
    (a ^ 0x8000000000000000).compareTo(b ^ 0x8000000000000000);

/// `Rule::TestConditions` / `PerformActions` / `PerformElse` over [props].
class RuleEngine {
  RuleEngine(this.props, {void Function(String)? warn, this.nodeExecutions})
    : _warn = warn ?? ((_) {});

  final PropertyAccess props;
  final void Function(String) _warn;

  /// Minecraft2.exe's dialog-node items: an item whose name is a braced
  /// GUID needs no agent and reads its `Execution Count` as the dialog
  /// state's count of the node whose id is Symbol(name); any other key of it
  /// is missing (see formats/telltale/dialog-runtime.md, "Dialog-node
  /// items"). Null where the exe has none (GameApp.exe).
  final int Function(int nodeId)? nodeExecutions;

  static final _executionCount = symbolOf('Execution Count');

  /// The exe's GUID test: 38 characters, braces at the ends and dashes at 9,
  /// 14, 19 and 24.
  static bool _isNodeGuid(String s) =>
      s.length == 38 &&
      s.codeUnitAt(0) == 0x7b &&
      s.codeUnitAt(37) == 0x7d &&
      s.codeUnitAt(9) == 0x2d &&
      s.codeUnitAt(14) == 0x2d &&
      s.codeUnitAt(19) == 0x2d &&
      s.codeUnitAt(24) == 0x2d;

  /// Runtime-prop set names whose `"Inactive"` is true: set by an
  /// execute-once rule (flags 0x20) and shared by every rule of that name.
  final inactive = <String>{};

  bool _active(FlowRule r) =>
      r.flags & 0x40 != 0 || !inactive.contains(r.runtimePropName);

  /// `Rule::TestConditions`.
  bool test(FlowRule r) {
    if (!_active(r) || !props.hasGameLogic) return false;
    if (_deepEmpty(r.conditions)) return true;
    return _evalGroup(r.conditions);
  }

  /// `Rule::PerformActions`.
  bool perform(FlowRule r) => _perform(r, r.actions);

  /// `Rule::PerformElse`.
  bool performElse(FlowRule r) => _perform(r, r.elseActions);

  /// `RuleExecute`: test, then the actions or the else.
  bool execute(FlowRule r) => test(r) ? perform(r) : performElse(r);

  bool _perform(FlowRule r, LogicGroup g) {
    if (!_active(r)) return true;
    final ok = _performGroup(g);
    if (ok && r.flags & 0x20 != 0 && r.flags & 0x40 == 0) {
      inactive.add(r.runtimePropName);
    }
    return ok;
  }

  static bool _deepEmpty(LogicGroup g) =>
      g.items.isEmpty && g.groups.every(_deepEmpty);

  /// A group: items only when there are any, else the nested groups; 1 AND
  /// and 2 OR exit early, other operators give the last result.
  bool _evalGroup(LogicGroup g) {
    var result = false;
    if (g.items.isNotEmpty) {
      for (final i in g.items) {
        result = _evalItem(i, g.operator);
        if (result && g.operator == 2) return true;
        if (!result && g.operator == 1) return false;
      }
      return result;
    }
    for (final sub in g.groups) {
      result = _evalGroup(sub);
      if (result && g.groupOperator == 2) return true;
      if (!result && g.groupOperator == 1) return false;
    }
    return result;
  }

  /// The item's agent: `"Game Logic"` (exact) is the game-logic set (null);
  /// else the agent named `mName`, if it exists.
  (bool, String?) _agent(LogicItem i) => i.name == 'Game Logic'
      ? (props.hasGameLogic, null)
      : (props.hasAgent(i.name), i.name);

  List<FlowProp> _keys(LogicItem i) =>
      [...i.props.props]..sort((a, b) => _unsigned(a.key.crc, b.key.crc));

  static T _code<T>(List<(dynamic, T)> l, int crc, T fallback) {
    for (final (k, v) in l) {
      if (k.crc == crc) return v;
    }
    return fallback;
  }

  /// An item: its own keys in ascending CRC, combined by the group
  /// operator; a key missing on the agent fails the item at once.
  bool _evalItem(LogicItem i, int op) {
    final counts = nodeExecutions;
    final node = counts != null && _isNodeGuid(i.name);
    final (exists, agent) = node ? (true, null) : _agent(i);
    var result = false;
    for (final k in _keys(i)) {
      if (!exists) continue;
      final a = node
          ? (k.key.crc == _executionCount
                ? FlowProp(k.key, 'int32', counts(symbolOf(i.name)))
                : null)
          : props.get(agent, k.key.crc);
      if (a == null) return false;
      final r = _compare(i, k, a);
      result = r;
      if (r && op == 2) return true;
      if (!r && op == 1) return false;
    }
    return result;
  }

  bool _compare(LogicItem i, FlowProp item, FlowProp agent) {
    final crc = item.key.crc;
    final negate = _code(i.negate, crc, false);
    final code = _code(i.comparison, crc, 0);
    final v = reinterpret(item.type, agent.type, item.value);
    if (v == null && item.value != null && item.type != agent.type) {
      _warn(
        'rule: ${i.name}.${item.key} is ${item.type}, the agent has ${agent.type}',
      );
      return false;
    }
    if (code == 0) {
      final eq = typedEquals(agent.type, agent.value, v);
      return negate ? !eq : eq;
    }
    if (code < 1 || code > 4) return false;
    final c = negate ? const {1: 4, 2: 3, 3: 2, 4: 1}[code]! : code;
    final cmp = typedCompare(agent.type, agent.value, v);
    if (cmp == null) {
      if (!isNumericType(agent.type)) {
        _warn('rule: no comparison for ${agent.type} (${i.name}.${item.key})');
      }
      return false;
    }
    return switch (c) {
      1 => cmp < 0,
      2 => cmp > 0,
      3 => cmp <= 0,
      _ => cmp >= 0,
    };
  }

  /// Perform: every item (or, without items, every nested group), ANDed.
  bool _performGroup(LogicGroup g) {
    var ok = true;
    if (g.items.isNotEmpty) {
      for (final i in g.items) {
        if (!_performItem(i)) ok = false;
      }
    } else {
      for (final sub in g.groups) {
        if (!_performGroup(sub)) ok = false;
      }
    }
    return ok;
  }

  /// Per own key, the new value (0 set, 1 add, 2 subtract) in the
  /// item's type, written to the agent's own set unless equal.
  bool _performItem(LogicItem i) {
    final (exists, agent) = _agent(i);
    var ok = true;
    for (final k in _keys(i)) {
      if (!exists) {
        ok = false;
        continue;
      }
      final a = props.get(agent, k.key.crc);
      if (a == null) {
        ok = false;
        continue;
      }
      final action = _code(i.action, k.key.crc, 0);
      final Object? next;
      switch (action) {
        case 0:
          final v = k.value;
          next = k.type == 'float' && v is num ? f32(v.toDouble()) : v;
        case 1 || 2:
          next = typedArith(
            k.type,
            reinterpret(a.type, k.type, a.value),
            k.value,
            subtract: action == 2,
          );
          if (next == null) {
            _warn('rule: no arithmetic for ${k.type} (${i.name}.${k.key})');
            ok = false;
            continue;
          }
        default:
          _warn('rule: action $action on ${i.name}.${k.key} (no source)');
          ok = false;
          continue;
      }
      if (a.type == k.type && typedEquals(k.type, a.value, next)) continue;
      props.set(agent, FlowProp(k.key, k.type, next));
    }
    return ok;
  }
}
