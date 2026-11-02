// Property sets with parents, local overrides and deferred key callbacks
// (REPORT-engine Q1e, Q4; KeyInfo::SetValue 0x42d160, flush 0x42d460).
import 'dart:collection';
import 'dart:typed_data';

import 'package:mcsm_chore/mcsm_chore.dart'
    show SliceAgent, lowerName, manifestValueOrigin;
import 'package:mcsm_snap/mcsm_snap.dart';

import '../core/runtime.dart' show manifestAgentKeys;

/// A typed value: the type name and its typed-mirror JSON value.
final class PropValue {
  const PropValue(this.type, this.value);
  final String type;
  final Object? value;

  @override
  String toString() => '$type $value';
}

class _Record {
  final fns = <Object>[];
  bool dirty = false;
}

double _f32(double v) => (Float32List(1)..[0] = v)[0];

/// Equivalence (MetaOp 9) on typed-mirror JSON: floats as float32, maps and
/// lists deeply, Symbol names and handle files ignored.
bool propEquals(String type, Object? a, Object? b) {
  if (type == 'float' && a is num && b is num) {
    return _f32(a.toDouble()) == _f32(b.toDouble());
  }
  return _jsonEquals(a, b);
}

bool _jsonEquals(Object? a, Object? b) {
  if (a is Map && b is Map) {
    bool decorative(Map m, Object? k) =>
        (k == 'name' && m.containsKey(r'$sym')) ||
        (k == 'file' && m.containsKey(r'$handle'));
    final ka = a.keys.where((k) => !decorative(a, k)).toSet();
    final kb = b.keys.where((k) => !decorative(b, k)).toSet();
    if (ka.length != kb.length || !ka.containsAll(kb)) return false;
    return ka.every((k) => _jsonEquals(a[k], b[k]));
  }
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!_jsonEquals(a[i], b[i])) return false;
    }
    return true;
  }
  if (a is num && b is num) return a == b;
  return a == b;
}

/// The type a JSON value most likely has (keys whose type the data doesn't
/// carry).
String inferPropType(Object? v) => switch (v) {
  bool() => 'bool',
  int() => 'int32',
  double() => 'float',
  String() => 'String',
  {r'$sym': _} => 'Symbol',
  {r'$handle': _} => 'Handle<>',
  {r'$type': final String t} => t,
  List(length: 3) => 'Vector3',
  List(length: 4) => 'Color',
  List(length: 2) => 'Vector2',
  _ => 'unknown',
};

/// A PropertySet: own keys in insertion order, an ordered parent list, and
/// key-callback records.
class PropSet {
  PropSet._(this.store, this.name, [this.storeKey]) : id = ++store._ids {
    if (store._tracking) _noteAll();
  }

  /// Changed since [snapMarkPristine] (a snapshot writes a pristine set
  /// with an origin as a reference to the reader's own copy of it).
  bool snapDirty = true;

  /// Where a pristine set comes from (e.g. a user-store bundle's entry), as
  /// its owner names it; null: none.
  List<String>? snapOrigin;

  /// How many of [_children] the session's construction made (a snapshot's
  /// reader built the same ones: it writes only the later ones).
  int snapChildrenBase = 0;

  /// The manifest entry whose keys this set holds exactly as the runtime
  /// filled them ([manifestAgentKeys]); null once a key changes. A
  /// snapshot names the entry instead of writing the keys.
  SliceAgent? snapKeysFrom;

  /// This set is as its origin made it (set right after it was filled).
  void snapMarkPristine(List<String> origin) {
    snapOrigin = origin;
    snapDirty = false;
  }

  /// A set a snapshot's restore makes (id given; not tracked yet).
  PropSet._snap(this.store, this.name, this.id, this.storeKey);

  final PropertyStore store;
  final String name;

  /// This set's number in its store (replication names sets by it). A
  /// snapshot's restore gives it the snapshot's.
  int id;

  /// A snapshot of the set: flags, own keys in order, parents, write
  /// target, version, children, key-callback records, and its memo of the
  /// deep version. (Walk marks and replication state start fresh.)
  void snapWrite(SnapWriter w) {
    // A pristine set with an origin: the reader keeps its own copy's keys,
    // parents and records (the version and memo only).
    final pristine = !snapDirty && snapOrigin != null;
    w.boolean(pristine);
    if (pristine) {
      w
        ..int_(version)
        ..boolean(_deepClean)
        ..int_(_deepAt)
        ..int_(_deepMemo);
      return;
    }
    w.int_(_flags);
    // Named by its entry only when every container value is that entry's
    // own (a copied scene's entry can share one with another's: written,
    // it stays one object on both sides).
    final from = snapKeysFrom;
    final named = from != null && _keysOwnedBy(from);
    w
      ..ref(from)
      ..boolean(named);
    if (!named) w.map(_keys, w.int_, w.ref);
    w.list(parents, w.ref);
    w.ref(_writeTarget);
    w.int_(version);
    if (_children.length < snapChildrenBase) {
      throw SnapError('$name lost children it was built with');
    }
    w.uint(snapChildrenBase);
    w.list(_children.sublist(snapChildrenBase), w.ref);
    w.map(_records, w.int_, (rec) {
      w.values(rec.fns);
      w.boolean(rec.dirty);
    });
    w.boolean(_deepClean);
    w.int_(_deepAt);
    w.int_(_deepMemo);
    w.value(snapOrigin != null);
  }

