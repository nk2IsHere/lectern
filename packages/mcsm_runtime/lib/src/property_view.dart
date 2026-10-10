import 'dart:async';

/// One agent's properties at runtime: an overlay over the scene's `.prop`
/// keys (the manifest's `keys`). Chore output lands in the overlay when it
/// changes and persists after the chore stops (REPORT-scenario open question 4,
/// ruled: persist); a direct write holds until the chore's value changes.
class PropertyView {
  PropertyView(this.agent, this._base, this._onChange);

  /// The scene agent's own name.
  final String agent;
  final Map<String, Object?> _base;
  final void Function(String agent, String key, Object? value) _onChange;
  final _overlay = <String, Object?>{};
  final _lastChore = <String, Object?>{};
  final _changes = StreamController<(String, Object?)>.broadcast(sync: true);

  Stream<(String, Object?)> get changes => _changes.stream;

  Object? operator [](String key) =>
      _overlay.containsKey(key) ? _overlay[key] : _base[key];

  void operator []=(String key, Object? value) => _set(key, value);

  bool has(String key) => _overlay.containsKey(key) || _base.containsKey(key);

  void _set(String key, Object? value) {
    if (_overlay.containsKey(key) && _overlay[key] == value) return;
    _overlay[key] = value;
    _changes.add((key, value));
    _onChange(agent, key, value);
  }

  /// This frame's chore output: keys whose chore value changed are written.
  void applyChoreOutput(Map<String, Object?> props) {
    for (final MapEntry(:key, :value) in props.entries) {
      if (_lastChore.containsKey(key) && _lastChore[key] == value) continue;
      _lastChore[key] = value;
      _set(key, value);
    }
  }
}
