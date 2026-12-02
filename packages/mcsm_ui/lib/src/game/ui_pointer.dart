// The game's cursor over a screen that draws its controls away from the
// hidden agents that the game hit-tests. The player moves the cursor that it
// sends to the game from a drawn control into its hidden agent, and the game
// picks and rolls over as without the mod. The route records the cursor the
// game received. The UI's own keys of a screen in play, such as the tab
// keys of the settings, go to the screen before the game.
import 'package:flutter/widgets.dart';
import 'package:prismarine_ui/prismarine_ui.dart';

/// Gives the cursor at [p], in shares of the view of [view] pixels from its
/// top left, as the game must receive it for the open [screen], or null to
/// leave it.
typedef UiPointerMap = Offset? Function(UiScreen screen, Size view, Offset p);

/// The pointer maps of the screens, registered by the build-time mods.
abstract final class UiPointerMaps {
  /// The maps by the names of their screens.
  static final maps = <String, UiPointerMap>{};

  /// Adds [screens]. A screen of a name that has a map keeps it.
  static void register(Map<String, UiPointerMap> screens) {
    for (final MapEntry(:key, :value) in screens.entries) {
      maps.putIfAbsent(key, () => value);
    }
  }

  /// Returns the cursor at [p] as the game must receive it under the open
  /// screens of [uis], the models by the ids of their extensions, in a view
  /// of [view] pixels: the first map that moves it decides.
  static Offset map(List<(String, UiReplica)> uis, Size view, Offset p) {
    if (maps.isEmpty) return p;
    for (final (_, ui) in uis) {
      for (final MapEntry(:key, :value) in maps.entries) {
        final s = ui.screens[key];
        if (s == null || !s.open) continue;
        if (value(s, view, p) case final q?) return q;
      }
    }
    return p;
  }
}

/// Maps [p] by pairs of a drawn control's rectangle and its hidden agent's
/// rectangle, all in shares of the view. A point in a drawn rectangle goes
/// to the same share of its hidden one. A point in a hidden rectangle and in
/// no drawn one goes just below or above all hidden ones, so that the game
/// picks nothing that the screen does not draw there. Returns null for a
/// point in neither.
Offset? pointerByRects(Iterable<(Rect, Rect)> pairs, Offset p) {
  Rect? hiddenAll;
  var inHidden = false;
  for (final (drawn, hidden) in pairs) {
    if (drawn.contains(p) && !drawn.isEmpty && !hidden.isEmpty) {
      return Offset(
        hidden.left + (p.dx - drawn.left) / drawn.width * hidden.width,
        hidden.top + (p.dy - drawn.top) / drawn.height * hidden.height,
      );
    }
    hiddenAll = hiddenAll?.expandToInclude(hidden) ?? hidden;
    if (hidden.contains(p)) inHidden = true;
  }
  if (!inHidden || hiddenAll == null) return null;
  const gap = 0.005;
  final below = hiddenAll.bottom + gap;
  return Offset(p.dx, below < 1 ? below : hiddenAll.top - gap);
}

/// A key of the UI's own that a screen in play may take before the game:
/// the previous or next tab (Q and E, a pad's shoulder buttons). Up, down
/// and press go to the pause menu's Developer entry.
enum UiKey { tabLeft, tabRight, up, down, press }

/// The input device of the run as the player chose it. The screens in play
/// show a pad's buttons in their hints while [pad] is set.
abstract final class UiActiveInput {
  static bool pad = false;
}

/// The pause menu's Developer entry, which opens the player's developer
/// tools. The player sets [shown] and [open]. The menu's screen sets
/// [focused] while the entry has the focus. Events of the screen `menu`
/// with the item [item] are the player's and do not reach the game.
abstract final class UiDeveloperEntry {
  static const item = 'developer';

  /// The entry's label.
  static const label = 'Developer';

  /// The pause menu's header as the game shows it, which the menu's screen
  /// sets.
  static String header = 'Paused';

  /// The developer options are on and the pause menu shows the entry.
  static bool shown = false;