  bool _keysOwnedBy(SliceAgent a) {
    for (final v in _keys.values) {
      final x = v.value;
      if (x is! List && x is! Map) continue;
      if (manifestValueOrigin(x!) case (
        final owner,
        _,
        _,
        _,
      ) when identical(owner, a)) {
        continue;
      }
      return false;
    }
    return true;
  }

  void snapRead(SnapReader r) {
    if (r.boolean()) {
      version = r.int_();
      _deepClean = r.boolean();
      _deepAt = r.int_();
      _deepMemo = r.int_();
      return;
    }
    _flags = r.int_();
    final from = snapKeysFrom = r.ref<SliceAgent?>();
    if (r.boolean()) {
      _keys.clear();
      for (final (k, v) in manifestAgentKeys(from!.json)) {
        _keys[k] = v;
      }
    } else {
      r.mapInto(_keys, r.int_, r.ref<PropValue>);
    }
    // Container values know their owning keys again (an in-place change
    // marks them for the replica's next delta).
    _keys.forEach((k, v) => _ownContainer(k, v.type, v.value));
    r.listInto(parents, r.ref<PropSet>);
    _writeTarget = r.ref<PropSet?>();
    version = r.int_();
    final base = r.uint();
    if (_children.length < base) {
      throw SnapError('$name has ${_children.length} children, not $base');
    }
    _children.length = base;
    _children.addAll(r.list(r.ref<PropSet>));
    r.mapInto(_records, r.int_, () {
      final rec = _Record();
      rec.fns.addAll(r.values().cast<Object>());
      rec.dirty = r.boolean();
      return rec;
    });
    _deepClean = r.boolean();
    _deepAt = r.int_();
    _deepMemo = r.int_();
    _visit = 0;
    _keysMemo = null;
    _keysAt = -1;
    _keysVisit = 0;
    _queued = _sent = _all = _struct = false;
    _dirtyKeys = null;
    // Containers held by the keys know their owners again (a change in
    // place reaches a replica).
    _keys.forEach((crc, v) => _ownContainer(crc, v.type, v.value));
    snapDirty = true;
    snapOrigin = r.value() == true ? snapOrigin : null;
  }

  /// The store's key for this set (`agent:<name>`, `runtime:<name>`, a
  /// `.prop` file); null for a detached set.
  final String? storeKey;

  int get flags => _flags;
  set flags(int v) {
    _flags = v;
    snapDirty = true;
    snapKeysFrom = null;
    _noteStruct();
  }

  int _flags = 0;
  final _keys = <int, PropValue>{};
  final parents = <PropSet>[];

  /// [PropertyStore.clock] at this set's last change (own keys written,
  /// put, removed or cleared; a parent added). Reads don't change it.
  int version = 0;
  void _bump() {
    snapDirty = true;
    snapKeysFrom = null;
    version = ++store.clock;
    _dirtyDeep();
  }

  // This set's and every descendant's deepVersion memo is stale. A clean
  // set's ancestors are clean (a memo is made after its parents' own), so
  // the walk down stops at a set that is dirty already.
  void _dirtyDeep() {
    if (_deepClean) {
      _deepClean = false;
      for (final c in _children) {
        c._dirtyDeep();
      }
    }
  }

  /// The latest change here or in any ancestor: parents are shared .prop
  /// sets, so a write to one changes every set that inherits it (perf spec
  /// R3, the look's and the binding's change-only caches).
  int get deepVersion {
    if (parents.isEmpty) return version;
    if (_deepClean || _deepAt == store.clock) return _deepMemo;
    _epoch++;
    return _deepVersion(_epoch, store.clock);
  }

  // A walk's answer holds until this set or an ancestor changes (every
  // write and every parent change bumps the set, which dirties it and its
  // descendants), so an agent whose chain didn't change answers without a
  // walk (perf, the UI's per-agent versions). A set whose walk was cut
  // short by a cycle memoizes nothing.
  int _deepVersion(int epoch, int clock) {
    if (_deepClean || _deepAt == clock) return _deepMemo;
    if (_visit == epoch) {
      _cuts++;
      return 0;
    }
    _visit = epoch;
    final cuts = _cuts;
    var v = version;
    for (final p in parents) {
      final pv = p._deepVersion(epoch, clock);
      if (pv > v) v = pv;
    }
    if (_cuts == cuts) {
      _deepAt = clock;
      _deepMemo = v;
      _deepClean = true;
    }
    return v;
  }

  bool _deepClean = false;
  int _deepAt = -1;
  int _deepMemo = 0;
  static int _cuts = 0;

  // Parent walks mark sets with the walk's epoch instead of collecting them
  // in a Set: lookups run thousands of times a frame (perf C1).
  static int _epoch = 0;
  int _visit = 0;

  /// Where writes go when this set doesn't hold the key itself (+0x4c): an
  /// agent's props write into its runtime props (REPORT-api-rest A).
  PropSet? get writeTarget => _writeTarget;
  set writeTarget(PropSet? t) {
    _writeTarget = t;
    snapDirty = true;
    _noteStruct();
  }

  PropSet? _writeTarget;

  // --- Replication (perf plan C2): a tracked store's changes since the last
  // delta, coalesced per set and key. ---------------------------------------
  bool _queued = false, _sent = false, _all = false, _struct = false;
  Set<int>? _dirtyKeys;

  void _enqueue() {
    if (_queued) return;
    _queued = true;
    store._dirty.add(this);
  }

