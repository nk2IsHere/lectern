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

/// Every declared slice of [d] in its order, as the slicer makes it.
List<GameSlice> declaredSlices(Declarations d) => [
  for (final s in d.slices)
    (season: s.season, name: s.name, args: sliceArguments(s)),
];

/// The overlays of [d]'s slices for the options that are not the default,
/// in the order of the slices and then of the options.
List<GameSlice> declaredOptionSlices(Declarations d) => [
  for (final s in d.slices)
    for (final (:overlay, :option) in d.optionOverlays(s))
      (season: s.season, name: overlay, args: sliceArguments(s, option)),
];
