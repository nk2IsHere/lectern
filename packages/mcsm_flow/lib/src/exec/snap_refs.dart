// The dialog model as snapshots name it (spec 2026-10-29-state-snapshots):
// a dialog by its dlog name, a node or child by its id in its dialog.
import 'package:mcsm_snap/mcsm_snap.dart';

import '../model/flow.dart';
import '../model/nodes.dart';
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