  // --- Containers changed in place --------------------------------------
  //
  // The game's container calls (ContainerInsertElement and the rest, as the
  // exe) change a container value where it is, with no write to the set: no
  // version, no callbacks. A replica that holds a copy only sees the change
  // when the key is sent again, so each container value (and the containers
  // inside it) knows the keys that hold it, and a change in place queues
  // those keys for the next delta ([noteValueMutated]).

  static const _containerPrefixes = [
    'DCArray<',
    'List<',
    'Set<',
    'Map<',
    'SArray<',
    'Deque<',
  ];
  static final _mutated = Expando<bool>('container value changed in place');

  /// Whether [value] (a container property value, or one inside it) was
  /// changed in place ([noteValueMutated]): a snapshot then writes its
  /// content where it names it by its origin.
  static bool valueMutated(Object value) => _mutated[value] == true;

  /// Marks [value] as changed in place (a snapshot's reader, for the copy
  /// it patched).
  static void markValueMutated(Object value) => _mutated[value] = true;

  static final _owners = Expando<List<(PropSet, int, Object)>>(
    'container value owners',
  );

  void _ownContainer(int crc, String type, Object? value) {
    if (value is! List && value is! Map) return;
    if (!_containerPrefixes.any(type.startsWith)) return;
    _adopt(value!, [(this, crc, value)]);
  }

  static void _adopt(Object root, List<(PropSet, int, Object)> by) {
    void own(Object v) {
      final list = _owners[v] ??= [];
      for (final o in by) {
        if (!list.any(
          (x) => identical(x.$1, o.$1) && x.$2 == o.$2 && identical(x.$3, o.$3),
        )) {
          list.add(o);
        }
      }
      switch (v) {
        case final List l:
          for (final e in l) {
            if (e is List || e is Map) own(e!);
          }
        case final Map m:
          for (final e in m.values) {
            if (e is List || e is Map) own(e!);
          }
      }
    }

    own(root);
  }

  /// [value] (a container property value, or one inside it) was changed in
  /// place: every key still holding it goes into the next delta. [added]:
  /// an element it now holds (a container inside is held by the same keys).
  static void noteValueMutated(Object value, {Object? added}) {
    _mutated[value] = true;
    final owners = _owners[value];
    if (owners == null) return;
    if (added is List || added is Map) _adopt(added!, owners);
    for (final (set, crc, top) in owners) {
      _mutated[top] = true;
      if (identical(set._keys[crc]?.value, top)) {
        set
          ..snapDirty = true
          ..snapKeysFrom = null
          .._noteKey(crc);
      }
    }
  }

  void _noteKey(int crc) {
    if (!store._tracking || _all) return;
    (_dirtyKeys ??= {}).add(crc);
    _enqueue();
  }

  void _noteStruct() {
    if (!store._tracking) return;
    _struct = true;
    _enqueue();
  }

  void _noteAll() {
    _all = true;
    _struct = true;
    _dirtyKeys = null;
    _enqueue();
  }

  PropSetChange _change() {
    final full = _all || !_sent;
    final PropSetChange c;
    final parentIds = full || _struct
        ? [for (final p in parents) store._ref(p)]
        : null;
    final target = full || _struct
        ? (_writeTarget == null ? 0 : store._ref(_writeTarget!))
        : null;
    if (full) {
      c = PropSetChange(
        id,
        storeKey,
        name,
        full: true,
        flags: _flags,
        parents: parentIds,
        writeTarget: target,
        keys: [..._keys.keys],
        values: [..._keys.values],
      );
    } else {
      final dirty = _dirtyKeys ?? const <int>{};
      c = PropSetChange(
        id,
        storeKey,
        name,
        full: false,
        flags: _struct ? _flags : null,
        parents: parentIds,
        writeTarget: target,
        keys: [...dirty],
        values: [for (final k in dirty) _keys[k]],
      );
    }
    _sent = true;
    _queued = _all = _struct = false;
    _dirtyKeys = null;
    return c;
  }

  /// The set a write of [crc] lands in: this one if it holds the key, else
  /// along the write targets.
  PropSet _target(int crc) {
    var s = this;
    for (var guard = 0; guard < 16; guard++) {
      final t = s.writeTarget;
      if (s._keys.containsKey(crc) || t == null) return s;
      s = t;
    }
    return s;
  }

  void _writeLocal(int crc, String type, Object? value) {
    _keys[crc] = PropValue(type, value);
    _ownContainer(crc, type, value);
    store._touch(crc, this);
    _noteKey(crc);
    _bump();
    _mark(crc);
  }

  /// The last set along the write targets (this one when it has none).
  PropSet get endTarget {
    var s = this;
    for (var guard = 0; guard < 16 && s.writeTarget != null; guard++) {
      s = s.writeTarget!;
    }
    return s;
  }

  /// `KeyInfo_SetValue` on a fresh key in the write target: no equality
  /// guard, so the key callbacks are queued even for an unchanged value
  /// (`PropertyMakeLocal`, 0x42d6b0).
  void forceLocal(int crc, String type, Object? value) =>
      _target(crc)._writeLocal(crc, type, value);

  /// Drops every key-callback record (`PropertyClearKeys`, 0x42fbc0).
  void clearRecords() {
    snapDirty = true;
    _records.clear();
  }

