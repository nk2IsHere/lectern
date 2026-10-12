import 'dart:async';

import 'package:mcsm_chore/mcsm_chore.dart' show symbolOf;

import 'property_store.dart';

/// A key name (or 16 hex digits) as its Symbol.
int keyOf(String name) {
  final hex = RegExp(r'^[0-9a-f]{16}$').hasMatch(name) ? name : symbolOf(name);
  return PropertyStore.parseKey(hex);
}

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
    _changes.add((key, after.value));
    _onChange(agent, key, after.value);
  }

  /// This frame's chore output (AnimationManager, frame step 16):
  /// persistent values go into the runtime props and stay; [transientProps]
  /// go into the transient props E, and a key no chore drives any more is
  /// removed from E (with a notification), so the runtime value shows again
  /// (REPORT-property-restore Q1–Q2).
  void applyChoreOutput(
    Map<String, Object?> props, [
    Map<String, Object?> transientProps = const {},
  ]) {
    for (final MapEntry(:key, :value) in props.entries) {
      final crc = keyOf(key);
      final before = set.get(crc);
      set.applyChoreValue(crc, value);
      _notify(key, before, crc);
    }
    final e = transient;
    if (e == null) {
      if (transientProps.isNotEmpty) applyChoreOutput(transientProps);
      return;
    }
    final driven = <int>{};
    for (final MapEntry(:key, :value) in transientProps.entries) {
      final crc = keyOf(key);
      driven.add(crc);
      _held[crc] = key;
      final before = set.get(crc);
      e.setLocal(crc, before?.type ?? inferPropType(value), value);
      _notify(key, before, crc);
    }
    for (final crc in [..._held.keys]) {
      if (driven.contains(crc)) continue;
      final key = _held.remove(crc)!;
      final before = set.get(crc);
      e.removeKey(crc);
      _notify(key, before, crc);
    }
  }
}
