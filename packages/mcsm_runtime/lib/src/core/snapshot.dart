// Snapshot codecs for the runtime (see formats/port/snapshot.md): the
// property store and its sets (a set the fresh store already holds under
// its key is reused, as other fresh objects may hold it), values, key
// clocks, views, chore handles, and the runtime's own closures.
import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:prismarine_snap/prismarine_snap.dart';

import '../props/property_store.dart';
import '../props/property_view.dart';
import 'chore_handle.dart';
import 'runtime.dart';

Runtime _rt(SnapReader r) => r.env[Runtime]! as Runtime;

/// The reader's sets by origin ([PropSet.snapOrigin]): put in a snapshot
/// reader's env under [PropSetOrigins].
typedef PropSetOrigins = PropSet? Function(List<String> origin);

/// Adds the runtime codecs (and the chore engine's) to [reg].
void registerRuntimeSnap(SnapRegistry reg) {
  registerChoreSnap(reg);
  reg
    ..codec<PropSet>(
      'rt.PropSet',
      writeNew: (w, o) {
        _writeSetName(w, o.name, o.storeKey);
        w.int_(o.id);
        // A set with an origin is the reader's own copy (its state follows
        // unless it is pristine).
        final origin = o.snapOrigin;
        w.boolean(origin != null);
        if (origin != null) w.strs(origin);
      },
      make: (r) {
        final (name, key) = _readSetName(r);
        final id = r.int_();
        if (r.boolean()) {
          final origin = r.strs();
          final find = r.env[PropSetOrigins] as PropSetOrigins?;
          final s = find?.call(origin);
          if (s == null) throw SnapError('no set from ${origin.join('/')}');
          return s..id = id;
        }
        return _rt(r).props.snapSet(name, id, key);
      },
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
      (a) =>
          (a[0]! as Runtime).choreEnded(a[1]! as ChoreHandle, a[2]! as String),
    )
    ..fn(
      'rt.handleGone',
      (a) => (a[0]! as Runtime).handleGone(a[1]! as ChoreHandle),
    );
}

// A set's name and store key, short: an agent's four sets share the
// qualified name after their prefix (one string in the stream), and the
// store key is mostly the name or `runtime:` + the name.
const _setPrefixes = [
  '',
  'agent-runtime:',
  'agent-scene:',
  'agent-transient:',
  'agent:',
];

void _writeSetName(SnapWriter w, String name, String? key) {
  var p = 0;
  for (var i = 1; i < _setPrefixes.length; i++) {
    if (name.startsWith(_setPrefixes[i])) {
      p = i;
      break;
    }
  }
  w
    ..uint(p)
    ..str(name.substring(_setPrefixes[p].length));
  if (key == null) {
    w.uint(0);
  } else if (key == name) {
    w.uint(1);
  } else if (key.length == name.length + 8 && key == 'runtime:$name') {
    w.uint(2);
  } else {
    w
      ..uint(3)
      ..str(key);
  }
}

(String, String?) _readSetName(SnapReader r) {
  final name = _setPrefixes[r.uint()] + r.str();
  final key = switch (r.uint()) {
    0 => null,
    1 => name,
    2 => 'runtime:$name',
    _ => r.str(),
  };
  return (name, key);
}