  /// The keys here, and with [parents] in the parents too, unique, in
  /// unsigned CRC order (`PropSet_GetKeys` 0x429a30).
  ///
  /// The list is not to be modified. With [parents], each set keeps its
  /// answer until it or an ancestor changes ([deepVersion]), and a set's
  /// answer merges its own keys into its parents' (perf: S1's agent-setup
  /// callbacks ask this for every agent of a scene; the class `.prop` sets
  /// below them hold most of the keys and rarely change).
  List<int> keys({bool parents = true}) {
    if (parents) {
      final k = _sortedKeys(++_keysWalk);
      if (k != null) return UnmodifiableListView(k);
    }
    final out = <int>{};
    final seen = <PropSet>{};
    void walk(PropSet s) {
      if (!seen.add(s)) return;
      out.addAll(s._keys.keys);
      if (parents) s.parents.forEach(walk);
    }

    walk(this);
    // Unsigned order is the signed order with the sign bit flipped (perf:
    // was two BigInts per comparison).
    return out.toList()..sort(_unsigned);
  }

  static int _unsigned(int a, int b) => (a ^ _sign).compareTo(b ^ _sign);
  static const _sign = -0x8000000000000000;

  // [keys] with parents, memoized; null on a parent cycle (the walk above
  // answers then).
  List<int>? _sortedKeys(int walk) {
    final v = deepVersion;
    if (_keysAt == v) return _keysMemo;
    if (_keysVisit == walk) return null;
    _keysVisit = walk;
    var out = _keys.keys.toList()..sort(_unsigned);
    for (final p in parents) {
      final pk = p._sortedKeys(walk);
      if (pk == null) return null;
      out = _mergeUnsigned(out, pk);
    }
    _keysAt = v;
    _keysMemo = out;
    return out;
  }

  /// [a] and [b] (each sorted unsigned, without repeats) as one such list.
  static List<int> _mergeUnsigned(List<int> a, List<int> b) {
    if (a.isEmpty) return b;
    if (b.isEmpty) return a;
    final out = <int>[];
    var i = 0, j = 0;
    while (i < a.length && j < b.length) {
      final x = a[i] ^ _sign, y = b[j] ^ _sign;
      if (x < y) {
        out.add(a[i++]);
      } else if (y < x) {
        out.add(b[j++]);
      } else {
        out.add(a[i++]);
        j++;
      }
    }
    while (i < a.length) {
      out.add(a[i++]);
    }
    while (j < b.length) {
      out.add(b[j++]);
    }
    return out;
  }

  List<int>? _keysMemo;
  int _keysAt = -1;
  int _keysVisit = 0;
  static int _keysWalk = 0;

  /// `FindKeyOwner` (0x42ab50): the set holding [crc]'s effective value —
  /// this one, else the parents depth first — or null.
  PropSet? ownerOf(int crc) => _ownerOf(crc, {});

  PropSet? _ownerOf(int crc, Set<PropSet> seen) {
    if (!seen.add(this)) return null;
    if (_keys.containsKey(crc)) return this;
    for (final p in parents) {
      final o = p._ownerOf(crc, seen);
      if (o != null) return o;
    }
    return null;
  }

  /// [p] is this set or one of its ancestors (`IsMyParent`, recursive).
  bool isOrInherits(PropSet p) {
    // Visited sets marked with a fresh walk epoch, as [get] does (perf: was
    // a Set and a closure per call; S1's agent-setup callbacks ask this
    // for every agent of a scene).
    _epoch++;
    return _inherits(p, _epoch);
  }

  bool _inherits(PropSet p, int epoch) {
    if (identical(this, p)) return true;
    if (_visit == epoch) return false;
    _visit = epoch;
    final ps = parents;
    for (var i = 0; i < ps.length; i++) {
      if (ps[i]._inherits(p, epoch)) return true;
    }
    return false;
  }

  final _children = <PropSet>[];
  final _records = <int, _Record>{};

  /// Adds [p] at the end of the parent list.
  void addParent(PropSet p) {
    if (identical(p, this) || parents.contains(p)) return;
    parents.add(p);
    p._children.add(this);
    p.snapDirty = true;
    store.structClock++;
    store._structChanged(this);
    _noteStruct();
    _bump();
  }

  Iterable<int> get ownKeys => _keys.keys;
  PropValue? own(int crc) => _keys[crc];

  /// The value: own keys, then the parents depth first in list order.
  PropValue? get(int crc) {
    final v = _keys[crc];
    if (v != null || parents.isEmpty) return v;
    _epoch++;
    return _get(crc, _epoch);
  }

  PropValue? _get(int crc, int epoch) {
    if (_visit == epoch) return null;
    _visit = epoch;
    final v = _keys[crc];
    if (v != null) return v;
    for (final p in parents) {
      final pv = p._get(crc, epoch);
      if (pv != null) return pv;
    }
    return null;
  }

  bool has(int crc) => get(crc) != null;

  /// `KeyInfo::SetValue` through `GetKeyInfo(flags 2)`: a key that exists
  /// here or in a parent gets [value] (in its existing type) as a local
  /// override; a missing key is a no-op (false). GetKeyInfo (0x42b150)
  /// looks in the own keys along the write targets and creates the key
  /// fresh in the last one when none has it (0x42af50); SetValue (0x42d160)
  /// skips only a value Equivalent to an existing local one, so a write
  /// equal to an inherited value still lands and calls back.
  bool set(int crc, Object? value) {
    final cur = get(crc);
    if (cur == null) return false;
    final t = _target(crc);
    final own = t._keys[crc];
    if (own != null && propEquals(own.type, own.value, value)) return true;
    t._writeLocal(crc, (own ?? cur).type, value);
    return true;
  }

