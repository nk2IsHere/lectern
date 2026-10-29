// Snapshot codecs for the runtime (spec 2026-10-29-state-snapshots): the
// property store and its sets (a set the fresh store already holds under
// its key is reused, as other fresh objects may hold it), values, key
// clocks, views, chore handles, and the runtime's own closures.
import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:mcsm_snap/mcsm_snap.dart';

import 'chore_handle.dart';
import 'property_store.dart';
import 'property_view.dart';
import 'runtime.dart';

Runtime _rt(SnapReader r) => r.env[Runtime]! as Runtime;

/// Adds the runtime codecs (and the chore engine's) to [reg].
void registerRuntimeSnap(SnapRegistry reg) {
  registerChoreSnap(reg);
  reg
    ..codec<PropSet>(
      'rt.PropSet',
      writeNew: (w, o) {
        w
          ..str(o.name)
          ..int_(o.id)
          ..strOrNull(o.storeKey);
      },
      make: (r) => _rt(r).props.snapSet(r.str(), r.int_(), r.strOrNull()),
      write: (w, o) => o.snapWrite(w),
      read: (r, o) => o.snapRead(r),
    )
    ..codec<PropValue>(
      'rt.PropValue',
      writeNew: (w, o) {
        w.str(o.type);
        w.value(o.value);
      },
      make: (r) => PropValue(r.str(), r.value()),
    )
    ..codec<KeyClock>(
      'rt.KeyClock',
      make: (r) => _rt(r).props.snapKeyClock(),
      writeNew: (w, o) {},
      write: (w, o) => w.int_(o.count),
      read: (r, o) => o.count = r.int_(),
    )
    ..codec<PropertyView>(
      'rt.PropertyView',
      writeNew: (w, o) {
        w
          ..str(o.agent)
          ..ref(o.set)
          ..ref(o.transient);
      },
      make: (r) =>
          _rt(r).snapView(r.str(), r.ref<PropSet>(), r.ref<PropSet?>()),
      write: (w, o) => o.snapWrite(w),
      read: (r, o) => o.snapRead(r),
    )
    ..codec<ChoreHandle>(
      'rt.ChoreHandle',
      writeNew: (w, o) {
        w
          ..str(o.file)
          ..ref(o.controller)
          ..boolean(o.loop);
      },
      make: (r) => ChoreHandle.snapNew(
        r.str(),
        r.ref<Controller>(),
        loop: r.boolean(),
        scheduler: _rt(r).scheduler,
      ),
      write: (w, o) => o.snapWrite(w),
      read: (r, o) => o.snapRead(r),
    )
    ..codec<(int, int)>(
      'rt.IntPair',
      type: (0, 0).runtimeType,
      writeNew: (w, o) {
        w.int_(o.$1);
        w.int_(o.$2);
      },
      make: (r) => (r.int_(), r.int_()),
    )
    ..fn('rt.handleFinish', (a) => ChoreHandle.snapFinish(a[0]! as ChoreHandle))
    ..fn(
      'rt.choreEnded',
      (a) => (a[0]! as Runtime).choreEnded(
        a[1]! as ChoreHandle,
        a[2]! as String,
      ),
    )
    ..fn(
      'rt.handleGone',
      (a) => (a[0]! as Runtime).handleGone(a[1]! as ChoreHandle),
    );
}
