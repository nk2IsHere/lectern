// Snapshot codecs for a Lua state (spec 2026-10-29-state-snapshots): tables,
// closures, natives, threads, userdata, upvalues, prototypes (by their chunk,
// loaded again) and the VM's own state. Every object keeps its id (table
// order hashes by it).
//
// A Lua state's boot objects — everything made while its owner built it:
// the libraries, the engine's natives and their tables — are named by their
// creation order and taken from the fresh state the reader built the same
// way; the rest are made new.
import 'dart:typed_data';

import 'package:mcsm_snap/mcsm_snap.dart';

import 'lib/base.dart' show luaSharedNatives;
import 'lib/io.dart' show luaIsIoHandle;
import 'lib/math.dart' show luaStockRandSeed;
import 'proto.dart';
import 'rng.dart';
import 'state.dart';
import 'table.dart';
import 'value.dart';

/// The Lua state a snapshot covers and its boot objects (creation order),
/// shared by the codecs through [SnapWriter.env] / [SnapReader.env].
class LuaSnapEnv {
  LuaSnapEnv(this.vm, this.boot);
  final LuaVm vm;
  final List<LuaObject> boot;
  late final Map<LuaObject, int> _index = () {
    final m = Map<LuaObject, int>.identity();
    for (var i = 0; i < boot.length; i++) {
      m[boot[i]] = i;
    }
    return m;
  }();
  late final Map<LuaNative, String> _shared = {
    for (final e in luaSharedNatives.entries) e.value: e.key,
  };

  int indexOf(LuaObject o) => _index[o] ?? -1;
}

LuaSnapEnv _envW(SnapWriter w) => w.env[LuaSnapEnv]! as LuaSnapEnv;
LuaSnapEnv _envR(SnapReader r) => r.env[LuaSnapEnv]! as LuaSnapEnv;

// The head of every Lua object: its id and its boot index (−1: made new).
int _head(SnapWriter w, LuaObject o) {
  w.uint(o.id);
  final b = _envW(w).indexOf(o);
  w.int_(b);
  return b;
}

T? _boot<T extends LuaObject>(SnapReader r, int b, String what) {
  if (b < 0) return null;
  final boot = _envR(r).boot;
  if (b >= boot.length) {
    throw SnapError('$what: boot object $b of ${boot.length}');
  }
  final o = boot[b];
  if (o is! T) {
    throw SnapError('$what: boot object $b is a ${o.runtimeType}');
  }
  return o;
}

/// Runs [build] (which makes a Lua state) and returns its result with the
/// Lua objects it made, in creation order: the state's boot objects. The
/// process-wide natives are made first, so they're never among them.
(T, List<LuaObject>) luaWithBoot<T>(T Function() build) {
  luaSharedNatives;
  final boot = <LuaObject>[];
  final outer = luaCollect;
  luaCollect = boot;
  try {
    return (build(), boot);
  } finally {
    luaCollect = outer;
  }
}

/// FNV-1a over [b] (a chunk's identity check).
int luaChunkHash(Uint8List b) {
  var h = 0xcbf29ce484222325;
  for (final x in b) {
    h = (h ^ x) * 0x100000001b3;
  }
  return h;
}

/// The Lua runtime's process-wide counters a snapshot carries: the next
/// object id and the stock `math.random` seed.
(int, int) luaSnapCounters() => (luaNextId, luaStockRandSeed);

void luaRestoreCounters((int, int) c) {
  luaNextId = c.$1;
  luaStockRandSeed = c.$2;
}