  /// `PropertyCreate`: a new local key of [type] with [value] (in the write
  /// target); an existing local key keeps its type and value.
  void create(int crc, String type, Object? value) {
    final t = _target(crc);
    if (t._keys.containsKey(crc)) return;
    t._keys[crc] = PropValue(type, value);
    t._ownContainer(crc, type, value);
    store._touch(crc, t);
    t._noteKey(crc);
    t._bump();
  }

  /// A local write that creates the key with [type] if this set lacks it
  /// (`SetKeyValue<T>(…, create = 1)`); an equal value changes nothing.
  void setLocal(int crc, String type, Object? value) {
    final t = _target(crc);
    final cur = t._keys[crc];
    if (cur != null && propEquals(cur.type, cur.value, value)) return;
    t._writeLocal(crc, cur?.type ?? type, value);
  }

  /// Loads a key without callbacks (data, scene setup).
  void put(int crc, PropValue v) {
    _keys[crc] = v;
    _ownContainer(crc, v.type, v.value);
    store._touch(crc, this);
    _noteKey(crc);
    _bump();
  }

  /// `ResetGame`'s runtime-set reset (0x42e8e0): the local keys go.
  void clearLocal() {
    _keys.clear();
    store.structClock++;
    store._structChanged(this);
    if (store._tracking) _noteAll();
    _bump();
  }

  /// `PropertyRemove` (binding 0x748010): `RemoveKey` (0x42c200) on the
  /// set, which hands itself on to the write target (+0x4c) whenever there
  /// is one, so the key goes from the last set along the write targets and
  /// the key callbacks fire with the inherited value, as for any removal.
  bool remove(int crc) => endTarget.removeKey(crc);

  /// `PropertySet::RemoveKey` (0x42c200): children that inherit the key are
  /// notified (0x42ca00), then the local key goes; false when absent.
  bool removeKey(int crc) {
    if (!_keys.containsKey(crc)) return false;
    _mark(crc);
    _keys.remove(crc);
    store._touch(crc, this);
    _noteKey(crc);
    _bump();
    return true;
  }

  /// AnimationManager's apply (0x95ed30): the chore's mixed [value] is
  /// written into the destination set (R for an agent's props) when it
  /// differs from the destination's own value — not the resolved one, so a
  /// persistent value equal to a transient E key still lands
  /// [EXE 0x95eee0–0x95ef3c]. A key nothing defines is created, typed by the
  /// value.
  void applyChoreValue(int crc, Object? value) {
    final dst = _target(crc);
    final cur = dst.get(crc);
    if (cur == null) {
      dst._writeLocal(crc, get(crc)?.type ?? inferPropType(value), value);
      return;
    }
    if (propEquals(cur.type, cur.value, value)) return;
    dst._writeLocal(crc, cur.type, value);
  }

  /// 0x42ca00: this set's record goes dirty and the set is queued; children
  /// that inherit the key (don't override it) are marked too.
  void _mark(int crc) {
    final r = _records[crc];
    if (r != null) {
      r.dirty = true;
      store._queue(this);
    }
    for (final c in _children) {
      if (!c._keys.containsKey(crc)) c._mark(crc);
    }
  }

  /// Every key callback on this set (0x497100's clear of a released
  /// runtime set).
  void clearKeyCallbacks() {
    snapDirty = true;
    _records.clear();
  }

  /// `PropertyAddKeyCallback`: false when the same [fn] is already there.
  bool addKeyCallback(int crc, Object fn) {
    snapDirty = true;
    final r = _records.putIfAbsent(crc, _Record.new);
    if (r.fns.any((f) => identical(f, fn) || f == fn)) return false;
    r.fns.add(fn);
    return true;
  }

  bool removeKeyCallback(int crc, Object fn) {
    snapDirty = true;
    return _records[crc]?.fns.remove(fn) ?? false;
  }

  /// [fn] among [crc]'s callbacks; with no [fn], any callback (0x428910).
  bool hasKeyCallback(int crc, [Object? fn]) =>
      _records[crc]?.fns.any(
        (f) => fn == null || identical(f, fn) || f == fn,
      ) ??
      false;

  @override
  String toString() => 'PropSet($name)';
}

/// Every property set by name, the pending-callback queue and the flush
/// counter (`[0xdd97bc]`).
class PropertyStore {
  PropertyStore({Map<String, Object?>? Function(String file)? loadRecord})
    : _load = loadRecord ?? ((_) => null);

  final Map<String, Object?>? Function(String file) _load;
  final _sets = <String, PropSet?>{};
  int _ids = 0;

  // --- Replication (perf plan C2) -------------------------------------------
  bool _tracking = false;
  final _dirty = <PropSet>[];

  /// Starts recording changes for [takeDelta]: every set made so far goes
  /// whole in the first delta (detached ones when a set references them).
  void startTracking() {
    if (_tracking) return;
    _tracking = true;
    for (final s in _sets.values) {
      s?._noteAll();
    }
  }

  bool get tracking => _tracking;

  /// [p]'s id for a reference, sending it whole if the replica hasn't had it.
  int _ref(PropSet p) {
    if (!p._sent && !p._queued) p._noteAll();
    return p.id;
  }

