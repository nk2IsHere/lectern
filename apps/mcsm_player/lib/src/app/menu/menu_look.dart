// The main menu's look: S2's kit, key art and music, or S1's own menu scene
// and music with S1's font over our own kit's textures.
import 'package:mcsm_ui/mcsm_ui.dart';

import 'game_catalog.dart';
import 'menu_pages.dart' show keyArt;

/// The looks of the main menu, saved as `s2` and `s1`.
enum MenuLook {
  seasonTwo('s2', 'Season Two'),
  seasonOne('s1', 'Season One');

  const MenuLook(this.id, this.label);

  final String id;
  final String label;

  /// The look saved as [id], Season Two's for none.
  static MenuLook fromId(Object? id) =>
      values.where((l) => l.id == id).firstOrNull ?? seasonTwo;
}

/// The menu shows [season]: [catalog] holds an episode of it, or [early]
/// holds it, the seasons of a conversion whose menu's files are made.
bool menuShows(
  Map<int, List<CatalogEntry>> catalog,
  int season, {
  Set<int> early = const {},
}) =>
    early.contains(season) ||
    (catalog[season]?.any((e) => e.isEpisode) ?? false);

/// The look the menu takes: the one season's when the menu shows one
/// season only ([menuShows]), else [chosen].
MenuLook menuLookOf(
  Map<int, List<CatalogEntry>> catalog,
  MenuLook chosen, {
  Set<int> early = const {},
}) {
  final one = menuShows(catalog, 1, early: early);
  final two = menuShows(catalog, 2, early: early);
  if (one && !two) return MenuLook.seasonOne;
  if (two && !one) return MenuLook.seasonTwo;
  return chosen;
}

/// The still picture of the main page in [look], until its live backdrop
/// draws: S2's first key art, or our own art of S1's first episode.
String menuStillArt(MenuLook look) =>
    look == MenuLook.seasonOne ? 'episode_art_ep101' : keyArt(1);

/// The font of S1's that stands in for the S2 font [name] by its size, in
/// the look of S1.
String seasonOneFont(String name) => name.contains('Small')
    ? 'mojangBitmap_small'
    : name.contains('Large')
    ? 'mojangBitmap_big'
    : 'mojangBitmap_medium';

/// The row of Settings, Display that picks the look, a dropdown. With
/// one season shown it shows that season and takes no pick.
UiSettingChoice menuLookRow(
  Map<int, List<CatalogEntry>> catalog,
  MenuLook chosen,
  void Function(MenuLook) onChanged, {
  Set<int> early = const {},
}) {
  final one = menuShows(catalog, 1, early: early);
  final two = menuShows(catalog, 2, early: early);
  final shown = menuLookOf(catalog, chosen, early: early);
  final fixed = !(one && two);
  final other = shown == MenuLook.seasonOne
      ? MenuLook.seasonTwo
      : MenuLook.seasonOne;
  return UiSettingChoice(
    'menuLook',
    'Main Menu Look',
    values: [
      for (final l in fixed ? [shown] : MenuLook.values) l.label,
    ],
    index: fixed ? 0 : MenuLook.values.indexOf(shown),
    onChanged: (i) => fixed ? null : onChanged(MenuLook.values[i]),
    alwaysDropdown: true,
    description:
        'Picks the look of the main menu. Season Two shows its key art and '
        'plays its music. Season One shows its menu scene and plays its '
        'music, with its own font. Season Two by default.',
    disabled: fixed
        ? 'The main menu has the look of ${shown.label}, the one season '
              'converted. Convert ${other.label} in Settings, Game to choose.'
        : null,
  );
}
