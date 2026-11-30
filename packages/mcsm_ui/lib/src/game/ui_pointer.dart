// The game's cursor over a screen that draws its controls away from the
// hidden agents that the game hit-tests. The player moves the cursor that it
// sends to the game from a drawn control into its hidden agent, and the game
// picks and rolls over as without the mod. The route records the cursor the
// game received.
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