  /// The changes since the last delta (or [startTracking]): each changed
  /// set once — whole when new or cleared, else its changed keys and, when
  /// they changed, its parents, write target and flags.
  PropDelta takeDelta() {
    if (!_tracking) return const PropDelta([]);
    final out = <PropSetChange>[];
    // References can queue sets the replica hasn't had: the list grows.
    for (var i = 0; i < _dirty.length; i++) {
      out.add(_dirty[i]._change());
    }
    _dirty.clear();
    return PropDelta(out);
  }

  /// A replica's sets by the tracked store's ids.
  final _byId = <int, PropSet>{};

  /// The set the store holds under [key] (`agent:<name>`, `runtime:<name>`,
  /// a lower-cased `.prop` file), if any.
  PropSet? byStoreKey(String key) => _sets[key];

  /// Applies a tracked store's [delta] (this store is its replica): sets are
  /// found by store key (made here first by a read, or new) or by id, then
  /// take the delta's keys, parents, write target and flags. Each changed
  /// set's version moves.
  void applyDelta(PropDelta delta) {
    final sets = <PropSet>[];
    for (final c in delta.sets) {
      var s = _byId[c.id];
      if (s == null) {
        final key = c.storeKey;
        if (key == null) {
          s = PropSet._(this, c.name);
        } else {
          s = _sets[key] ??= PropSet._(this, c.name, key);
        }
        _byId[c.id] = s;
        onReplicated?.call(s);
      }
      sets.add(s);
    }
    for (final (i, c) in delta.sets.indexed) {
      final s = sets[i];
      if (c.full) {
        s._keys.clear();
        structClock++;
        sharedStructClock++;
      }
      for (final (j, k) in c.keys.indexed) {
        _touch(k, s);
        final v = c.values[j];
        if (v == null) {
          s._keys.remove(k);
        } else {
          s._keys[k] = v;
        }
      }
      if (c.parents case final ps?) {
        structClock++;
        sharedStructClock++;
        for (final p in s.parents) {
          p._children.remove(s);
        }
        s.parents
          ..clear()
          ..addAll([for (final id in ps) _byId[id]!]);
        for (final p in s.parents) {
          p._children.add(s);
        }
      }
      if (c.writeTarget case final t?) {
        s._writeTarget = t == 0 ? null : _byId[t];
      }
      if (c.flags case final f?) s._flags = f;
      s._bump();
    }
  }

  /// A replica set made from a delta (the runtime marks agent sets layered).
  void Function(PropSet set)? onReplicated;

  /// Bumped by every [flush] (`WaitForCallbacks`).
  int counter = 0;

  /// The sets' change clock ([PropSet.version]).
  int clock = 0;

  /// Bumped whenever any set's parent list changes or a set's keys are
  /// cleared wholesale: every inherited value may have moved.
  int structClock = 0;

  /// [structClock]'s changes that can move another set's values: on a set
  /// some set inherits from. A change on a set nothing inherits from moves
  /// only that set's values, and the set waits in [takeStructLeaves]
  /// instead (perf4: building a new agent's set, which every new view
  /// does, made the world rescan every agent's Location Info).
  int sharedStructClock = 0;
  final _structLeaves = Set<PropSet>.identity();

  void _structChanged(PropSet s) {
    if (s._children.isEmpty) {
      // Kept only for a reader of written sets (the world's scan).
      if (_setsOf.isNotEmpty) _structLeaves.add(s);
    } else {
      sharedStructClock++;
    }
  }

  /// The sets nothing inherited from when their parents or keys changed
  /// wholesale, since the last call; then forgets them.
  Set<PropSet> takeStructLeaves() {
    if (_structLeaves.isEmpty) return const {};
    final out = Set<PropSet>.identity()..addAll(_structLeaves);
    _structLeaves.clear();
    return out;
  }

  /// Per watched key Symbol: bumped by every write or removal of that key
  /// in any set. With [structClock] unchanged, a set's resolved value of a
  /// watched key is the same as when both clocks last read the same
  /// (the world's Location Info scan, the exe's key callback 0x4ebfa0).
  final _watched = <int, KeyClock>{};

  /// Starts counting writes of [crc] ([keyClock]) and recording the sets
  /// they land in ([takeWritten]).
  void watchKey(int crc) {
    _watched.putIfAbsent(crc, KeyClock._);
    _setsOf.add(crc);
  }

  /// Starts counting writes of [crc] ([keyClock]) only (perf: a memo of a
  /// key's resolved value, the look's valueOf).
  void countKey(int crc) => _watched.putIfAbsent(crc, KeyClock._);

  /// The watched keys whose writes record their sets.
  final _setsOf = <int>{};

  /// The writes of a watched [crc] so far (null when it isn't watched).
  int? keyClock(int crc) => _watched[crc]?.count;

  /// [crc]'s write counter itself (counted from now on): a reader that
  /// checks many keys every frame keeps the counters and reads [KeyClock.count]
  /// without a lookup (perf: the look's record of what it read).
  KeyClock keyClockOf(int crc) => _watched.putIfAbsent(crc, KeyClock._);

  void _touch(int crc, PropSet set) {
    if (_watched.isEmpty) return;
    final c = _watched[crc];
    if (c == null) return;
    c.count++;
    if (_setsOf.contains(crc)) {
      (_watchedSets[crc] ??= Set.identity()).add(set);
    }
  }

  final _watchedSets = <int, Set<PropSet>>{};

