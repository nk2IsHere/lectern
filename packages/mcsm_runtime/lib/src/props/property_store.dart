// Property sets with parents, local overrides and deferred key callbacks
// (see formats/telltale/engine-api/properties.md).
import 'dart:async';
import 'dart:collection';
import 'dart:typed_data';

import 'package:mcsm_chore/mcsm_chore.dart'
    show KeyMarks, PropKeys, SliceAgent, lowerName, manifestValueOrigin;
import 'package:prismarine_ecs/prismarine_ecs.dart';
import 'package:prismarine_kept/prismarine_kept.dart';
import 'package:prismarine_snap/prismarine_snap.dart';

import '../core/runtime.dart' show manifestAgentKeys;
import 'props.g.dart';

part 'prop_backed.dart';
part 'prop_bytes.dart';
part 'prop_check.dart';
part 'prop_rows.dart';
part 'prop_set.dart';
part 'prop_set_found.dart';
part 'prop_set_rows.dart';
part 'prop_set_keys.dart';
part 'prop_set_snap.dart';
part 'prop_tables.dart';
part 'props_reader.dart';
part 'prop_delta.dart';
part 'prop_value.dart';
part 'prop_words.dart';
part 'property_store_snap.dart';

/// Every property set by name, the pending-callback queue and the flush
/// counter (see formats/telltale/engine-api/properties.md, "Key callbacks
/// and flushes").
class PropertyStore {
  PropertyStore({Map<String, Object?>? Function(String file)? loadRecord})
    : _load = loadRecord ?? ((_) => null);

  final Map<String, Object?>? Function(String file) _load;
  final _sets = <String, PropSet?>{};

  /// The sets' own keys as records.
  final _rows = _PropRows();
  int _ids = 0;

  // --- Replication ----------------------------------------------------------
  bool _tracking = false;
  final _dirty = <PropSet>[];

  /// Starts recording changes for [takeDelta]: every set made so far goes
  /// whole in the first delta (detached ones when a set references them).
  void startTracking() {
    if (_tracking) return;
    _tracking = true;
    final strings = _rows.strings;
    _rows.newStrings = [
      for (var i = 0; i < strings.length; i++)
        if (strings[i] != null) i,
    ];
    for (final s in _sets.values) {
      s?._noteAll();
    }
  }

  bool get tracking => _tracking;

  /// [p]'s id for a reference, sending it whole if the replica hasn't had it.
  int _ref(PropSet p) {
    p._local = false;
    if (!p._sent && !p._queued) p._noteAll();
    return p.id;
  }

  /// The changes since the last delta (or [startTracking]): each changed
  /// set once — whole when new or cleared, else its changed keys and, when
  /// they changed, its parents, write target and flags.
  PropDelta takeDelta() {
    if (!_tracking || _dirty.isEmpty) return const PropDelta([]);
    _out.begin();
    final sets = <PropSetChange>[];
    // References can queue sets the replica hasn't had: the list grows.
    for (var i = 0; i < _dirty.length; i++) {
      sets.add(_dirty[i]._change(_out));
    }
    _dirty.clear();
    return _delta(sets);
  }

  /// Publishes the sim's open frame of the store's own store and begins
  /// the next one, at the end of a game frame. Returns the frame published,
  /// 0 when no frame was open.
  int publish() {
    final f = _rows.open ? _rows.frame : 0;
    _rows.publish();
    return f;
  }

  /// The snapshot reads of property sets so far, which set versions and
  /// clocks back.
  int get snapReads => PropSet._snapReads;

  /// The count of the store's own stores made so far, which a published
  /// frame belongs to the last of.
  int get storesMade => _rows.stores;

  /// The table changes of the store's own store since the last call, which
  /// its readers apply with the frame ([PropsReader.apply]), null when
  /// none. The first call sends the store whole.
  PropTables? takeTables() {
    // The values that go into the bytes go first: an encoding that makes
    // the store again then starts the new store in these tables.
    _rows.encodePending();
    return _rows.takeTables(structClock + PropSet._snapReads);
  }

  /// Encodes the values of the object form written or changed in place in
  /// the frame into the store's bytes, which [takeTables] does first.
  void encodePending() => _rows.encodePending();

  /// The frames published, the bytes that the last begin copied forward
  /// and the publishes that found every slot held, each of which made the
  /// store again.
  String get publishCensus =>
      'props store: ${_rows.published} frames published, '
      '${_rows.copiedFrames == 0 ? 0 : _rows.copiedTotal ~/ _rows.copiedFrames} '
      'bytes copied forward a frame of ${_rows.copiedFrames}, '
      '${_rows.slotWaits} slot waits, ${_rows.stores} stores';

  /// A reader of the sim's published store that a replica reads the values
  /// of its named sets from ([PropSet.get], [PropSet.own]), in place of its
  /// own records.
  PropsReader? backing;

