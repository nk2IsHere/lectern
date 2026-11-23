// Snapshot codecs for the dialog executor (see formats/port/snapshot.md):
// the manager, contexts, instances, node instances and what they hold;
// dialogs by name.
import 'package:prismarine_snap/prismarine_snap.dart';

import '../model/flow.dart';
import 'instance.dart';
import 'manager.dart';
import 'node_instances.dart';
import 'snap_refs.dart';

export 'snap_refs.dart' show FlowDocLookup;

/// Adds the dialog executor's codecs to [reg].
void registerFlowSnap(SnapRegistry reg) {
  registerNodeInstanceSnap(reg);
  reg
    ..codec<FlowDoc>(
      'flow.Doc',
      writeNew: (w, o) => w.str(o.dlog),
      make: (r) {
        final name = r.str();
        final lookup = r.env[FlowDocLookup]! as FlowDocLookup;
        return lookup(name) ?? (throw SnapError('no dialog $name'));
      },
    )
    ..codec<DlgManager>(
      'flow.Manager',
      write: (w, o) => o.snapWrite(w),
      read: (r, o) => o.snapRead(r),
    )
    ..codec<DlgContext>(
      'flow.Context',
      writeNew: (w, o) {
        w.int_(o.id);
        w.int_(o.mode);
      },
      make: (r) => DlgContext(flowManager(r), r.int_(), mode: r.int_()),
      write: (w, o) => o.snapWrite(w),
      read: (r, o) => o.snapRead(r),
    )
    ..codec<DlgInstance>(
      'flow.Instance',
      writeNew: (w, o) {
        w.ref(o.ctx);
        w.boolean(o.nested);
      },
      make: (r) =>
          DlgInstance.snapNew(r.ref<DlgContext>(), nested: r.boolean()),
      write: (w, o) => o.snapWrite(w),
      read: (r, o) => o.snapRead(r),
    );
}