  /// The sets a watched [crc] was written or removed in since the last
  /// call, and every set that inherits from one of them (their resolved
  /// value may have changed); then forgets them.
  Set<PropSet> takeWritten(int crc) {
    final written = _watchedSets.remove(crc);
    final out = Set<PropSet>.identity();
    if (written == null) return out;
    void walk(PropSet s) {
      if (!out.add(s)) return;
      for (final c in s._children) {
        walk(c);
      }
    }

    written.forEach(walk);
    return out;
  }

  /// An embedded set value → the embedded value its unnamed parent handle
  /// stands for.
  final embeddedParent = Map<Map, Map>.identity();

  final _pending = Queue<PropSet>();
  final _queued = Set<PropSet>.identity();

  /// A snapshot of the store: every set by key (in order, missing
  /// resources too), the sets nothing names that something holds come
  /// with their references; the clocks, the watched keys and what they
  /// recorded, the pending callback queue and the embedded parents.
  void snapWrite(SnapWriter w) {
    w.int_(_ids);
    w.map(_sets, w.str, w.ref);
    w
      ..int_(counter)
      ..int_(clock)
      ..int_(structClock)
      ..int_(sharedStructClock)
      ..iter(_structLeaves, w.ref)
      ..map(_watched, w.int_, w.ref)
      ..iter(_setsOf, w.int_)
      ..map(_watchedSets, w.int_, (v) => w.iter(v, w.ref))
      ..iter(_pending, w.ref)
      ..iter(_queued, w.ref)
      ..map(embeddedParent, w.ref, w.ref);
  }

  void snapRead(SnapReader r) {
    _ids = r.int_();
    // Read aside first: a set made while reading finds the fresh one by
    // its key in [_sets].
    final sets = r.map(r.str, r.ref<PropSet?>);
    _sets
      ..clear()
      ..addAll(sets);
    counter = r.int_();
    clock = r.int_();
    structClock = r.int_();
    sharedStructClock = r.int_();
    r.setInto(_structLeaves, r.ref<PropSet>);
    r.mapInto(_watched, r.int_, r.ref<KeyClock>);
    r.setInto(_setsOf, r.int_);
    r.mapInto(
      _watchedSets,
      r.int_,
      () => Set<PropSet>.identity()..addAll(r.list(r.ref<PropSet>)),
    );
    _pending
      ..clear()
      ..addAll(r.list(r.ref<PropSet>));
    r.setInto(_queued, r.ref<PropSet>);
    r.mapInto(embeddedParent, r.ref<Map>, r.ref<Map>);
    _tracking = false;
    _dirty.clear();
    _byId.clear();
  }

  /// Marks every named set's children so far as the session's construction
  /// made them ([PropSet.snapChildrenBase]); call when it is built.
  void snapMarkBase() {
    for (final s in _sets.values) {
      if (s != null) s.snapChildrenBase = s._children.length;
    }
  }

  /// A key clock a snapshot's restore makes.
  KeyClock snapKeyClock() => KeyClock._();

  /// The set the fresh store holds under [key] (a snapshot's restore
  /// reuses it, as other fresh objects may hold it), or a new one.
  PropSet snapSet(String name, int id, String? key) {
    final have = key == null ? null : _sets[key];
    if (have != null) {
      if (have.name != name) throw SnapError('set $key is not $name');
      return have..id = id;
    }
    return PropSet._snap(this, name, id, key);
  }

  /// The resource set of `.prop` [file] with its parents, or null if the
  /// slice doesn't have it.
  PropSet? resource(String file) {
    // (lowerName: the cached lower-case name; perf: agent setup asks for
    // the module props per agent.)
    final key = lowerName(file);
    final hit = _sets[key];
    if (hit != null || _sets.containsKey(key)) return hit;
    final rec = _load(file);
    if (rec == null) return _sets[key] = null;
    final s = _sets[key] = PropSet._(this, key, key);
    s.flags = (rec['flags'] as num?)?.toInt() ?? 0;
    fill(s, rec);
    // An embedded set's parent handle without a name is an anonymous handle
    // (PropertySet::GetHandle 0x428f20): the inheriting copy of the parent
    // prop's embedded set for the same key (MakeKeyLocal's pattern, INFERRED).
    for (final k in s.ownKeys) {
      final v = s.own(k)!;
      if (v.type != 'PropertySet' || v.value is! Map) continue;
      final parentsJson = ((v.value as Map)['parents'] as List?) ?? const [];
      if (!parentsJson.any((p) => p is Map && p['file'] == null)) continue;
      for (final p in s.parents) {
        final inherited = p.get(k);
        if (inherited != null && inherited.value is Map) {
          embeddedParent[v.value as Map] = inherited.value as Map;
          break;
        }
      }
    }
    return s;
  }

  /// `Create` of a `.prop` [file]: a new empty resource set, or null when
  /// one by that name exists (loaded, in the slice, or created).
  PropSet? create(String file) {
    if (resource(file) != null) return null;
    final key = file.toLowerCase();
    return _sets[key] = PropSet._(this, key, key);
  }

  /// A set no name reaches (an embedded PropertySet value's).
  PropSet detached(String name) => PropSet._(this, name);

  /// [s] filled from a typed-mirror PropertySet value (`parents`, `props`).
  void fill(PropSet s, Map<Object?, Object?> value) {
    for (final p in (value['parents'] as List? ?? const []).cast<Map>()) {
      if (p['file'] case final String f when f.isNotEmpty) {
        final ps = resource(f);
        if (ps != null) s.addParent(ps);
      }
    }
    for (final p in (value['props'] as List? ?? const []).cast<Map>()) {
      final k = (p['key'] as Map)[r'$sym'] as String;
      s.put(parseKey(k), PropValue(p['type'] as String, p['value']));
    }
  }

