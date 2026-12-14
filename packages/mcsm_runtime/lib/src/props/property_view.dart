import 'dart:async';

import 'package:mcsm_chore/mcsm_chore.dart' show symbolKey;
import 'package:prismarine_kept/prismarine_kept.dart';
import 'package:prismarine_snap/prismarine_snap.dart';

import 'property_store.dart';

final _keys = <String, int>{};

bool _isHexKey(String s) {
  if (s.length != 16) return false;
  for (var i = 0; i < 16; i++) {
    final c = s.codeUnitAt(i);
    if (!((c >= 0x30 && c <= 0x39) || (c >= 0x61 && c <= 0x66))) return false;
  }
  return true;
}

/// A key name (or 16 lowercase hex digits) as its Symbol, memoised (the
/// look and the binding look up the same names every frame).
int keyOf(String name) => _keys[name] ??= _isHexKey(name)
    ? PropertyStore.parseKey(name)
    : symbolKey(name);

/// One agent's properties by key name: a view over its [PropSet] (own keys,
/// then its props). Chore output is applied as AnimationManager does
/// (written when it differs from the current value); direct writes create the
/// key when nothing defines it.
class PropertyView {
  PropertyView(this.agent, this.set, this._onChange, {this.transient});

  /// The scene agent's own name.
  final String agent;
  final PropSet set;

  /// The agent's transient props E (agent+0x5c), read before the runtime
  /// props: transient chore values live here while chores drive them.
  final PropSet? transient;

  /// The keys transient chore values hold in [transient] (crc → name).
  final _held = <int, String>{};
  final void Function(String agent, String key, Object? value) _onChange;
  final _changes = StreamController<(String, Object?)>.broadcast(sync: true);

  Stream<(String, Object?)> get changes => _changes.stream;

  /// A snapshot of the keys transient chore values hold.
  void snapWrite(SnapWriter w) => w.map(_held, w.int_, w.str);
  void snapRead(SnapReader r) => r.mapInto(_held, r.int_, r.str);

  Object? operator [](String key) => set.get(keyOf(key))?.value;

  void operator []=(String key, Object? value) {
    final crc = keyOf(key);
    final before = set.get(crc);
    if (before == null) {
      set.applyChoreValue(crc, value);
    } else {
      set.set(crc, value);
    }
    _notify(key, before, crc);
  }

  bool has(String key) => set.has(keyOf(key));

  void _notify(String key, PropValue? before, int crc) {
    final after = set.get(crc);
    if (after == null) return;
    if (before != null && propEquals(after.type, before.value, after.value)) {
      return;
    }
    // A broadcast stream drops an event that no one listens to.
    if (_changes.hasListener) _changes.add((key, after.value));
    _onChange(agent, key, after.value);
  }

  /// AddAnimation's registration of a played chore agent's transient
  /// values (MakeKeyLocal on E): a key E doesn't hold yet becomes E's own
  /// with the value it inherits (R's, read before the Location Info capture
  /// writes R), with no equality guard, so its key callbacks run at the next
  /// flush with that value. Keys the agent's props don't define are skipped
  /// (see formats/telltale/engine-api/properties.md, "A played chore's
  /// transient keys become E's own at once").
  void holdAtPlay(Iterable<String> keys) {
    final e = transient;
    if (e == null) return;
    for (final key in keys) {
      final crc = keyOf(key);
      if (e.own(crc) != null) {
        _held[crc] ??= key;
        continue;
      }
      final cur = set.get(crc);
      if (cur == null) continue;
      e.forceLocal(crc, cur.type, _copy(cur.value));
      _held[crc] = key;
    }
  }

  /// A copy of a property value's containers, so E's key shares no list or
  /// map with R's (property values are replaced whole, but a snapshot keeps
  /// object identity).
  static Object? _copy(Object? v) => switch (v) {
    final Map m => {for (final e in m.entries) e.key: _copy(e.value)},
    final List l => [for (final x in l) _copy(x)],
    _ => v,
  };

  /// The removal of a chore that held [keys] (names) in E, none of them
  /// registered by a chore still playing: each leaves E now, with a
  /// notification, so its key callbacks run at the next flush.
  void releaseHeld(Iterable<String> keys) {
    final e = transient;
    if (e == null) return;
    for (final key in keys) {
      final crc = keyOf(key);
      final name = _held.remove(crc);
      if (name == null) continue;
      final before = set.get(crc);
      e.removeKey(crc);
      _notify(name, before, crc);
    }
  }

  /// This frame's chore output (AnimationManager, frame step 16): persistent
  /// values go into the runtime props and stay; [transientProps] go into the
  /// transient props E, and a key no chore drives any more is removed from E
  /// (with a notification), so the runtime value shows again (see
  /// formats/telltale/engine-api/properties.md, "Chore-written values").
  ///
  /// [held]: transient keys a playing chore registered that give no value this
  /// frame; E holds R's live value for them (step 16 writes the base, R with
  /// parents, when the mixed contribution is 0), only for keys the agent's
  /// props define (AddAnimation skips the others), so their removal at the
  /// chore's end fires the callbacks.
  final _driven = KeptSet<int>();

  late final _applyOne_ = _applyOne;
  late final _transientOne_ = _transientOne;
  late final _heldOne_ = _heldOne;

  void _applyOne(String key, Object? value) {
    final crc = keyOf(key);
    final before = set.get(crc);
    set.applyChoreValue(crc, value);
    _notify(key, before, crc);
  }

  void _transientOne(String key, Object? value) {
    final crc = keyOf(key);
    _driven.add(crc);
    _held[crc] = key;
    final before = set.get(crc);
    transient!.setLocal(crc, before?.type ?? inferPropType(value), value);
    _notify(key, before, crc);
  }

  void _heldOne(String key) {
    final crc = keyOf(key);
    final before = set.get(crc);
    if (before == null) return;
    final base = set.endTarget.get(crc);
    if (base == null) return;
    _driven.add(crc);
    _held[crc] = key;
    transient!.setLocal(crc, base.type, base.value);
    _notify(key, before, crc);
  }

  void applyChoreOutput(
    Map<String, Object?> props, [
    Map<String, Object?> transientProps = const {},
    Set<String> held = const {},
  ]) {
    // By key, not by entry (no MapEntry per key) nor forEach (whose
    // closures captured locals: a context every call; perf); an empty map
    // not walked (the walk made two iterator objects).
    // By forEach through tear-offs made once (perf: a key iterator per
    // map walked).
    if (props.isNotEmpty) props.forEach(_applyOne_);
    final e = transient;
    if (e == null) {
      if (transientProps.isNotEmpty) applyChoreOutput(transientProps);
      return;
    }
    if (transientProps.isEmpty && held.isEmpty && _held.isEmpty) return;
    // Kept per view (perf: a set per agent a frame).
    final driven = _driven..clear();
    if (transientProps.isNotEmpty) transientProps.forEach(_transientOne_);
    if (held.isNotEmpty) held.forEach(_heldOne_);
    // Every driven key is held: only more held than driven leaves a key
    // to remove (perf: a copy of the held keys each frame).
    if (_held.length == driven.length) return;
    for (final crc in [..._held.keys]) {
      if (driven.contains(crc)) continue;
      final key = _held.remove(crc)!;
      final before = set.get(crc);
      e.removeKey(crc);
      _notify(key, before, crc);
    }
  }
}
