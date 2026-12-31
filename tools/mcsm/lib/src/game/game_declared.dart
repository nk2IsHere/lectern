// The game folder's slices as the declarations give them, with the
// arguments of `mcsm slice` that the tool makes each one with (the design
// of game content from data in docs/superpowers/specs).

import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';

import 'game_update.dart';

/// The arguments of `mcsm slice` after the install that make [slice], or
/// its overlay of [option] when that option is not the default: the scene,
/// the episode set, the added scenes and the views, then the option.
List<String> sliceArguments(DeclaredSlice slice, [DeclaredOption? option]) => [
  if (slice.scene case final s?) '$s.scene',
  if (slice.episode case final e?) '--episode=$e',
  if (slice.withScenes.isNotEmpty)
    '--add-scenes=${[for (final n in slice.withScenes) '$n.scene'].join(',')}',
  '--views',
  if (option != null && !option.isDefault) '--option=${option.option}',
];

/// The scopes that the tool makes by default: the play slices from a
/// release, the play and check slices from a checkout.
Set<SliceScope> defaultScopes({required bool release}) =>
    release ? {SliceScope.play} : SliceScope.values.toSet();

/// The scopes of the option `--scope` ([scopeOption]), or
/// [defaultScopes] without it.
Set<SliceScope> scopesOf(String? option, {required bool release}) =>
    switch (option) {
      null => defaultScopes(release: release),
      'all' => SliceScope.values.toSet(),
      final p => {SliceScope.values.byName(p)},
    };

/// The values of the option `--scope`.
const scopeOption = ['play', 'check', 'all'];

/// The help of the option `--scope`.
const scopeHelp =
    'The slices to make: play, check or all. By default the play slices '
    'from a release and all from a checkout.';

/// The slices of the game folder that the declarations [declarations] give,
/// those of [scopes] to make and every one to look up, each with the
/// arguments of `mcsm slice`.
final class GameSlices {
  GameSlices(
    this.declarations, {
    this.scopes = const {SliceScope.play, SliceScope.check},
  }) : slices = [
         for (final s in declarations.slices)
           if (scopes.contains(s.scope))
             (
               season: s.season,
               name: declarations.playableOf(s),
               args: sliceArguments(s),
             ),
       ] {
    for (final s in declarations.slices) {
      final own = declarations.playableOf(s);
      _byName[own] = (
        slice: (season: s.season, name: own, args: sliceArguments(s)),
        of: null,
        base: s.variants.isEmpty ? null : s.name,
        option: null,
      );
      _slices[s.name] = own;
      for (final (:overlay, :option) in declarations.optionOverlays(s)) {
        _byName[overlay] = (
          slice: (
            season: s.season,
            name: overlay,
            args: sliceArguments(s, option),
          ),
          of: own,
          base: s.name,
          option: option,
        );
      }
    }
    options.addAll([
      for (final s in declarations.slices)
        if (scopes.contains(s.scope))
          for (final (:overlay, option: _) in declarations.optionOverlays(s))
            _byName[overlay]!.slice,
    ]);
  }

  /// The default option's overlay of each slice with options, by the
  /// slice's name, such as `ep101_male` for `ep101`, and the overlay of
  /// each slice without options by its own name.
  final _slices = <String, String>{};

  /// The overlay that [name] stands for: a slice's own overlay or its
  /// default option's layer for the slice's name, else [name] itself.
  String overlayNamed(String name) => _slices[name] ?? name;

  /// The declarations of the game's seasons and slices with the mods'.
  final Declarations declarations;

  /// The scopes whose slices are made.
  final Set<SliceScope> scopes;

  /// A sentence for each of [names], slices or overlays, that a run of
  /// [season] or of every season can neither make nor find in the folder
  /// [game].
  List<String> refused(
    Iterable<String>? names,
    String game, [
    String? season,
  ]) => [
    for (final n in names ?? const <String>[])
      if (!Directory('$game/${overlayNamed(n)}').existsSync())
        if (_refusal(n, season) case final why?) '$why. Nothing was converted.',
  ];

