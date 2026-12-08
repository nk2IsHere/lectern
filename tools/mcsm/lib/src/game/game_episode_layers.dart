// The variant layers in `mcsm game update` (the variant layers design in
// docs/superpowers/specs). At rest an episode with options is split into its
// base and a layer per option. A run that writes a season's episodes folds
// them back first, each layer whole on the season, and splits them again at
// its end.

import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';

import 'game_layers.dart';
import 'game_metadata.dart';
import 'game_run_slices.dart';

/// The overlays of one episode with options in a game folder: the declared
/// [slice], its [base] (the slice's name), the [options] whose overlay
/// exists, each with the overlay that holds its files now, whether the base
/// exists as the base that a split made ([hasBase]) and whether every
/// option's layer lies on it ([split]).
typedef EpisodeLayers = ({
  DeclaredSlice slice,
  String base,
  List<SplitOption> options,
  bool hasBase,
  bool split,
});

/// The overlays of the episode [slice] of [d] in [game], or null for a slice
/// without options. The default option's files are in the folder [base] of
/// the layout before layers when its layer is missing and that folder is
/// playable.
EpisodeLayers? episodeLayers(String game, Declarations d, DeclaredSlice slice) {
  if (slice.variants.isEmpty) return null;
  final base = slice.name;
  final at = '$game/$base';
  final hasBase = SliceOverlays.isBase(at);
  final before = !hasBase && SliceOverlays.playable(at);
  final def = d.defaultOf(slice.variants.first);
  final options = <SplitOption>[];
  for (final (o, layer) in [
    (def, d.playableOf(slice)),
    for (final x in d.optionOverlays(slice)) (x.option, x.overlay),
  ]) {
    if (SliceOverlays.metadataOf('$game/$layer') != null) {
      options.add((option: o.option, from: layer, layer: layer));
    } else if (o == def && before) {
      options.add((option: o.option, from: base, layer: layer));
    }
  }
  final split =
      hasBase &&
      options.every(
        (o) => SliceOverlays.dependenciesOf(
          SliceOverlays.metadataOf('$game/${o.from}'),
        ).contains(base),
      );
  return (
    slice: slice,
    base: base,
    options: options,
    hasBase: hasBase,
    split: split,
  );
}

/// The episodes with options of [d] in [game] of the seasons [seasons], of
/// [only] when given: an episode whose base or a layer [only] holds.
List<EpisodeLayers> gameEpisodeLayers(
  String game,
  Declarations d, {
  required Iterable<String> seasons,
  Set<String>? only,
}) => [
  for (final s in d.slices)
    if (seasons.contains(s.season))
      if (episodeLayers(game, d, s) case final e?)
        if (only == null ||
            only.contains(e.base) ||
            d.layersOfBase(e.base).any(only.contains))
          e,
];

/// True when [e] holds an option whose files are not in its layer on its
/// base. An episode of folder overlays stays folded: the split copies the
/// archives' entries.
bool needsSplit(String game, EpisodeLayers e) =>
    !e.split &&
    e.options.isNotEmpty &&
    e.options.every((o) => PackedLayer.packedAt('$game/${o.from}'));

/// The step of an episode's `provenance:` for [what], with no commit: the
/// files stay those that the last made step made.
MadeStep layerStep(String what) => (
  at: null,
  step:
      '${DateTime.now().toUtc().toIso8601String().substring(0, 10)}: $what '
      '(mcsm game update)',
);

/// Folds the base of each of [episodes] back into its layers
/// ([foldLayers]) with a line to [out] each.
void foldEpisodes(
  String game,
  List<EpisodeLayers> episodes, {
  required StringSink out,
}) {
  for (final e in episodes) {
    if (!e.hasBase) continue;
    final layers = foldLayers(
      game,
      e.base,
      step: layerStep('folded with its base ${e.base}'),
    );
    out.writeln('${e.base}: folded into ${layers.join(', ')}');
  }
}

/// Splits the episode [e] of [d] in [game] into its base and layers
/// ([splitLayers]), its base folded back first when a layer does not lie
/// on it. Returns false with a line to [out] when the split stopped.
bool splitEpisode(
  String game,
  Declarations d,
  EpisodeLayers e, {
  required StringSink out,
}) {
  try {
    var now = e;
    if (now.hasBase) {
      foldEpisodes(game, [now], out: out);
      SliceOverlays.forgetAll();
      now = episodeLayers(game, d, now.slice)!;
    }
    splitLayers(
      game,
      now.base,
      now.options,
      step: layerStep('split into its base and layers'),
    );
    out.writeln(
      '${now.base}: split into its base and '
      '${now.options.map((o) => o.layer).join(', ')}',
    );
    return true;
  } on Object catch (x) {
    out.writeln(
      '${e.base}: the split stopped ($x); it runs again at the next update',
    );
    return false;
  } finally {
    SliceOverlays.forgetAll();
  }
}

/// The layers of [options] of the episodes of [d] in [game] of the seasons
/// [seasons] that exist, of [only] when given. Fails for a default option,
/// whose layer each episode keeps.
List<String> layersToRemove(
  String game,
  Declarations d,
  Set<String> options, {
  required Iterable<String> seasons,
  Set<String>? only,
}) {
  for (final o in d.options) {
    if (o.isDefault && options.contains(o.option)) {
      throw ArgumentError(
        'the option ${o.option} is the default of ${o.variant}: every '
        'episode keeps its layer',
      );
    }
  }
  return [
    for (final e in gameEpisodeLayers(game, d, seasons: seasons, only: only))
      for (final (:overlay, :option) in d.optionOverlays(e.slice))
        if (options.contains(option.option) &&
            Directory('$game/$overlay').existsSync())
          overlay,
  ];
}

/// Splits each episode of [d] in [game] of [seasons], of [only] when given,
/// that [needsSplit] ([splitEpisode]), after [progress] with its base and
/// whether [planned] holds it. Once one is split, the records of the runs
/// under [runs] move to the layers ([moveRunSlices]). Returns the count of
/// splits that stopped.
int splitAll(
  String game,
  Declarations d, {
  required Iterable<String> seasons,
  Set<String>? only,
  required Set<String> planned,
  required String runs,
  required StringSink out,
  required void Function(String base, bool planned) progress,
}) {
  SliceOverlays.forgetAll();
  var failed = 0, split = false;
  for (final e in gameEpisodeLayers(game, d, seasons: seasons, only: only)) {
    if (!needsSplit(game, e)) continue;
    progress(e.base, planned.contains(e.base));
    if (splitEpisode(game, d, e, out: out)) {
      split = true;
    } else {
      failed++;
    }
  }
  if (split) {
    final n = moveRunSlices(runs, d);
    if (n > 0) out.writeln("runs: $n records name the episodes' layers");
  }
  return failed;
}
