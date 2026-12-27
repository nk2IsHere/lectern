import 'package:yaml/yaml.dart';

import 'player_mods.dart';

/// A mistake in a mod's `chores.yml`, in plain words.
final class ModChoresError implements Exception {
  const ModChoresError(this.message);
  final String message;
  @override
  String toString() => message;
}

/// A place in the form that `chores.yml` gives it. A part that is null stays
/// as the game has it.
typedef ChorePlace = ({List<double>? place, List<double>? turn});

/// Changes to the keys of one track in a chore of the game, a record of a
/// mod's `chores.yml` (docs/modding.md, "Chores").
final class ChoreChange {
  const ChoreChange({
    required this.mod,
    required this.chore,
    required this.track,
    required this.keys,
    this.only,
    this.resource,
    this.agent,
    this.reason = '',
  });

  /// The id of the mod.
  final String mod;

  /// The file of the chore in lower case.
  final String chore;

  /// The season, the episode or the layer of one Jesse that the record is
  /// for, in lower case. Null means every slice with the chore.
  final String? only;

  /// The file of the clip or of the nested chore in lower case, or null for
  /// the tracks that the chore gives [agent] itself.
  final String? resource;

  /// The agent in lower case, or null for every agent of [resource].
  final String? agent;

  /// The name of the track in lower case, such as `contribution`.
  final String track;
  final List<ChoreKeyChange> keys;
  final String reason;

  /// The track of a clip's or a nested chore's target place.
  static const target = 'target';
}

/// A change to the key that a track has at [at], or a new key there.
final class ChoreKeyChange {
  const ChoreKeyChange({
    required this.at,
    required this.was,
    this.to,
    this.now,
    this.tangent,
  });

  /// The key's time in seconds.
  final double at;

  /// The value that the key has in the game, a double, a bool, a String or a
  /// [ChorePlace]. Null makes a new key with [now] and [tangent].
  final Object? was;

  /// The key's new time, or null to keep [at].
  final double? to;

  /// The key's new value in the form of [was], or null to keep it.
  final Object? now;

  /// The key's new tangent mode, or null to keep it.
  final int? tangent;

  /// The tangent modes by their names in `chores.yml`.
  static const tangents = {'stepped': 1, 'linear': 2, 'smooth': 3, 'flat': 4};
}

// alloc-cold: once per slice with a mod that has the file.
/// Reads the text of the `chores.yml` of the mod [mod]. Throws a
/// [ModChoresError] for a mistake.
List<ChoreChange> readModChores(String text, {required String mod}) {
  const file = PlayerMods.choresFile;
  final Object? y;
  try {
    y = loadYaml(text);
  } on YamlException catch (e) {
    final line = e.span?.start.line;
    throw ModChoresError(
      'Its $file has a mistake'
      '${line == null ? '' : ' in line ${line + 1}'}: ${e.message}',
    );
  }
  if (y == null) return const [];
  if (y is! List) {
    throw const ModChoresError('Its $file is not a list of changes.');
  }
  return List.unmodifiable([
    for (final (i, r) in y.indexed) _change(r, i + 1, mod),
  ]);
}

const _fields = {
  'chore', 'for', 'clip', 'agent', 'track', 'keys', 'reason', //
};
const _keyFields = {'at', 'was', 'to', 'now', 'tangent'};

ChoreChange _change(Object? r, int number, String mod) {
  Never fail(String what) => throw ModChoresError(
    'Its ${PlayerMods.choresFile} has a mistake in change $number'
    '${r is Map && r['chore'] != null ? ' (${r['chore']})' : ''}: $what',
  );
  if (r is! Map) fail('it is not a record.');
  for (final k in r.keys) {
    if (!_fields.contains(k)) fail('it has an unknown "$k".');
  }
  String? text(String key) => switch (r[key]) {
    null => null,
    final String s when s.isNotEmpty => s.toLowerCase(),
    _ => fail('its "$key" is not a text.'),
  };
  final keys = r['keys'];
  if (keys is! List || keys.isEmpty) fail('it has no "keys".');
  final change = ChoreChange(
    mod: mod,
    chore: text('chore') ?? fail('it has no "chore".'),
    only: text('for'),
    resource: text('clip'),
    agent: text('agent'),
    track: text('track') ?? fail('it has no "track".'),
    reason: '${r['reason'] ?? ''}',
    keys: List.unmodifiable([for (final k in keys) _key(k, fail)]),
  );
  if (change.resource == null && change.agent == null) {
    fail('it has no "clip" and no "agent".');
  }
  return change;
}

ChoreKeyChange _key(Object? k, Never Function(String what) fail) {
  if (k is! Map) fail('a key is not a record.');
  for (final f in k.keys) {
    if (!_keyFields.contains(f)) fail('a key has an unknown "$f".');
  }
  double? number(String name) => switch (k[name]) {
    null => null,
    final num n when n.isFinite => n.toDouble(),
    _ => fail('the "$name" of a key is not a number.'),
  };
  final at = number('at') ?? fail('a key has no "at".');
  final was = _value(k['was'], fail), now = _value(k['now'], fail);
  if (was != null && now != null && !_sameForm(was, now)) {
    fail('the "was" and the "now" of the key at $at are of two kinds.');
  }
  final tangent = k['tangent'];
  if (tangent != null && !ChoreKeyChange.tangents.containsKey(tangent)) {
    fail(
      'the "tangent" of the key at $at is not '
      '${ChoreKeyChange.tangents.keys.join(', ')}.',
    );
  }
  final to = number('to');
  if (to == null && now == null && tangent == null) {
    fail('the key at $at has no "to", no "now" and no "tangent".');
  }
  if (was == null && (now == null || tangent == null || to != null)) {
    fail(
      'the key at $at has no "was". A new key has "now" and "tangent" alone.',
    );
  }
  if ((was, now) case (
    null,
    (:final place, :final turn),
  ) when place == null || turn == null) {
    fail('the new key at $at has no "place" or no "turn".');
  }
  return ChoreKeyChange(
    at: at,
    was: was,
    to: to,
    now: now,
    tangent: ChoreKeyChange.tangents[tangent],
  );
}

bool _sameForm(Object a, Object b) =>
    a is double && b is double ||
    a is bool && b is bool ||
    a is String && b is String ||
    a is ChorePlace && b is ChorePlace;

Object? _value(Object? v, Never Function(String what) fail) {
  switch (v) {
    case null || bool() || String():
      return v;
    case final num n when n.isFinite:
      return n.toDouble();
    case Map():
      List<double>? list(String name, int length) => switch (v[name]) {
        null => null,
        final List l
            when l.length == length && l.every((n) => n is num && n.isFinite) =>
          List.unmodifiable([for (final n in l) (n as num).toDouble()]),
        _ => fail('the "$name" of a place is not a list of $length numbers.'),
      };
      final ChorePlace p = (place: list('place', 3), turn: list('turn', 4));
      if (p.place == null && p.turn == null || v.length > 2) {
        fail('a place has the keys "place" and "turn".');
      }
      return p;
    default:
      fail('the value $v is no number, bool, text or place.');
  }
}