/// Adds the Lua codecs to [reg].
void registerLuaSnap(SnapRegistry reg) {
  reg
    ..codec<LuaTable>(
      'lua.Table',
      writeNew: (w, o) => _head(w, o),
      make: (r) {
        final id = r.uint();
        final t = _boot<LuaTable>(r, r.int_(), 'table') ?? LuaTable();
        return t..id = id;
      },
      write: (w, o) => o.snapWrite(w),
      read: (r, o) => o.snapRead(r),
    )
    ..codec<LuaClosure>(
      'lua.Closure',
      writeNew: (w, o) {
        // Closures are always made new (none is an engine root).
        w.uint(o.id);
        w.ref(o.p);
        w.list(o.upvals, w.ref);
      },
      make: (r) {
        final id = r.uint();
        final p = r.ref<LuaProto>();
        final ups = r.list<UpVal>(r.ref<UpVal>);
        return LuaClosure(p, ups)..id = id;
      },
    )
    ..codec<LuaNative>(
      'lua.Native',
      writeNew: (w, o) {
        final b = _head(w, o);
        if (b >= 0) return;
        final shared = _envW(w)._shared[o];
        if (shared != null) {
          w.byte(1);
          w.str(shared);
          return;
        }
        if (snapFnRecipe(o.fn) == null) {
          throw SnapError(
            'a native that is neither a boot object nor has a recipe: '
            '${o.name}',
          );
        }
        w.byte(2);
        w.value(o.fn);
        w.strOrNull(o.name);
      },
      make: (r) {
        final id = r.uint();
        final b = r.int_();
        final boot = _boot<LuaNative>(r, b, 'native');
        if (boot != null) return boot..id = id;
        if (r.byte() == 1) {
          final name = r.str();
          final n = luaSharedNatives[name];
          if (n == null) throw SnapError('no shared native $name');
          return n..id = id;
        }
        final fn = r.ref<LuaCFunction>();
        return LuaNative(fn, r.strOrNull())..id = id;
      },
    )
    ..codec<LuaThread>(
      'lua.Thread',
      writeNew: (w, o) => _head(w, o),
      make: (r) {
        final id = r.uint();
        final t =
            _boot<LuaThread>(r, r.int_(), 'thread') ??
            LuaThread.child(_envR(r).vm);
        return t..id = id;
      },
      write: (w, o) {
        w.values(o.stack);
        w.uint(o.stackSize);
        w.uint(o.stackLast);
        w.uint(o.top);
        w.list(o.cis, (CallInfo ci) {
          w.int_(ci.func);
          w.int_(ci.base);
          w.int_(ci.top);
          w.int_(ci.nresults);
          w.int_(ci.savedPc);
          w.int_(ci.callStatus);
          w.int_(ci.extra);
          w.int_(ci.oldErrFunc);
          w.ref(ci.cl);
        });
        w.uint(o.ciIndex);
        w.int_(o.status);
        w.int_(o.nny);
        w.int_(o.nCcalls);
        w.int_(o.errFunc);
        w.list(o.openUpvals, w.ref);
      },
      read: (r, o) {
        final stack = r.values();
        o.stack
          ..length = 0
          ..addAll(stack);
        o.stackSize = r.uint();
        o.stackLast = r.uint();
        o.top = r.uint();
        final cis = r.list<CallInfo>(
          () => CallInfo()
            ..func = r.int_()
            ..base = r.int_()
            ..top = r.int_()
            ..nresults = r.int_()
            ..savedPc = r.int_()
            ..callStatus = r.int_()
            ..extra = r.int_()
            ..oldErrFunc = r.int_()
            ..cl = r.ref<LuaClosure?>(),
        );
        o.cis
          ..clear()
          ..addAll(cis);
        o.ciIndex = r.uint();
        o.status = r.int_();
        o.nny = r.int_();
        o.nCcalls = r.int_();
        o.errFunc = r.int_();
        r.listInto(o.openUpvals, r.ref<UpVal>);
      },
    )
    ..codec<LuaUserdata>(
      'lua.Userdata',
      writeNew: (w, o) => _head(w, o),
      make: (r) {
        final id = r.uint();
        final u =
            _boot<LuaUserdata>(r, r.int_(), 'userdata') ?? LuaUserdata();
        return u..id = id;
      },
      write: (w, o) {
        // A boot io handle keeps the fresh state's payload.
        final keep =
            luaIsIoHandle(o.payload) && _envW(w).indexOf(o) >= 0;
        w.boolean(keep);
        if (!keep) w.value(o.payload);
        w.ref(o.metatable);
        w.value(o.userValue);
      },
      read: (r, o) {
        if (!r.boolean()) o.payload = r.value();
        o.metatable = r.ref<LuaTable?>();
        o.userValue = r.value();
      },
    )
    ..codec<UpVal>(
      'lua.UpVal',
      writeNew: (w, o) {
        w.ref(o.thread);
        w.uint(o.index);
      },
      make: (r) {
        final t = r.ref<LuaThread?>();
        final i = r.uint();
        return t == null ? UpVal.closed() : UpVal.open(t, i);
      },
      write: (w, o) {
        w.ref(o.thread);
        w.uint(o.index);
        w.value(o.value);
      },
      read: (r, o) {
        o.thread = r.ref<LuaThread?>();
        o.index = r.uint();
        o.value = r.value();
      },
    )
    ..codec<LuaProto>(
      'lua.Proto',
      writeNew: (w, o) {
        final c = o.chunk;
        if (c == null) throw SnapError('a prototype without its chunk');
        w.ref(c);
        w.uint(o.chunkIndex);
      },
      make: (r) {
        final c = r.ref<LuaChunk>();
        return c.protos[r.uint()];
      },
      write: (w, o) => w.value(o.cache),
      read: (r, o) => o.cache = r.value(),
    )
    ..codec<LuaChunk>(
      'lua.Chunk',
      writeNew: (w, o) {
        final host = _envW(w).vm.host;
        final fromHost = o.fromHost ??= () {
          final b = host.readResource(o.name);
          if (b == null || b.length != o.bytes.length) return false;
          for (var i = 0; i < b.length; i++) {
            if (b[i] != o.bytes[i]) return false;
          }
          return true;
        }();
        w.str(o.name);
        w.boolean(fromHost);
        if (fromHost) {
          w.uint(o.bytes.length);
          w.int_(luaChunkHash(o.bytes));
        } else {
          w.bytes(o.bytes);
        }
      },
      make: (r) {
        final vm = _envR(r).vm;
        final name = r.str();
        final Uint8List bytes;
        if (r.boolean()) {
          final n = r.uint(), h = r.int_();
          final b = vm.host.readResource(name);
          if (b == null || b.length != n || luaChunkHash(b) != h) {
            throw SnapError('chunk $name is not the one the snapshot ran');
          }
          bytes = b;
        } else {
          bytes = r.bytes();
        }
        final c = vm.load(bytes, name).p.chunk!;
        return c..fromHost = null;
      },
    )
    ..codec<LuaRng>(
      'lua.Rng',
      write: (w, o) {
        w.uint(o.x);
        w.uint(o.y);
        w.uint(o.z);
        w.uint(o.w);
      },
      read: (r, o) {
        o
          ..x = r.uint()
          ..y = r.uint()
          ..z = r.uint()
          ..w = r.uint();
      },
    )
    ..codec<LuaVm>(
      'lua.Vm',
      write: (w, o) {
        w.ref(o.registry);
        w.ref(o.globals);
        w.ref(o.mainThread);
        w.map(o.typeMetatables, w.str, w.ref);
        w.boolean(o.captureTracebacks);
      },
      read: (r, o) {
        void same(Object got, Object want, String what) {
          if (!identical(got, want)) throw SnapError('$what is not the boot one');
        }

        same(r.ref<LuaTable>(), o.registry, 'the registry');
        same(r.ref<LuaTable>(), o.globals, 'the globals');
        same(r.ref<LuaThread>(), o.mainThread, 'the main thread');
        r.mapInto(o.typeMetatables, r.str, r.ref<LuaTable>);
        o.captureTracebacks = r.boolean();
      },
    );
}
