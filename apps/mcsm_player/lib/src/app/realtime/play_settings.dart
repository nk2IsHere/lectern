// Settings in play shows the main menu's tabs over the game's prefs of the
// running episode, which the UI mod's screen `pause` publishes and its input
// sets, and over the player's options with the episode's render options.
import 'dart:async';

import 'package:mcsm_paths/mcsm_paths.dart' show PlayerMods;
import 'package:mcsm_ui/mcsm_ui.dart';
import 'package:prismarine_ui/prismarine_ui.dart';

import '../menu/game_catalog.dart' show CatalogEntry;
import '../menu/game_menu.dart' show PlayerOptions;
import '../menu/menu_look.dart';
import '../menu/settings_tabs.dart';
import '../mods/mods_rows.dart';
import '../mods/play_mods.dart';
import '../setup/setup_controller.dart';

/// The host of Settings in play. [post] sends an input of the screens
/// `pause` and `player_mods` to the game.
final class PlaySettings implements SettingsHost {
  PlaySettings({required this.post, required this.changed});

  final void Function(UiEvent e) post;

  /// Called when the page to show changed.
  final void Function() changed;

  /// The mod whose page shows, by its id, and the one that showed last.
  String? modShown, _modLeft;

  @override
  late final PlayMods mods = PlayMods(
    post: post,
    onOpen: (m) {
      modShown = _modLeft = m.id;
      changed();
    },
    onChanged: () => changed(),
  );

  /// The player's options and the game folder's episodes, as the main menu
  /// has them, with the render options of the running episode.
  PlayerOptions? base;
  Map<int, List<CatalogEntry>> episodes = const {};

  /// Called by the tabs' way back.
  void Function() onBack = () {};

  final _texts = <String, String>{};
  final _prefs = <String, Object>{};
  Timer? _save;

  @override
  final settingsChanges = UiSettingsChanges();

  /// Reads the texts and the prefs that the screen [s] holds as the menu
  /// opens.
  void read(UiScreen s) {
    modShown = _modLeft = null;
    mods.copied = null;
    _texts.clear();
    _prefs.clear();
    for (final MapEntry(:key, :value)
        in s.items['texts']?.values.entries ?? const <MapEntry>[]) {
      if (value is String) _texts[key as String] = value;
    }
    for (final MapEntry(:key, :value)
        in s.items['prefs']?.values.entries ?? const <MapEntry>[]) {
      if (value is bool || value is double) _prefs[key as String] = value!;
    }
  }

  /// The texts of the screen, else [fallback].
  @override
  String text(String node, String fallback) => _texts[node] ?? fallback;

  @override
  Object? pref(String key) => _prefs[key];

  /// Sets the game's pref [key] at once and saves the prefs once the
  /// changes stop for a moment, as the main menu writes them.
  @override
  void setPref(String key, Object value) {
    final v = value is int ? value.toDouble() : value;
    _prefs[key] = v;
    post(UiEvent('pause', key, 'pref', v));
    _save?.cancel();
    _save = Timer(
      const Duration(milliseconds: 600),
      () => post(const UiEvent('pause', 'prefs', 'save')),
    );
  }

  @override
  PlayerOptions get options => base!;

  @override
  Map<int, List<CatalogEntry>> get catalog => episodes;

  @override
  Set<int> get earlySeasons => SetupController.shared.earlySeasons;

  @override
  String get stillArt => menuStillArt(
    menuLookOf(catalog, options.menuLook ?? MenuLook.kit, early: earlySeasons),
  );

  /// The pages of the main menu, such as the brightness's set up, are not
  /// in play.
  @override
  void open(String page) {}

  @override
  void back() => onBack();

  /// The rows that open pages of the main menu, which play does not have.
  static const mainMenuOnly = {'diagram', 'brightnessSetup'};

  /// The tabs of Settings in play.
  List<UiSettingsTab> tabs() => [
    for (final t in settingsTabs(this))
      UiSettingsTab(t.id, t.label, [
        for (final r in t.rows)
          if (!mainMenuOnly.contains(r.id)) r,
      ], body: t.body),
  ];

  /// The page of Settings with the tab [tab] shown, or the page of the mod
  /// that the player opened.
  UiSettingsPage page(int tab, void Function(int tab) onTab) {
    final path = [
      text('header_pause', 'Paused'),
      text('label_settings', 'Settings'),
    ];
    final mod = PlayerMods.all().where((m) => m.id == modShown).firstOrNull;
    if (mod != null) {
      return modPage(
        mods,
        mod,
        changes: settingsChanges,
        path: path,
        onBack: () {
          modShown = null;
          changed();
        },
      );
    }
    return UiSettingsPage(
      path: path,
      tabs: tabs(),
      tab: tab,
      onTab: onTab,
      onBack: back,
      focus: _modLeft == null ? null : modRowId(_modLeft!),
      changes: settingsChanges,
    );
  }

  void dispose() => _save?.cancel();
}
