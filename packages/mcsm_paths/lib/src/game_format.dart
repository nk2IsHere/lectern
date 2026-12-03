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

/// The oldest format whose readers read the files of the `metadata.yml`
/// [meta]: its `compatible:`, else its format. A migration that a reader of
/// the format before it still reads leaves `compatible:` where it was.
int compatibleFormat(Map? meta) => switch (meta?['compatible']) {
  final int f => f,
  final String s => int.tryParse(s) ?? overlayFormat(meta),
  _ => overlayFormat(meta),
};

/// The state of an overlay for a reader of one format.
enum OverlayFit {
  /// The reader reads its files.
  readable,

  /// Its files are of a format below the reader's. `mcsm game update`
  /// migrates it.
  older,

  /// A migration of it did not finish. `mcsm game update` runs it again.
  migrating,

  /// Its files are of a newer format that the reader does not read.
  newer,
}

/// The fit of the overlay whose `metadata.yml` is [meta] for a reader of
/// the format [reads]. An overlay of a newer format is readable while its
/// `compatible:` is at most [reads].
OverlayFit overlayFit(Map? meta, {int reads = gameFormat}) {
  if (migratingTo(meta) != null) return OverlayFit.migrating;
  final format = overlayFormat(meta);
  if (format < reads) return OverlayFit.older;
  if (format > reads && compatibleFormat(meta) > reads) {
    return OverlayFit.newer;
  }
  return OverlayFit.readable;
}
