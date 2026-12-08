// The main menu's looks, one for each declared season with a `menu.yml` in
// its folder of the UI mod or of a mod over it.
import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_ui/mcsm_ui.dart';
import 'package:mcsm_ui_mod/mcsm_ui_mod.dart' show UiMenuCards, UiMenuLook;

import 'game_catalog.dart';
import 'menu_kit.dart' show uiModDir;

/// The main menu's look of one season, saved by the season's id.
final class MenuLook {
  MenuLook._(this.id, this.label, this.number, this.ui);

  /// The season's id, such as `s2`.
  final String id;

  /// The season's declared label, such as Season Two.
  final String label;

  /// The season's place in the order of the seasons, from 1.
  final int number;
  final UiMenuLook ui;

  /// The looks: the kit's season first, then the other seasons in their
  /// declared order.
  static List<MenuLook> get values => _values ??= _read();
  static List<MenuLook>? _values;

  /// Reads the looks again, such as after a test's own declarations.
  static void reset() => _values = null;

  // alloc-cold: once per player start.
  static List<MenuLook> _read() {
    final d = gameDeclarations();
    final dirs = [?uiModDir()];
    final game = gameDir();
    if (Directory(game).existsSync()) {
      for (final m in Declarations.declaringMods(game)) {
        if (!dirs.any((x) => _same(x, m))) dirs.add(m);
      }
    }
    final all = [
      for (final s in d.seasons)
        if (dirs.any((x) => File('$x/${s.id}/${UiMenuLook.file}').existsSync()))
          MenuLook._(
            s.id,
            s.label,
            d.seasonNumber(s.id),
            UiMenuLook.read(dirs, s.id),
          ),
    ];
    return [...all.where((l) => l.ui.kit), ...all.where((l) => !l.ui.kit)];
  }

  static bool _same(String a, String b) {
    String real(String p) {
      try {
        return Directory(p).resolveSymbolicLinksSync();
      } on FileSystemException {
        return p;
      }
    }

    return real(a) == real(b);
  }

  /// The look of the kit's season, else the first.
  static MenuLook get kit => values.first;

  /// The look saved as [id], the kit's for none.
  static MenuLook fromId(Object? id) =>
      values.where((l) => l.id == id).firstOrNull ?? kit;

  /// The look of the season numbered [season], or null for a season
  /// without one.
  static MenuLook? ofSeason(int season) =>
      values.where((l) => l.number == season).firstOrNull;

  /// The season's numbers, the kit's season first, then the other declared
  /// seasons in their order.
  static List<int> get seasons => [
    for (final l in values) l.number,
    for (var n = 1; n <= gameDeclarations().seasons.length; n++)
      if (!values.any((l) => l.number == n)) n,
  ];

  /// The episodes of the season show the season's own display art.
  bool get displayCards => ui.cards == UiMenuCards.display;

  /// The font of the look that stands in for the kit's font [name] by its
  /// size, or null in a look without fonts of its own.
  String? Function(String name)? get fontFallback =>
      ui.font == null ? null : ui.fontFor;

  @override
  bool operator ==(Object other) => other is MenuLook && other.id == id;

  @override
  int get hashCode => id.hashCode;

  @override
  String toString() => 'MenuLook($id)';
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

/// The looks of the seasons that the menu shows ([menuShows]).
List<MenuLook> _shownLooks(
  Map<int, List<CatalogEntry>> catalog,
  Set<int> early,
) => [
  for (final l in MenuLook.values)
    if (menuShows(catalog, l.number, early: early)) l,
];

/// The look the menu takes: [chosen] when the menu shows its season or no
/// season, else the first look of a season that it shows.
MenuLook menuLookOf(
  Map<int, List<CatalogEntry>> catalog,
  MenuLook chosen, {
  Set<int> early = const {},
}) {
  final shown = _shownLooks(catalog, early);
  return shown.isEmpty || shown.contains(chosen) ? chosen : shown.first;
}

/// The still picture of the main page in [look], until its live backdrop
/// draws.
String menuStillArt(MenuLook look) => look.ui.still;

/// The row of Settings, Display that picks the look, a dropdown. With
/// fewer than two seasons shown it shows the look in use and takes no pick.
UiSettingChoice menuLookRow(
  Map<int, List<CatalogEntry>> catalog,
  MenuLook chosen,
  void Function(MenuLook) onChanged, {
  Set<int> early = const {},
}) {
  final looks = _shownLooks(catalog, early);
  final shown = menuLookOf(catalog, chosen, early: early);
  final fixed = looks.length < 2;
  final other = MenuLook.values.where((l) => l != shown).firstOrNull;
  final kinds = [
    for (final l in MenuLook.values)
      if (l.ui.description.isNotEmpty) l.ui.description,
  ];
  return UiSettingChoice(
    'menuLook',
    'Main Menu Look',
    values: [
      for (final l in fixed ? [shown] : looks) l.label,
    ],
    index: fixed ? 0 : looks.indexOf(shown),
    onChanged: (i) => fixed ? null : onChanged(looks[i]),
    alwaysDropdown: true,
    description:
        'Picks the look of the main menu. ${kinds.join(' ')} '
        '${MenuLook.kit.label} by default.',
    disabled: fixed
        ? 'The main menu has the look of ${shown.label}, the one season '
              'converted.${other == null ? '' : ' Convert ${other.label} in Settings, Game to choose.'}'
        : null,
  );
}
