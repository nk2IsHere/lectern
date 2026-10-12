// Structural checks of a converted flow (docs/formats/flow.md).

import 'package:mcsm_flow/mcsm_flow.dart';

/// [doc]'s structural problems (signs of a conversion error), one line each:
/// - duplicate node ids;
/// - a link or chain head to no node;
/// - a prev that doesn't link back (its node's next, or its chain head's link).
List<String> validateFlow(FlowDoc doc) {
  final problems = <String>[];
  const label = _label;

  final ids = <int>{};
  for (final n in doc.nodes) {
    if (!ids.add(n.id)) problems.add('${label(n)}: duplicate id');
  }
  final heads = <int, FlowChild>{
    for (final f in doc.folders)
      for (final c in f.children) c.id: c,
    for (final n in doc.nodes)
      for (final c in _children(n)) c.id: c,
  };
  bool isNode(int id) => id == nullDlgObjId || doc.node(id) != null;

  for (final f in doc.folders) {
    for (final c in f.children) {
      if (!isNode(c.link.id)) {
        problems.add(
          'folder ${hex64(f.id)} child ${hex64(c.id)}: link → missing ${hex64(c.link.id)}',
        );
      }
    }
  }
  for (final n in doc.nodes) {
    if (!isNode(n.next.id)) {
      problems.add('${label(n)}: next → missing ${hex64(n.next.id)}');
    }
    final p = n.prev.id;
    if (p != nullDlgObjId) {
      final pn = doc.node(p);
      final ph = heads[p];
      if (pn != null) {
        if (pn.next.id != n.id) {
          problems.add('${label(n)}: prev ${hex64(p)} does not link back');
        }
      } else if (ph != null) {
        if (ph.link.id != n.id) {
          problems.add(
            '${label(n)}: prev chain head ${hex64(p)} does not link back',
          );
        }
      } else {
        problems.add('${label(n)}: prev → missing ${hex64(p)}');
      }
    }
    for (final c in _children(n)) {
      if (!isNode(c.link.id)) {
        problems.add(
          '${label(n)}: child ${hex64(c.id)} link → missing ${hex64(c.link.id)}',
        );
      }
    }
  }
  return problems;
}

/// Quirks of the source data that run as they are, one line each:
/// - a node child whose `mParent` is not its owner (nodes copied in Telltale's
///   tool keep the original's parent; the exe follows the stale link);
/// - a same-dialog Jump by name with no node of that name (the target was
///   deleted; the exe finds no target and continues after the Jump).
List<String> flowNotes(FlowDoc doc) {
  final notes = <String>[];
  for (final n in doc.nodes) {
    for (final c in _children(n)) {
      if (c.parent.id != n.id) {
        notes.add(
          '${_label(n)}: child ${hex64(c.id)} has parent ${hex64(c.parent.id)}',
        );
      }
    }
    if (n is JumpNode &&
        n.targetClass == 1 &&
        n.jumpToDlg.isNull &&
        n.jumpToName.crc != 0 &&
        doc.nodesNamed(n.jumpToName.crc).isEmpty) {
      notes.add(
        '${_label(n)}: jump by name to missing ${hex64(n.jumpToName.crc)} (${n.jumpToName})',
      );
    }
  }
  return notes;
}

String _label(FlowNode n) =>
    'node ${hex64(n.id)} (${n.kind.json}${n.name.crc == 0 ? '' : ' ${n.name}'})';

List<FlowChild> _children(FlowNode n) => switch (n) {
  ChoicesNode() => [...n.choices, ...n.preChoice, ...n.postChoice],
  ConditionalNode() => n.cases,
  SequenceNode() => n.elements,
  ParallelNode() => n.elements,
  _ => const [],
};
