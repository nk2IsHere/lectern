// The game folder's slices as the declarations give them, with the
// arguments of `mcsm slice` that the tool makes each one with (the design
// of game content from data in docs/superpowers/specs).

import 'package:mcsm_paths/mcsm_paths.dart';

import 'game_update.dart';

/// The arguments of `mcsm slice` after the install that make [slice], or
/// its overlay of [option] when that option is not the default: the scene,
/// the episode set, the added scenes and the views, then the option's
/// Jesse and language.
List<String> sliceArguments(DeclaredSlice slice, [DeclaredOption? option]) => [
  if (slice.scene case final s?) '$s.scene',
  if (slice.episode case final e?) '--episode=$e',
  if (slice.withScenes.isNotEmpty)
    '--add-scenes=${[for (final n in slice.withScenes) '$n.scene'].join(',')}',
  '--views',
  if (option != null && !option.isDefault) ...[
    if (option.jesse case final j?) '--jesse=$j',
    if (option.language case final l?) '--language=$l',
  ],
];

/// The purposes that the tool makes by default: the play slices from a
/// release, the play and check slices from a checkout.
Set<SlicePurpose> defaultPurposes({required bool release}) =>
    release ? {SlicePurpose.play} : SlicePurpose.values.toSet();

/// The purposes of the option `--purpose` ([purposeOption]), or
/// [defaultPurposes] without it.
Set<SlicePurpose> purposesOf(String? option, {required bool release}) =>
    switch (option) {
      null => defaultPurposes(release: release),
      'all' => SlicePurpose.values.toSet(),
      final p => {SlicePurpose.values.byName(p)},
    };

/// The values of the option `--purpose`.
const purposeOption = ['play', 'check', 'all'];

/// The help of the option `--purpose`.
const purposeHelp =
    'The slices to make: play, check or all. By default the play slices '
    'from a release and all from a checkout.';

/// The slices of the game folder that the declarations [declarations] give,
/// those of [purposes] to make and every one to look up, each with the
/// arguments of `mcsm slice`.
final class GameSlices {
  GameSlices(
    this.declarations, {
    Set<SlicePurpose> purposes = const {SlicePurpose.play, SlicePurpose.check},
  }) : slices = [
         for (final s in declarations.slices)
           if (purposes.contains(s.purpose))
             (season: s.season, name: s.name, args: sliceArguments(s)),
       ] {
    for (final s in declarations.slices) {
      _byName[s.name] = (
        slice: (season: s.season, name: s.name, args: sliceArguments(s)),
        of: null,
        option: null,
      );
      for (final (:overlay, :option) in declarations.optionOverlays(s)) {
        _byName[overlay] = (
          slice: (
            season: s.season,
            name: overlay,
            args: sliceArguments(s, option),
          ),
          of: s.name,
          option: option,
        );
      }
    }
    options.addAll([
      for (final s in slices)
        for (final (:overlay, option: _) in declarations.optionOverlays(
          declarations.slice(s.name)!,
        ))
          _byName[overlay]!.slice,
    ]);
  }

  /// The declarations of the game's seasons and slices with the mods'.
  final Declarations declarations;

  /// The slices of the purposes in their order, each as its default
  /// option's overlay.
  final List<GameSlice> slices;

  /// The overlays of [slices] for the options that are not the default, in
  /// the order of the slices and then of the options.
  final List<GameSlice> options = [];

  final _byName =
      <String, ({GameSlice slice, String? of, DeclaredOption? option})>{};

  /// The declared seasons' ids in their order.
  List<String> get seasons => [for (final s in declarations.seasons) s.id];

  /// The slice that the season [season] is made from.
  String baseOf(String season) => declarations.season(season)!.base;

  /// The slice or option's overlay [name] of any purpose, or null when no
  /// declaration gives it.
  GameSlice? ofOverlay(String name) => _byName[name]?.slice;

  /// The slice whose option's overlay [name] is, such as `ep101` for
  /// `ep101_female`, or null for a slice's own overlay or an overlay that no
  /// declaration gives.
  String? optionOf(String name) => _byName[name]?.of;

  /// The overlay whose textures the option's overlay [name] takes where they
  /// are the same, the overlay of the option it `reuses` of the same slice,
  /// or null.
  String? reusedBy(String name) {
    final e = _byName[name];
    final of = e?.of, reuses = e?.option?.reuses;
    if (of == null || reuses == null) return null;
    final o = declarations
        .optionsOf(e!.option!.choice)
        .firstWhere((o) => o.option == reuses);
    return o.overlayOf(of);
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
