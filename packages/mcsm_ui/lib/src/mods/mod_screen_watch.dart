// Finds a mod's screen that stands in for one of Lectern's where the game waits
// for an answer of the player, and draws nothing there. Nothing would show the
// player what to press.
import 'package:flutter/widgets.dart';

/// The words for such a screen on the Mods page.
const drawsNothing =
    'It drew nothing while the game waited for the player. Lectern shows its '
    'own again.';

/// Watches one screen from frame to frame.
final class ModScreenWatch {
  /// The time that a screen may stay empty, for one that comes in slowly or
  /// whose pictures are read first.
  static const patience = Duration(milliseconds: 300);

  Duration? _since;
  int _drew = -1;

  /// Returns whether the screen below [root] was empty for too long at [now].
  /// Another [version] is another content.
  bool isEmpty(Element root, Duration now, {required int version}) {
    if (_drew == version) return false;
    if (_paints(root)) {
      _drew = version;
      _since = null;
      return false;
    }
    return now - (_since ??= now) > patience;
  }

  /// Whether something below [root] is painted. A place outside of the view
  /// counts, as the game itself has prompts there while its camera looks
  /// elsewhere.
  // alloc-cold: once for each change of a screen that has to draw
  static bool _paints(Element root) {
    var found = false;
    void visit(Element e) {
      if (found) return;
      if (_paintsItself(e)) {
        final r = e.renderObject;
        if (r is RenderBox && r.hasSize && !r.size.isEmpty) {
          found = true;
          return;
        }
      }
      e.visitChildren(visit);
    }

    root.visitChildren(visit);
    return found;
  }

  /// Whether the widget of [e] paints and does not only place others.
  static bool _paintsItself(Element e) => switch (e.widget) {
    CustomPaint(:final painter, :final foregroundPainter) =>
      painter != null || foregroundPainter != null,
    RawImage(:final image) => image != null,
    ColoredBox(:final color) => color.a > 0,
    DecoratedBox() || RichText() || LeafRenderObjectWidget() => true,
    _ => false,
  };
}
