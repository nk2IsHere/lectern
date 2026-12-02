/// The format of the files that the current slicer and cook write, which
/// each overlay of the game folder records as `format:` in its
/// `metadata.yml`. A change of their output raises it by one, with a
/// migration of the tools' registry from the format before.
const gameFormat = 1;

/// The format that the `metadata.yml` [meta] records, 0 for one without
/// `format:` (an overlay made before formats were recorded).
int overlayFormat(Map? meta) => switch (meta?['format']) {
  final int f => f,
  final String s => int.tryParse(s) ?? 0,
  _ => 0,
};

/// The format that an unfinished migration of the `metadata.yml` [meta]
/// was taking its overlay to, or null when none was left unfinished.
int? migratingTo(Map? meta) => switch (meta?['migrating']) {
  final int f => f,
  final String s => int.tryParse(s),
  _ => null,
};