  /// A named runtime set (created on demand).
  PropSet named(String name) => _sets.putIfAbsent(
    'runtime:${name.toLowerCase()}',
    () => PropSet._(this, name.toLowerCase(), 'runtime:${name.toLowerCase()}'),
  )!;

  /// An agent's own set (created on demand; the session fills it).
  PropSet agent(String name) {
    final key = 'agent:${name.toLowerCase()}';
    return _sets.putIfAbsent(key, () => PropSet._(this, key, key))!;
  }

  bool hasAgent(String name) => _sets[('agent:${name.toLowerCase()}')] != null;

  /// The sets loaded or made so far.
  Iterable<PropSet> get sets => _sets.values.whereType<PropSet>();

  /// Drops every key callback (a Lua reset drops the engine's Lua refs).
  /// Drops the key callbacks — all, or those [keep] rejects (a Lua reset
  /// keeps the engine's own) — and the pending flush.
  void clearCallbacks({bool Function(Object fn)? keep}) {
    for (final s in _sets.values) {
      if (s == null) continue;
      if (keep == null) {
        s._records.clear();
        continue;
      }
      for (final r in s._records.values) {
        r.fns.removeWhere((f) => !keep(f));
      }
      s._records.removeWhere((_, r) => r.fns.isEmpty);
    }
    _pending.clear();
    _queued.clear();
  }

  void _queue(PropSet s) {
    if (_queued.add(s)) _pending.add(s);
  }

  /// The flush (0x42d460): the counter advances; each queued set runs its
  /// dirty records' callbacks in insertion order, up to 10 rounds while
  /// re-dirtied; sets queued meanwhile run in this flush. [run] gets the set,
  /// the key and the callback.
  void flush(void Function(PropSet set, int key, Object fn) run) {
    counter++;
    var budget = 150 * (_pending.isEmpty ? 1 : _pending.length);
    while (_pending.isNotEmpty && budget-- > 0) {
      final s = _pending.removeFirst();
      _queued.remove(s);
      for (var round = 0; round < 10; round++) {
        final dirty = [
          for (final MapEntry(:key, :value) in s._records.entries)
            if (value.dirty) (key, value),
        ];
        if (dirty.isEmpty) break;
        for (final (key, r) in dirty) {
          r.dirty = false;
          for (final fn in [...r.fns]) {
            run(s, key, fn);
          }
        }
      }
    }
  }

  /// `PropProcessCallbacks(set)`: [s]'s dirty records run now (children
  /// stay queued for the next flush).
  void flushSet(PropSet s, void Function(PropSet set, int key, Object fn) run) {
    for (final MapEntry(:key, :value) in [...s._records.entries]) {
      if (!value.dirty) continue;
      value.dirty = false;
      for (final fn in [...value.fns]) {
        run(s, key, fn);
      }
    }
  }

  /// `PropProcessCallbacks(set, 1)`: [flushSet] for [s] and every set that
  /// inherits from it, so a key written into a parent runs its children's
  /// callbacks now (Scene::RestoreAgent's Location Info at 0x49cc0a reaches
  /// the agent props' handler 0x4ebfa0 inside the call; INFERRED reading of
  /// flag 1).
  void flushTree(
    PropSet s,
    void Function(PropSet set, int key, Object fn) run,
  ) {
    final seen = Set<PropSet>.identity();
    void walk(PropSet p) {
      if (!seen.add(p)) return;
      flushSet(p, run);
      for (final c in [...p._children]) {
        walk(c);
      }
    }

    walk(s);
  }

  /// [flushSet] for one key of [s].
  void flushKey(
    PropSet s,
    int crc,
    void Function(PropSet set, int key, Object fn) run,
  ) {
    final r = s._records[crc];
    if (r == null || !r.dirty) return;
    r.dirty = false;
    for (final fn in [...r.fns]) {
      run(s, crc, fn);
    }
  }

  /// A key Symbol from 16 hex digits.
  static int parseKey(String hex) =>
      (int.parse(hex.substring(0, 8), radix: 16) << 32) |
      int.parse(hex.substring(8), radix: 16);
}

/// One set's changes in a [PropDelta]: whole ([full]: every own key in
/// order) or its changed [keys] ([values] null: removed); [parents],
/// [writeTarget] (0: none) and [flags] when they changed (null: unchanged).
final class PropSetChange {
  const PropSetChange(
    this.id,
    this.storeKey,
    this.name, {
    required this.full,
    required this.keys,
    required this.values,
    this.parents,
    this.writeTarget,
    this.flags,
  });
  final int id;
  final String? storeKey;
  final String name;
  final bool full;
  final List<int> keys;
  final List<PropValue?> values;
  final List<int>? parents;
  final int? writeTarget;
  final int? flags;
}

/// A tracked [PropertyStore]'s changes between two [PropertyStore.takeDelta]
/// calls.
final class PropDelta {
  const PropDelta(this.sets);
  final List<PropSetChange> sets;
}

/// One watched key's write counter ([PropertyStore.keyClockOf]).
final class KeyClock {
  KeyClock._();

  /// The writes and removals of the key in any set so far.
  int count = 0;
}