  /// The entry has the focus of the keys, a pad and the pointer.
  static bool focused = false;

  /// The player's developer page shows over the pause menu.
  static bool pageOpen = false;

  /// Opens the developer page.
  static VoidCallback? open;
}

/// Gives the input that the open [screen] sends for [key], or null to leave
/// the key to the game.
typedef UiKeyMap = UiEvent? Function(UiScreen screen, UiKey key);

/// The key maps of the screens, registered by the build-time mods.
abstract final class UiKeyMaps {
  /// The maps by the names of their screens.
  static final maps = <String, UiKeyMap>{};

  /// Adds [screens]. A screen of a name that has a map keeps it.
  static void register(Map<String, UiKeyMap> screens) {
    for (final MapEntry(:key, :value) in screens.entries) {
      maps.putIfAbsent(key, () => value);
    }
  }

  /// Returns the input for [key] under the open screens of [uis], the
  /// models by the ids of their extensions, with the id of the extension it
  /// goes to: the first map that takes the key decides.
  static (String, UiEvent)? map(List<(String, UiReplica)> uis, UiKey key) {
    for (final (id, ui) in uis) {
      for (final MapEntry(key: name, :value) in maps.entries) {
        final s = ui.screens[name];
        if (s == null || !s.open) continue;
        if (value(s, key) case final e?) return (id, e);
      }
    }
    return null;
  }
}

/// Whether the open [screen] shows the platform's pointer in place of the
/// game's cursor.
typedef UiPointerShown = bool Function(UiScreen screen);

/// The screens that show the platform's pointer, as the main menu does,
/// registered by the build-time mods. The player then draws no game cursor
/// over the screens.
abstract final class UiPlatformPointer {
  /// The tests by the names of their screens.
  static final screens = <String, UiPointerShown>{};

  /// Adds [tests]. A screen of a name that has a test keeps it.
  static void register(Map<String, UiPointerShown> tests) {
    for (final MapEntry(:key, :value) in tests.entries) {
      screens.putIfAbsent(key, () => value);
    }
  }

  /// Whether an open screen of [uis], the models by the ids of their
  /// extensions, shows the platform's pointer.
  static bool shown(List<(String, UiReplica)> uis) {
    if (screens.isEmpty) return false;
    for (final (_, ui) in uis) {
      for (final MapEntry(:key, :value) in screens.entries) {
        final s = ui.screens[key];
        if (s != null && s.open && value(s)) return true;
      }
    }
    return false;
  }
}

/// Whether the open [screen] asks the game to step faster for a moment.
typedef UiHurryTest = bool Function(UiScreen screen);

/// The screens that ask the game to step faster while the game's hidden UI
/// passes through states that no screen shows, such as the pages between
/// two tabs of the settings in play, registered by the build-time mods.
abstract final class UiHurry {
  /// The names of the screens and their tests, in the order of their
  /// registration.
  static final _names = <String>[];
  static final _tests = <UiHurryTest>[];

  /// The game's frames a display frame steps while a screen asks, each of
  /// the display frame's time: the game's menus wait whole frames between
  /// their pages.
  static const steps = 3;

  /// Adds [tests]. A screen of a name that has a test keeps it.
  static void register(Map<String, UiHurryTest> tests) {
    for (final MapEntry(:key, :value) in tests.entries) {
      if (_names.contains(key)) continue;
      _names.add(key);
      _tests.add(value);
    }
  }

  /// Whether an open screen of [uis], the models by the ids of their
  /// extensions, asks the game to step faster. Runs every frame: index
  /// loops, no iterators.
  static bool wanted(List<(String, UiReplica)> uis) {
    if (_names.isEmpty) return false;
    for (var i = 0; i < uis.length; i++) {
      final screens = uis[i].$2.screens;
      for (var j = 0; j < _names.length; j++) {
        final s = screens[_names[j]];
        if (s != null && s.open && _tests[j](s)) return true;
      }
    }
    return false;
  }
}
