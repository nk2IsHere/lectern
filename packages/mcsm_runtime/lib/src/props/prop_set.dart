// A PropertySet: own keys, parents, write target and key callbacks.
part of 'property_store.dart';

/// A PropertySet: own keys in insertion order, an ordered parent list, and
/// key-callback records.
class PropSet {
  PropSet._(this.store, this.name, [this.storeKey, this._local = false])
    : id = ++store._ids,
      _rows = store._rows,
      _idx = store._rows.empty,
      _gen = store._rows.gen {
    _e = _rows.spawn(this);
    _sync();
    if (store._tracking) _noteAll();
  }

  /// Not sent to a tracked store's replicas until a sent set references it
  /// ([PropertyStore.detached]'s `local`).
  bool _local;

  /// Whether the replicas have never been sent this set ([PropertyStore.
  /// detached]'s `local`, not yet referenced by a sent set).
  bool get local => _local;

  /// A set the game let go (a save bundle's entry replaced): it leaves its
  /// parents' child lists, which held it for good. Its values still read
  /// through its parents; only [deepVersion]'s memo no longer hears of
  /// their changes.
  void release() {
    _released = true;
    for (final p in parents) {
      p._children.remove(this);
    }
  }

  // alloc-cold: the copies that a save or a bundle's copy replaced
  /// Releases each of [sets] as [release] does, with one pass over each
  /// parent's children.
  static void releaseAll(Iterable<PropSet> sets) {
    final parents = <PropSet>{};
    for (final s in sets) {
      s._released = true;
      parents.addAll(s.parents);
    }
    for (final p in parents) {
      p._children.removeWhere((c) => c._released);
    }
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
  PropSet._snap(this.store, this.name, this.id, this.storeKey)
    : _local = false,
      _rows = store._rows,
      _idx = store._rows.empty,
      _gen = store._rows.gen {
    _e = _rows.spawn(this);
    _sync();
  }

  final PropertyStore store;
  final String name;

  /// This set's number in its store (replication names sets by it). A
  /// snapshot's restore gives it the snapshot's.
  int id;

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

  int get _flags => _rows._t.props.flags(_e);
  set _flags(int v) => _rows._t.props.setFlags(_e, v);

  /// The set's entity [_e] and the places of its ranges in the store of
  /// rows ([PropSetRows]). [_rec] is its first record, [_inf] the first word
  /// of its infos, [_wrd] the first of its words and [_idx] and [_mask] its
  /// index, as of the store's generation [_gen]. [_used] counts the
  /// records, [_live] those with a value and [_cap] the room, 0 before the
  /// first key. [_fnd], [_own] and [_fx] are the first answer, owner and
  /// slot of the parents' answers ([PropSetFound]), [_fmask] the mask of
  /// their index.
  final _PropRows _rows;
  int _e = 0, _rec = 0, _inf = 0, _wrd = 0, _idx, _mask = 0, _gen;
  int _used = 0, _live = 0, _cap = 0;
  int _fnd = 0, _own = 0, _fx = 0, _fmask = 0;

  /// The parents in order. The rows hold them as entities as well.
  final parents = <PropSet>[];

  /// [PropertyStore.clock] at this set's last change (own keys written,
  /// put, removed or cleared; a parent added). Reads don't change it.
  int get version => _rows._t.props.stamp(_e).toInt();
  set version(int v) => _rows._t.props.setStamp(_e, v.toDouble());

  /// Counts this set's changes: its own keys, its parents, a container value
  /// changed in place and a snapshot read. Equal counts mean the same own
  /// keys, values and parents.
  int edits = 0;

  void _bump() {
    edits++;
    snapDirty = true;
    snapKeysFrom = null;
    version = ++store.clock;
    _dirtyDeep();
  }

  /// The latest change here or in any ancestor: parents are shared .prop
  /// sets, so a write to one changes every set that inherits it (perf: the
  /// look's and the binding's change-only caches).
  int get deepVersion {
    if (parents.isEmpty) return version;
    if (_deepClean || _deepAt == store.clock) return _deepMemo;
    _epoch++;
    return _deepVersion(_epoch, store.clock);
  }

  bool get _deepClean => _rows._t.props.clean(_e) != 0;
  set _deepClean(bool v) => _rows._t.props.setClean(_e, v ? 1 : 0);
  int get _deepAt => _rows._t.props.deepClock(_e).toInt();
  set _deepAt(int v) => _rows._t.props.setDeepClock(_e, v.toDouble());
  int get _deepMemo => _rows._t.props.deepMemo(_e).toInt();
  set _deepMemo(int v) => _rows._t.props.setDeepMemo(_e, v.toDouble());
  static int _cuts = 0;

  // Parent walks mark sets with the walk's epoch instead of collecting them
  // in a Set: lookups run thousands of times a frame (perf).
  static int _epoch = 0;
  int _visit = 0;

  /// Where writes go when this set doesn't hold the key itself (+0x4c): an
  /// agent's props write into its runtime props (see
  /// formats/telltale/engine-api/properties.md, "The agent chain").
  PropSet? get writeTarget => _writeTarget;
  set writeTarget(PropSet? t) {
    _setTarget(t);
    snapDirty = true;
    _noteStruct();
  }

  /// The write target. The rows hold it as its entity + 1 as well.
  PropSet? _writeTarget;
  void _setTarget(PropSet? t) {
    _writeTarget = t;
    _rows._t.props.setTarget(_e, t == null ? 0 : t._e + 1);
  }

  // --- Replication: a tracked store's changes since the last delta,
  // coalesced per set and key. ----------------------------------------------
  bool _queued = false, _sent = false, _all = false, _struct = false;
  Int64List? _dirtyList;
  int _dirtyN = 0;

  /// Keys inserted since the last delta (new, or added again after a
  /// removal): they sit at the end of the key order in insertion order, and
  /// the delta tells the replica to put them there.
  Set<int>? _insertedKeys;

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
      if (identical(set._ownValue(crc)?.value, top)) {
        set.store._keyMarks?.mark(crc);
        set
          ..edits += 1
          ..snapDirty = true
          ..snapKeysFrom = null
          .._noteKey(crc);
      }
    }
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
  /// (`PropertyMakeLocal`).
  void forceLocal(int crc, String type, Object? value) =>
      _target(crc)._writeLocal(crc, type, value);

