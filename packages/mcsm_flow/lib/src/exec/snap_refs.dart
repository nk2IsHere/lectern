// The dialog model as snapshots name it (see formats/port/snapshot.md):
// a dialog by its dlog name, a node or child by its id in its dialog, one
// of a node's or child's property keys by its place there.
import 'package:prismarine_snap/prismarine_snap.dart';

import '../model/flow.dart';
import '../model/nodes.dart';
import '../model/props.dart';
import 'manager.dart' show DlgManager, nodeChildren;

/// Finds a dialog by its dlog name (the reader's library): put in a
/// snapshot reader's env under [FlowDocLookup].
typedef FlowDocLookup = FlowDoc? Function(String dlog);

final _children = Expando<Map<int, FlowChild>>('flow children by id');

/// [dlg]'s child (choice, case, element, folder child) with id [id].
FlowChild flowChild(FlowDoc dlg, int id) {
  final m = _children[dlg] ??= {
    for (final f in dlg.folders)
      for (final c in f.children) c.id: c,
    for (final n in dlg.nodes)
      for (final c in nodeChildren(n)) c.id: c,
  };
  final c = m[id];
  if (c == null) throw SnapError('${dlg.dlog} has no child $id');
  return c;
}

/// [dlg]'s node with id [id].
FlowNode flowNode(FlowDoc dlg, int id) =>
    dlg.node(id) ?? (throw SnapError('${dlg.dlog} has no node $id'));

/// The dialog manager a snapshot restores into (from the reader's env).
DlgManager flowManager(SnapReader r) => r.env[DlgManager]! as DlgManager;

/// Where a dialog's own property key sits: the object (a node when [node],
/// else a child) by id, its set (0 user, 1 production, 2 tool) and the key's
/// index in that set.
typedef FlowPropOrigin = ({bool node, int id, int set, int index});

final _propOrigins = Expando<Map<FlowProp, FlowPropOrigin>>(
  'flow props by identity',
);

List<FlowPropertySet?> _sets(FlowObjectProps p) => [
  p.user,
  p.production,
  p.tool,
];

/// [fp]'s place in [dlg] when it is one of the dialog's own keys (by
/// identity), else null. A choice's presentation set holds the dialog's
/// keys as they are, so a snapshot names them and the reader takes its
/// own dialog's objects: the restored graph shares them as the live one.
FlowPropOrigin? flowPropOrigin(FlowDoc dlg, FlowProp fp) {
  final m = _propOrigins[dlg] ??= () {
    final out = Map<FlowProp, FlowPropOrigin>.identity();
    void note(bool node, int id, FlowObjectProps p) {
      for (final (s, set) in _sets(p).indexed) {
        for (final (i, k) in (set?.props ?? const <FlowProp>[]).indexed) {
          out.putIfAbsent(k, () => (node: node, id: id, set: s, index: i));
        }
      }
    }

    for (final n in dlg.nodes) {
      note(true, n.id, n.props);
      for (final c in nodeChildren(n)) {
        note(false, c.id, c.props);
      }
    }
    for (final f in dlg.folders) {
      for (final c in f.children) {
        note(false, c.id, c.props);
      }
    }
    return out;
  }();
  return m[fp];
}

/// The key [flowPropOrigin] names in [dlg].
FlowProp flowPropAt(FlowDoc dlg, FlowPropOrigin o) {
  final p = o.node ? flowNode(dlg, o.id).props : flowChild(dlg, o.id).props;
  final set = _sets(p)[o.set];
  if (set == null || o.index >= set.props.length) {
    throw SnapError('${dlg.dlog} ${o.id} has no key ${o.set}/${o.index}');
  }
  return set.props[o.index];
}
