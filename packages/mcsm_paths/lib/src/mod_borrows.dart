import 'package:yaml/yaml.dart';

import 'player_mods.dart';

/// A mistake in a mod's `borrow.yml`, in plain words.
final class ModBorrowsError implements Exception {
  const ModBorrowsError(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Something that an episode uses and that only another episode of its season
/// has, a record of a mod's `borrow.yml` (docs/modding.md, "Borrow").
final class Borrow {
  const Borrow({
    required this.from,
    this.files = const {},
    this.lines = const {},
    this.bank,
    this.events = const {},
    this.textures = const {},
  });

  /// The other episode, such as `ep105`, in lower case.
  final String from;

  /// The paths of files in the game folder in lower case.
  final Set<String> files;

  /// The numbers of the voice lines that take their text from the language
  /// files in [files]. The episode does not read these files otherwise.
  final Set<int> lines;

  /// The names of textures that take the place of the episode's own, in lower
  /// case and without the extension.
  final Set<String> textures;

  /// The bank of sounds, or null for a record without one.
  final String? bank;

  /// The events that the episode uses from [bank].
  final Set<String> events;
}

// alloc-cold: once per slice with a mod that has the file.
/// Reads the text of a `borrow.yml`. Throws a [ModBorrowsError] for a mistake.
List<Borrow> readModBorrows(String text) {
  const file = PlayerMods.borrowFile;
  final Object? y;
  try {
    y = loadYaml(text);
  } on YamlException catch (e) {
    final line = e.span?.start.line;
    throw ModBorrowsError(
      'Its $file has a mistake'
      '${line == null ? '' : ' in line ${line + 1}'}: ${e.message}',
    );
  }
  if (y == null) return const [];
  if (y is! List) throw const ModBorrowsError('Its $file is not a list.');
  return List.unmodifiable([for (final (i, r) in y.indexed) _borrow(r, i + 1)]);
}

const _keys = {
  'from', 'files', 'lines', 'bank', 'events', 'textures', 'reason', //
};

Borrow _borrow(Object? r, int number) {
  Never fail(String what) => throw ModBorrowsError(
    'Its ${PlayerMods.borrowFile} has a mistake in record $number: $what',
  );
  if (r is! Map) fail('it is not a record.');
  for (final k in r.keys) {
    if (!_keys.contains(k)) fail('it has an unknown "$k".');
  }
  final from = r['from'];
  if (from is! String || !PlayerMods.idForm.hasMatch(from.toLowerCase())) {
    fail('its "from" is not the name of an episode.');
  }
  Set<String> texts(String key) => switch (r[key]) {
    null => const {},
    final List l when l.isNotEmpty && l.every((e) => e is String) => {
      for (final e in l) e as String,
    },
    _ => fail('its "$key" is not a list of texts.'),
  };
  final files = texts('files'), events = texts('events');
  final textures = texts('textures');
  final lines = switch (r['lines']) {
    null => const <int>{},
    final List l when l.isNotEmpty && l.every((e) => e is int) => {
      for (final e in l) e as int,
    },
    _ => fail('its "lines" is not a list of numbers.'),
  };
  if (lines.isNotEmpty && files.isEmpty) {
    fail('its "lines" need the "files" that have their text.');
  }
  final bank = r['bank'];
  if (bank != null && '$bank'.contains(RegExp(r'[/\\]|\.\.'))) {
    fail('its "bank" is not the name of a bank.');
  }
  for (final f in files) {
    if (f.contains(r'\') || f.startsWith('/') || f.split('/').contains('..')) {
      fail('"$f" is no path in the game folder.');
    }
  }
  for (final t in textures) {
    if (t.contains(RegExp(r'[/\\]|\.'))) {
      fail('"$t" is not the name of a texture without its extension.');
    }
  }
  if ([files.isEmpty, bank == null, textures.isEmpty].where((e) => !e).length !=
      1) {
    fail(
      'it has the "files", the "bank" or the "textures" that the episode uses.',
    );
  }
  if ((bank == null) != events.isEmpty) {
    fail('a "bank" goes with the "events" that the episode uses.');
  }
  return Borrow(
    from: from.toLowerCase(),
    files: {for (final f in files) f.toLowerCase()},
    lines: lines,
    bank: bank == null ? null : '$bank',
    events: events,
    textures: {for (final t in textures) t.toLowerCase()},
  );
}
