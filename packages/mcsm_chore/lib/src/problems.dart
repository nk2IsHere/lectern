import 'dart:collection';

/// The chore engine's data problems: a set (each reported once) that tells
/// [onAdd] about each new one, so the game's run log can warn as it happens.
class ProblemSet extends SetBase<String> {
  final _set = <String>{};

  /// Called with each problem the first time it is added.
  void Function(String problem)? onAdd;

  /// Whether [problem] says a clip the game plays isn't in the slice: a
  /// skeleton's clip, a prop clip, a lipsync or a look-at axis clip.
  static bool isMissingClip(String problem) =>
      problem.startsWith('no clip ') ||
      problem.startsWith('no prop clip ') ||
      problem.startsWith('no lipsync ') ||
      problem.startsWith('no look-at axis clip ');

  @override
  bool add(String value) {
    if (!_set.add(value)) return false;
    onAdd?.call(value);
    return true;
  }

  /// Puts back a problem a snapshot held (no [onAdd]: it was reported).
  void restore(String problem) => _set.add(problem);

  @override
  bool contains(Object? element) => _set.contains(element);

  @override
  String? lookup(Object? element) => _set.lookup(element);

  @override
  bool remove(Object? value) => _set.remove(value);

  @override
  Iterator<String> get iterator => _set.iterator;

  @override
  int get length => _set.length;

  @override
  Set<String> toSet() => {..._set};
}