  /// The next delta's key records.
  final _out = _DeltaOut();

  /// A replica's type names and Strings.
  final _in = _DeltaIn();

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
    if (delta.sets.isEmpty) {
      _applied = const [];
      return;
    }
    final words = _in..begin(delta);
    final keys = delta.keys;
    final bits = keys is Int64List ? keys : Int64List.fromList(keys);
    final floats = bits.buffer.asFloat64List(bits.offsetInBytes, bits.length);
    var object = 0;
    final sets = _applied = <PropSet>[];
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
        s._simId = c.id;
        onReplicated?.call(s);
      }
      sets.add(s);
    }
    for (final (i, c) in delta.sets.indexed) {
      final s = sets[i];
      if (c.full) {
        s._clearKeys();
        structClock++;
        sharedStructClock++;
        _keyMarks?.markAll();
      }
      final tail = c.tail ?? c.count;
      var at = c.first;
      // A set that the backing reads in place keeps only its values of the
      // object form, which the delta brings whole, except while the check
      // compares them all.
      final b = backing;
      final kept = b == null || _checkReads || s._backedIn(b) == 0;
      for (var j = 0; j < c.count; j++) {
        final k = bits[at], head = bits[at + 1];
        final form = head & 0xFFFFFFFF;
        _touch(k, s);
        final removed = form == _removedForm;
        if (removed || j >= tail) s._dropKey(k);
        if (removed) {
          at += 2;
          continue;
        }
        final next = at + 2 + _formWords(form);
        if (kept || form == _formObject) {
          s._putKey(k, words.value(delta, bits, floats, at, head, object));
        }
        if (form == _formObject) object++;
        at = next;
      }
      if (c.parents case final ps?) {
        structClock++;
        sharedStructClock++;
        _keyMarks?.markAll();
        for (final p in s.parents) {
          p._children.remove(s);
        }
        s.parents
          ..clear()
          ..addAll([for (final id in ps) _byId[id]!]);
        s._writeParents();
        for (final p in s.parents) {
          p._children.add(s);
        }
      }
      if (c.writeTarget case final t?) {
        s._setTarget(t == 0 ? null : _byId[t]);
      }
      if (c.flags case final f?) s._flags = f;
      s._bump();
    }
  }

  /// Takes a frame's changes from the published store that [backing] reads
  /// in place of a delta: the keys written mark and count, a structure move
  /// marks every key, and the changed sets that this store has made become
  /// [applied]. A replica that takes them applies no delta.
  void applyTables(PropTables? t) {
    final b = backing;
    if (t == null || b == null || identical(t, _tablesApplied)) {
      _applied = const [];
      return;
    }
    _tablesApplied = t;
    appliesDelta = false;
    if (t.structMoved || t.descriptor != null) {
      structClock++;
      sharedStructClock++;
      _keyMarks?.markAll();
    }
    final marked = t.marked;
    // The inherited answers of the sets that the store does not read in
    // place go with any write.
    if (marked.isNotEmpty) structClock++;
    for (var i = 0; i < marked.length; i++) {
      final crc = marked[i];
      _keyMarks?.mark(crc);
      _watched[crc]?.count++;
    }
    if (t.changed.isEmpty) {
      _applied = const [];
      return;
    }
    // alloc: a frame that changed sets
    final sets = _applied = <PropSet>[];
    for (final e in t.changed) {
      final key = e < b.keyOf.length ? b.keyOf[e] : null;
      if (key == null) continue;
      if (_sets[key] case final s?) sets.add(s);
    }
  }

  PropTables? _tablesApplied;

  /// False once this replica takes its changes as tables ([applyTables]):
  /// its sets then keep no values that the published store holds.
  bool appliesDelta = true;

  /// The sets that the last [applyDelta] changed, in the delta's order.
  List<PropSet> get applied => _applied;
  List<PropSet> _applied = const [];

  /// A replica set made from a delta (the runtime marks agent sets layered).
  void Function(PropSet set)? onReplicated;

  /// True for a container value that holds, itself or within, a container
  /// that another object is keyed by, such as the set of an embedded
  /// PropertySet value. A snapshot writes such a value whole with the keys
  /// of its set.
  bool Function(Object value)? snapWritesValue;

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
  /// instead (perf: building a new agent's set, which every new view
  /// does, would make the world rescan every agent's Location Info).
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
  /// (the world's Location Info scan, as the exe's key callback).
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

  /// The changes of the keys by key, kept from the first call on.
  // alloc: once per store, at its first reader
  KeyMarks get keyMarks => _keyMarks ??= KeyMarks();
  KeyMarks? _keyMarks;

  void _touch(int crc, PropSet set) {
    set._forget(crc);
    _keyMarks?.mark(crc);
    if (_rows.tablesOn) _rows.noteTouched(crc);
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
    if (written == null) return const {};
    final out = Set<PropSet>.identity();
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
    // (PropertySet::GetHandle): the inheriting copy of the parent prop's
    // embedded set for the same key (MakeKeyLocal's pattern) [INF].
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

  /// A set no name reaches (an embedded PropertySet value's). A [local] one
  /// goes to the replicas only once a sent set references it: a save
  /// bundle's copy of a runtime set, which only the game's saves and loads
  /// read, would otherwise stay in every replica for good.
  PropSet detached(String name, {bool local = false}) =>
      PropSet._(this, name, null, local);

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
  PropSet named(String name) {
    final lower = name.toLowerCase();
    final key = 'runtime:$lower';
    return _sets[key] ??= PropSet._(this, lower, key);
  }

  /// The named runtime set [name] once [named] has made it, else null.
  PropSet? namedOrNull(String name) => _sets['runtime:${name.toLowerCase()}'];

  /// An agent's own set (created on demand; the session fills it).
  PropSet agent(String name) {
    final key = 'agent:${name.toLowerCase()}';
    return _sets[key] ??= PropSet._(this, key, key);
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

  /// The flush: the counter advances; each queued set runs its
  /// dirty records' callbacks in insertion order, up to 10 rounds while
  /// re-dirtied; sets queued meanwhile run in this flush. [run] gets the set,
  /// the key and the callback. [count] false continues the flush just run
  /// (the counter stays), for work the session runs at its end.
  void flush(
    void Function(PropSet set, int key, Object fn) run, {
    bool count = true,
  }) {
    if (count) counter++;
    var budget = 150 * (_pending.isEmpty ? 1 : _pending.length);
    while (_pending.isNotEmpty && budget-- > 0) {
      final s = _pending.removeFirst();
      _queued.remove(s);
      for (var round = 0; round < 10; round++) {
        // The round's dirty records, taken before any callback runs.
        final base = _cbKeys.length;
        _gatherDirty = true;
        s._records.forEach(_gather_);
        final end = _cbKeys.length;
        if (end == base) break;
        try {
          for (var i = base; i < end; i++) {
            final r = _cbRecords[i];
            r.dirty = false;
            _runRecord(s, _cbKeys[i], r, run);
          }
        } finally {
          _cbKeys.length = base;
          _cbRecords.length = base;
        }
      }
    }
  }

  /// The records of a flush's round with their keys, and the callbacks of a
  /// record as they were when it ran. A flush that a callback starts uses
  /// the room above its caller's and gives it back before it returns.
  final _cbKeys = KeptList<int>();
  final _cbRecords = KeptList<_Record>();
  final _cbFns = KeptList<Object>();

  /// [_gather_] takes only dirty records when set.
  bool _gatherDirty = false;
  late final _gather_ = _gather;

  void _gather(int key, _Record r) {
    if (_gatherDirty && !r.dirty) return;
    _cbKeys.add(key);
    _cbRecords.add(r);
  }

  /// Runs [r]'s callbacks as they are now. A callback that a callback adds
  /// or removes changes the next run.
  void _runRecord(
    PropSet s,
    int key,
    _Record r,
    void Function(PropSet set, int key, Object fn) run,
  ) {
    final fns = _cbFns, base = fns.length;
    fns.addAll(r.fns);
    final end = fns.length;
    try {
      for (var i = base; i < end; i++) {
        run(s, key, fns[i]);
      }
    } finally {
      fns.length = base;
    }
  }

  /// `PropProcessCallbacks(set)`: [s]'s dirty records run now (children
  /// stay queued for the next flush).
  void flushSet(PropSet s, void Function(PropSet set, int key, Object fn) run) {
    // Every record at the call, each run when it is dirty as it comes.
    final base = _cbKeys.length;
    _gatherDirty = false;
    s._records.forEach(_gather_);
    final end = _cbKeys.length;
    try {
      for (var i = base; i < end; i++) {
        final r = _cbRecords[i];
        if (!r.dirty) continue;
        r.dirty = false;
        _runRecord(s, _cbKeys[i], r, run);
      }
    } finally {
      _cbKeys.length = base;
      _cbRecords.length = base;
    }
  }

  /// `PropProcessCallbacks(set, 1)`: [flushSet] for [s] and every set that
  /// inherits from it, so a key written into a parent runs its children's
  /// callbacks now (Scene::RestoreAgent's Location Info reaches the agent
  /// props' handler inside the call) [INF reading of flag 1].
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
    _runRecord(s, crc, r, run);
  }

  /// A key Symbol from 16 hex digits.
  static int parseKey(String hex) =>
      (int.parse(hex.substring(0, 8), radix: 16) << 32) |
      int.parse(hex.substring(8), radix: 16);
}
