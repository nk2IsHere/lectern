// The setup's facts from the declarations of the base game and the mods:
// the seasons by their place in the order of the seasons, their episodes,
// the options that make an overlay of each episode beside its own and the
// measured estimates (the design of game content from data in
// docs/superpowers/specs).
import 'package:mcsm_paths/mcsm_paths.dart';

Declarations get _d => gameDeclarations();

/// The declared seasons by their place, from 1.
List<int> declaredSeasons() => [for (var s = 1; s <= _d.seasons.length; s++) s];

DeclaredSeason _season(int s) =>
    _d.seasonAt(s) ?? (throw ArgumentError.value(s, 'season', 'not declared'));

/// The id of season [s], such as `s1`.
String seasonIdOf(int s) => _season(s).id;

/// The place of the season [id], 0 for one that no declaration gives.
int seasonOfId(String id) => _d.seasonNumber(id);

/// The name of season [s], such as Season One.
String seasonName(int s) => _season(s).label;

/// The exe of season [s]'s install.
String seasonExe(int s) => _season(s).exe;

/// The episode slices of season [s] that the setup makes, in their order.
List<String> seasonEpisodes(int s) => [
  for (final e in _d.episodesOf(seasonIdOf(s)))
    if (e.scope == SliceScope.play) e.name,
];

/// The episodes of season [s].
int episodeCountOf(int s) => seasonEpisodes(s).length;

/// The episodes of [seasons] in the order that the tool makes them.
List<String> plannedEpisodes(List<int> seasons) => [
  for (final s in seasons) ...seasonEpisodes(s),
];

/// The options that make an overlay of each episode beside the episode's
/// own: the options that are not the default of the variants that the
/// seasons' episodes list, in their order.
List<DeclaredOption> setupOptions() {
  final variants = {
    for (final s in _d.slices)
      if (s.isEpisode && s.scope == SliceScope.play) ...s.variants,
  };
  return [
    for (final o in _d.options)
      if (!o.isDefault && variants.contains(o.variant)) o,
  ];
}

/// The setup's option [id].
DeclaredOption setupOption(String id) =>
    setupOptions().firstWhere((o) => o.option == id);

/// The options that the setup makes unless the player turns them off: the
/// optional ones made by default and those that are not optional.
Set<String> defaultSetupOptions() => {
  for (final o in setupOptions())
    if (!o.optional || o.madeByDefault) o.option,
};

/// The default option of [o]'s variant, whose overlay is the episode's own.
DeclaredOption baseOf(DeclaredOption o) => _d.defaultOf(o.variant);

/// The default option of the setup's first option's variant, whose overlay
/// is each episode's own, or null without options.
DeclaredOption? baseOption() => setupOptions().map(baseOf).firstOrNull;

/// [o]'s label for the middle of a sentence, "female Jesse" for Female
/// Jesse.
String optionWords(DeclaredOption o) =>
    '${o.label[0].toLowerCase()}${o.label.substring(1)}';

/// The episode and the option of the layer [name], such as `ep101` and
/// `female` for `ep101_female`, the option null for the default option's
/// layer `ep101_male`. Null for an episode's base and an overlay that is no
/// declared slice's.
({String episode, String? option})? setupOverlayOf(String name) =>
    switch (_d.overlayOf(name)) {
      (:final slice, :final option) => (
        episode: slice.name,
        option: option?.option,
      ),
      null => null,
    };

/// The layer of the episode [episode] for the option [option], its default
/// option's for null.
String setupOverlay(String episode, String? option) => option == null
    ? _d.playableNamed(episode)
    : setupOption(option).overlayOf(episode);

/// The season and the number of the episode [name] or of one of its
/// layers, (0, 0) for one that no declaration gives.
({int season, int number}) episodePlace(String name) {
  final slice = _d.overlayOf(name)?.slice ?? _d.slice(name);
  if (slice == null) return (season: 0, number: 0);
  return (
    season: seasonOfId(slice.season),
    number: _d.episodeNumber(slice) ?? 0,
  );
}

/// The traced exe whose rules season [s] runs on.
TracedExe seasonEngine(int s) => TracedExe.of(_season(s).engine);

/// The traced exe of season [s] builds its shaders while it reads the
/// game files.
bool buildsShaders(int s) => _season(s).engine == TracedExe.minecraft2.file;

DeclaredEstimate _estimate(int season, {String? option, bool any = false}) {
  final id = seasonIdOf(season);
  for (final e in _d.estimates) {
    if (e.season == id &&
        e.slice == null &&
        (any ? e.option != null : e.option == option)) {
      return e;
    }
  }
  throw StateError(
    'estimates.yml has no estimate of $id${option == null ? '' : ', $option'}.',
  );
}

/// The estimate of [season]'s overlays of the option [option], its base
/// option's for null.
DeclaredEstimate optionEstimate(int season, [String? option]) =>
    _estimate(season, option: option ?? baseOption()?.option ?? '');

/// The estimate of [season]'s own costs.
DeclaredEstimate seasonEstimate(int season) => _estimate(season);

/// The bytes beside the overlays for the shader cache, the menu's sounds and
/// a reserve for the system.
int get spareBytes => _d.estimates
    .firstWhere((e) => e.season == null && e.spareBytes != null)
    .spareBytes!;
