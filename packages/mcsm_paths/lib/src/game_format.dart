import 'slashed.dart';
import 'slice_files.dart';

/// The format of the files that the current slicer and cook write, which
/// each overlay of the game folder records as `format:` in its
/// `metadata.yml`. A change of their output raises it by one, with a
/// migration of the tools' registry from the format before.
const gameFormat = 2;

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

/// True while the season of the `metadata.yml` [meta] waits for its
/// balance (`unbalanced: true`). `mcsm game update` writes it before it
/// makes an episode into the season and removes it once the season is
/// balanced.
bool seasonUnbalanced(Map? meta) => meta?['unbalanced'] == true;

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

  /// A tool that this process runs writes its files, such as the balance of
  /// a season. It plays again once the tool is done.
  busy,
}

/// The overlays of the game folder by name, such as `s1`, whose files a
/// tool that this process runs writes. [overlayProblem] gives them
/// [OverlayFit.busy].
final busyOverlays = <String>{};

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

/// An overlay that a reader does not read as it is, with its [fit] and its
/// [overlay] by name, the episode's own or one it depends on, such as `s1`.
typedef OverlayProblem = ({OverlayFit fit, String overlay});

/// Returns the first overlay of [path] and the overlays it depends on,
/// nearest first, whose files a reader of the format [reads] does not read
/// ([overlayFit]). Null when it reads them all.
OverlayProblem? overlayProblem(String path, {int reads = gameFormat}) {
  final game = folderOf(path);
  final seen = <String>{};
  OverlayProblem? walk(String name) {
    if (!seen.add(name)) return null;
    if (busyOverlays.contains(name)) {
      return (fit: OverlayFit.busy, overlay: name);
    }
    final meta = SliceOverlays.metadataOf('$game/$name');
    // A folder without `metadata.yml` is a slice of its own, outside the
    // game folder's formats.
    if (meta == null) return null;
    final fit = overlayFit(meta, reads: reads);
    if (fit != OverlayFit.readable) return (fit: fit, overlay: name);
    for (final d in SliceOverlays.dependenciesOf(meta)) {
      if (walk(d) case final p?) return p;
    }
    return null;
  }

  return walk(baseNameOf(path));
}