  /// Drops every key-callback record (`PropertyClearKeys`).
  void clearRecords() {
    snapDirty = true;
    _records.clear();
  }

  /// The keys here, and with [parents] in the parents too, unique, in
  /// unsigned CRC order (`PropSet_GetKeys`).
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
      out.addAll(s._ownKeys);
      if (parents) s.parents.forEach(walk);
    }

    walk(this);
    // Unsigned order is the signed order with the sign bit flipped (perf:
    // was two BigInts per comparison).
    return out.toList()..sort(_unsigned);
  }

  static int _unsigned(int a, int b) => (a ^ _sign).compareTo(b ^ _sign);
  static const _sign = -0x8000000000000000;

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

  /// `FindKeyOwner`: the set holding [crc]'s effective value —
  /// this one, else the parents depth first — or null.
  PropSet? ownerOf(int crc) => _ownerOf(crc, {});

  /// [p] is this set or one of its ancestors (`IsMyParent`, recursive).
  bool isOrInherits(PropSet p) {
    // Visited sets marked with a fresh walk epoch, as [get] does (perf: was
    // a Set and a closure per call; S1's agent-setup callbacks ask this
    // for every agent of a scene).
    _epoch++;
    return _inherits(p, _epoch);
  }

  final _children = <PropSet>[];
  final _records = <int, _Record>{};

  /// The sets whose parent lists hold this set.
  List<PropSet> get children => _children;

  /// Adds [p] at the end of the parent list.
  void addParent(PropSet p) {
    if (identical(p, this) || parents.contains(p)) return;
    parents.add(p);
    _writeParents();
    p._children.add(this);
    p.snapDirty = true;
    store.structClock++;
    store._keyMarks?.markAll();
    store._structChanged(this);
    _noteStruct();
    _bump();
  }

  Iterable<int> get ownKeys => _ownKeys;
  int get ownCount => _ownCount;
  PropValue? own(int crc) => _ownValue(crc);

  /// The value: own keys, then the parents depth first in list order.
  PropValue? get(int crc) {
    // The key stays unboxed. A crc64 seldom fits a small integer. A boxed
    // key would cost an allocation at every set walked.
    final v = _ownValue(crc);
    if (v != null || parents.isEmpty) return v;
    // A released set's deep version no longer follows its parents.
    if (_released) {
      _epoch++;
      return _get(crc, _epoch);
    }
    _holdFound(store.structClock, _snapReads);
    final a = _findAnswer(crc);
    if (a >= 0 && _rows.foundOwner[_own + a] >= 0) return _rows.found[_fnd + a];
    _epoch++;
    PropSet._foundIn = null;
    final found = _get(crc, _epoch);
    _putAnswer(crc, a, PropSet._foundIn, found);
    return found;
  }

  /// The set that the last [_get] found its value in.
  static PropSet? _foundIn;

  /// Forgets the inherited answers for [crc] of this set and of every set
  /// that inherits [crc] from it, after a write or removal of [crc] here.
  void _forget(int crc) {
    _epoch++;
    _forgetFrom(crc, _epoch);
  }

  void _forgetFrom(int crc, int epoch) {
    if (_visit == epoch) return;
    _visit = epoch;
    _forgetAnswer(crc);
    final cs = _children;
    for (var i = 0; i < cs.length; i++) {
      final c = cs[i];
      // A child that holds the key answers it itself, and so do the sets
      // that inherit it from that child.
      if (!c._holds(crc)) c._forgetFrom(crc, epoch);
    }
  }

  bool _released = false;

  /// Counts the snapshot reads of sets and stores, which set versions and
  /// clocks back.
  static int _snapReads = 0;

  bool has(int crc) => get(crc) != null;

  /// `KeyInfo::SetValue` through `GetKeyInfo(flags 2)`: a key that exists
  /// here or in a parent gets [value] (in its existing type) as a local
  /// override; a missing key is a no-op (false). GetKeyInfo looks in the
  /// own keys along the write targets and creates the key fresh in the last
  /// one when none has it; SetValue skips only a value Equivalent to an
  /// existing local one, so a write equal to an inherited value still lands
  /// and calls back (see formats/telltale/engine-api/properties.md,
  /// "Property sets").
  bool set(int crc, Object? value) {
    final cur = get(crc);
    if (cur == null) return false;
    final t = _target(crc);
    final own = t._ownValue(crc);
    if (own != null && propEquals(own.type, own.value, value)) return true;
    t._writeLocal(crc, (own ?? cur).type, value);
    return true;
  }

  /// `PropertyCreate`: a new local key of [type] with [value] (in the write
  /// target); an existing local key keeps its type and value.
  void create(int crc, String type, Object? value) {
    final t = _target(crc);
    if (t._holds(crc)) return;
    t._noteInsert(crc);
    t._putKey(crc, PropValue(type, value));
    t._ownContainer(crc, type, value);
    store._touch(crc, t);
    t._noteKey(crc);
    t._bump();
  }

  /// The local value that [setLocal] of [crc] compares a new value with,
  /// the write target's own.
  PropValue? localTarget(int crc) => _target(crc)._ownValue(crc);

  /// A local write that creates the key with [type] if this set lacks it
  /// (`SetKeyValue<T>(…, create = 1)`); an equal value changes nothing.
  void setLocal(int crc, String type, Object? value) {
    final t = _target(crc);
    final cur = t._ownValue(crc);
    if (cur != null && propEquals(cur.type, cur.value, value)) return;
    t._writeLocal(crc, cur?.type ?? type, value);
  }

  /// Loads a key without callbacks (data, scene setup).
  void put(int crc, PropValue v) {
    _putKey(crc, v);
    _ownContainer(crc, v.type, v.value);
    store._touch(crc, this);
    _noteKey(crc);
    _bump();
  }

  // alloc-cold: a copy of a set at a save or a load, not a steady frame
  /// Puts [src]'s own keys in their order as [put] does, each value through
  /// [copy]. An empty set gets the room for all of them at once.
  void putAll(PropSet src, Object? Function(Object? value) copy) {
    _reserveKeys(src._live);
    for (var i = 0; i < src._used; i++) {
      final v = src._valueAt(i);
      if (v != null) put(src._crcAt(i), PropValue(v.type, copy(v.value)));
    }
  }

  /// Whether [other] holds the own keys of this set in the same order, each
  /// with the same type and a value that [same] accepts. [same] gets this
  /// set's value first.
  bool sameOwnKeys(PropSet other, bool Function(Object? a, Object? b) same) {
    if (_live != other._live) return false;
    var j = 0;
    for (var i = 0; i < _used; i++) {
      final v = _valueAt(i);
      if (v == null) continue;
      var w = other._valueAt(j);
      while (w == null) {
        w = other._valueAt(++j);
      }
      if (_crcAt(i) != other._crcAt(j) ||
          v.type != w.type ||
          !same(v.value, w.value)) {
        return false;
      }
      j++;
    }
    return true;
  }

  /// `ResetGame`'s runtime-set reset: the local keys go.
  void clearLocal() {
    _clearKeys();
    store.structClock++;
    store._keyMarks?.markAll();
    store._structChanged(this);
    if (store._tracking) _noteAll();
    _bump();
  }

  /// `PropertyRemove`: `RemoveKey` on the set, which hands itself on to the
  /// write target (+0x4c) whenever there is one, so the key goes from the last
  /// set along the write targets and the key callbacks fire with the inherited
  /// value, as for any removal (see formats/telltale/engine-api/properties.md,
  /// "PropertyRemove").
  bool remove(int crc) => endTarget.removeKey(crc);

  /// `PropertySet::RemoveKey`: children that inherit the key are notified,
  /// then the local key goes; false when absent.
  bool removeKey(int crc) {
    if (!_holds(crc)) return false;
    _mark(crc);
    _dropKey(crc);
    store._touch(crc, this);
    _noteKey(crc);
    _bump();
    return true;
  }

  /// AnimationManager's apply: the chore's mixed [value] is written into
  /// the destination set (R for an agent's props) when it differs from the
  /// destination's own value — not the resolved one, so a persistent value
  /// equal to a transient E key still lands (see
  /// formats/telltale/engine-api/properties.md, "Chore-written values"). A
  /// key nothing defines is created, typed by the value.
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

  /// Every key callback on this set (the exe's clear of a released runtime
  /// set).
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

  /// [fn] among [crc]'s callbacks; with no [fn], any callback.
  bool hasKeyCallback(int crc, [Object? fn]) =>
      _records[crc]?.fns.any(
        (f) => fn == null || identical(f, fn) || f == fn,
      ) ??
      false;

  @override
  String toString() => 'PropSet($name)';
}
