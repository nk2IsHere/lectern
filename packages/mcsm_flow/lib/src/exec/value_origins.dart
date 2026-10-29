// Where a dialog's rule values come from (spec 2026-10-29-state-snapshots):
// a Logic node's or a rule condition's item writes its value object into a
// property set as it is, so a snapshot names such a value by its dialog and
// its place in the dialog's rule items, and its reader finds its own copy.
import '../model/conditions.dart';
import '../model/flow.dart';
import '../model/nodes.dart';
import '../model/rule.dart';
import 'manager.dart' show nodeChildren;

final _origins = Expando<(FlowDoc, int, List<Object>)>('flow value origin');
final _values = Expando<List<Object?>>('flow rule values');

/// The rule-item values of [doc] in order (nodes in dialog order, each
/// node's visibility rule, its Logic rule, its Wait conditions, then each
/// child's visibility rule and conditions; folders' children last), noting
/// the containers' origins ([flowValueOrigin]). Made once per dialog.
List<Object?> flowRuleValues(FlowDoc doc) => _values[doc] ??= () {
  final out = <Object?>[];
  void group(LogicGroup g) {
    for (final i in g.items) {
      for (final p in i.props.props) {
        final v = p.value;
        _note(doc, out.length, v, const []);
        out.add(v);
      }
    }
    g.groups.forEach(group);
  }

  void rule(FlowRule? r) {
    if (r == null) return;
    group(r.conditions);
    group(r.actions);
    group(r.elseActions);
  }

  void conditions(List<FlowCondition> cs) {
    for (final c in cs) {
      if (c is RuleCondition) rule(c.rule);
    }
  }

  void child(FlowChild c) {
    rule(c.visibility.rule);
    conditions(c.conditions);
  }

  for (final n in doc.nodes) {
    rule(n.visibility.rule);
    if (n is LogicNode) rule(n.rule);
    if (n is WaitNode) conditions(n.conditions);
    nodeChildren(n).forEach(child);
  }
  for (final f in doc.folders) {
    f.children.forEach(child);
  }
  return out;
}();

void _note(FlowDoc doc, int index, Object? v, List<Object> path) {
  if (v is Map) {
    _origins[v] = (doc, index, path);
    v.forEach((k, x) => _note(doc, index, x, [...path, k as Object]));
  } else if (v is List) {
    _origins[v] = (doc, index, path);
    for (var i = 0; i < v.length; i++) {
      _note(doc, index, v[i], [...path, i]);
    }
  }
}

/// The dialog, index and path (inside the value) a rule value's container
/// came from ([flowRuleValues] made for its dialog), or null.
(FlowDoc, int, List<Object>)? flowValueOrigin(Object value) => _origins[value];

/// The container [flowValueOrigin] names.
Object flowValueAt(FlowDoc doc, int index, List<Object?> path) {
  Object? v = flowRuleValues(doc)[index];
  for (final p in path) {
    v = v is List ? v[p! as int] : (v! as Map)[p];
  }
  return v ?? (throw StateError('no rule value ${doc.dlog}#$index$path'));
}
