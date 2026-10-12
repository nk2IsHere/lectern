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
  PropertyView(this.agent, this.set, this._onChange);

  /// The scene agent's own name.
  final String agent;
  final PropSet set;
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

  /// This frame's chore output for the keys the chores animate.
  void applyChoreOutput(Map<String, Object?> props) {
    for (final MapEntry(:key, :value) in props.entries) {
      final crc = keyOf(key);
      final before = set.get(crc);
      set.applyChoreValue(crc, value);
      _notify(key, before, crc);
    }
  }
}
