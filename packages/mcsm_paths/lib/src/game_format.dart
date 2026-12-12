import 'slashed.dart';
import 'slice_files.dart';

/// The format of the files that the current slicer and cook write, which
/// each overlay of the game folder records as `format:` in its
/// `metadata.yml`. A change of their output raises it by one, with a
/// migration of the tools' registry from the format before.
const gameFormat = 7;

/// The oldest format whose overlays a reader of [gameFormat] reads as they
/// are: the steps after it change no file that a reader reads, or only
/// files that the reader reads in either form, as a mark that rewrites
/// `metadata.yml` alone or S1's recook of its pools. `mcsm game update`
/// still brings such an overlay to [gameFormat].
const readsFrom = 6;

/// The first format whose overlays record the content of the overlays
/// beneath them (`base:` and `contents:`).
const baseRecordFormat = 3;

/// The record of the files that an overlay reads from the overlays beneath
/// it, with their CRC-32 and size. The tools keep it a loose file of a
/// packed overlay.
const baseRecordFile = 'cooked/base.json';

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

  /// It was made over other files of an overlay beneath it than this game
  /// folder holds, as an episode copied from another computer. `mcsm game
  /// update` makes it again over this folder's season.
  foreign,
}

/// The overlays of the game folder by name, such as `s1`, whose files a
/// tool that this process runs writes. [overlayProblem] gives them
/// [OverlayFit.busy].
final busyOverlays = <String>{};

/// The fit of the overlay whose `metadata.yml` is [meta] for a reader of
/// the format [reads]. An overlay of a newer format is readable while its
/// `compatible:` is at most [reads]. An older one is readable from [from],
/// [readsFrom] for a reader of [gameFormat].
OverlayFit overlayFit(Map? meta, {int reads = gameFormat, int? from}) {
  if (migratingTo(meta) != null) return OverlayFit.migrating;
  final format = overlayFormat(meta);
  if (format < (from ?? (reads == gameFormat ? readsFrom : reads))) {
    return OverlayFit.older;
  }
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
    if (!madeOverBeneath(game, name, meta)) {
      return (fit: OverlayFit.foreign, overlay: name);
    }
    return null;
  }

  return walk(baseNameOf(path));
}

/// The content id that the `metadata.yml` [meta] of an overlay that others
/// depend on records as `contents:`, or null.
String? contentsOf(Map? meta) => switch (meta?['contents']) {
  final String s => s,
  _ => null,
};

/// The content ids of the overlays beneath it that the `metadata.yml`
/// [meta] records as `base:`, by overlay name. Empty without the key.
Map<String, String> baseOf(Map? meta) => switch (meta?['base']) {
  final Map m => {
    for (final MapEntry(:key, :value) in m.entries) '$key': '$value',
  },
  _ => const {},
};

/// Whether the Metal bundles of the overlay of the `metadata.yml` [meta]
/// carry Metal libraries (`metal:`). Null for an overlay without Metal
/// bundles or without the record.
bool? metalOf(Map? meta) => switch (meta?['metal']) {
  final bool b => b,
  _ => null,
};

/// The overlays beneath the overlay [name] of the game folder [game], to any
/// depth, nearest first.
List<String> overlaysBeneath(String game, String name) {
  final out = <String>[];
  void walk(String n) {
    for (final d in SliceOverlays.dependenciesOf(
      SliceOverlays.metadataOf('$game/$n'),
    )) {
      if (out.contains(d)) continue;
      out.add(d);
      walk(d);
    }
  }

  walk(name);
  return out;
}

/// Whether the overlay [name] of [game] with the `metadata.yml` [meta] was
/// made over the files that the overlays beneath it hold now. Its `base:`
/// then holds the `contents:` of each of them. An overlay below
/// [baseRecordFormat] or without dependencies records none and passes.
bool madeOverBeneath(String game, String name, Map? meta) {
  if (overlayFormat(meta) < baseRecordFormat) return true;
  final beneath = overlaysBeneath(game, name);
  if (beneath.isEmpty) return true;
  final base = baseOf(meta);
  for (final b in beneath) {
    final id = contentsOf(SliceOverlays.metadataOf('$game/$b'));
    if (id == null || base[b] != id) return false;
  }
  return true;
}