  String? _refusal(String name, String? season) {
    final o = _byName[overlayNamed(name)];
    if (o == null) return 'no slice has the name $name';
    if (season != null && o.slice.season != season) {
      return '$name is a slice of ${o.slice.season}, and this run makes $season';
    }
    final s = declarations.slices
        .where((s) => s.name == (o.base ?? o.slice.name))
        .firstOrNull;
    if (s == null || scopes.contains(s.scope)) return null;
    return '$name is a slice of the scope ${s.scopeText}, and this run makes '
        '${scopes.map((p) => p.name).join(' and ')} slices, or every slice '
        'with --scope=all';
  }

  /// Whether one of the overlays [names] belongs to [season].
  bool anyOf(String season, Iterable<String> names) =>
      names.any((n) => ofOverlay(n)?.season == season);

  /// The slices of the scopes in their order, each as its default
  /// option's layer, or its own overlay without options.
  final List<GameSlice> slices;

  /// The overlays of [slices] for the options that are not the default, in
  /// the order of the slices and then of the options.
  final List<GameSlice> options = [];

  final _byName =
      <
        String,
        ({GameSlice slice, String? of, String? base, DeclaredOption? option})
      >{};

  /// The declared seasons' ids in their order.
  List<String> get seasons => [for (final s in declarations.seasons) s.id];

  /// The overlay that the season [season] is made from, its base slice's
  /// default layer.
  String baseOf(String season) =>
      overlayNamed(declarations.season(season)!.base);

  /// The slice or option's overlay [name] of any scope, or null when no
  /// declaration gives it.
  GameSlice? ofOverlay(String name) => _byName[name]?.slice;

  /// The default overlay of the slice whose option's layer [name] is, such
  /// as `ep101_male` for `ep101_female`, or null for a default overlay or an
  /// overlay that no declaration gives.
  String? optionOf(String name) => _byName[name]?.of;

  /// The overlay whose textures the option's overlay [name] takes where they
  /// are the same, the overlay of the option it `reuses` of the same slice,
  /// or null.
  String? reusedBy(String name) {
    final e = _byName[name];
    final of = e?.of, reuses = e?.option?.reuses;
    if (of == null || reuses == null) return null;
    final o = declarations
        .optionsOf(e!.option!.variant)
        .firstWhere((o) => o.option == reuses);
    return o.overlayOf(e.base!);
  }

  /// The base of the episode whose layer [name] is, such as `ep101` for
  /// `ep101_male`, or null.
  String? baseOfLayer(String name) => _byName[name]?.base;

  /// Groups the overlays [names] into runs of `game update --slice` that
  /// take no overlay of another run. An episode's base and layers go into
  /// one run, any other overlay into a run of its own. A run of a layer
  /// also takes its base. Returns each run's names by its first name, in
  /// the order of [names].
  Map<String, List<String>> runsApart(Iterable<String> names) {
    final byEpisode = <String, List<String>>{};
    for (final n in names) {
      final o = overlayNamed(n);
      (byEpisode[baseOfLayer(o) ?? o] ??= []).add(n);
    }
    return {for (final g in byEpisode.values) g.first: g};
  }

  /// The id of the option whose overlay [name] is, such as `female` for
  /// `ep101_female`, or null for a slice's own overlay.
  String? optionIdOf(String name) => _byName[name]?.option?.option;

  /// The ids of the options that the tool makes by default: the optional
  /// ones made by default and those that are not optional.
  Set<String> get madeByDefault => {
    for (final o in declarations.options)
      if (!o.isDefault && (!o.optional || o.madeByDefault)) o.option,
  };

  /// The overlays of [options] of the slice [slice].
  List<GameSlice> optionsOf(String slice) => [
    for (final o in options)
      if (_byName[o.name]!.of == slice) o,
  ];
}
