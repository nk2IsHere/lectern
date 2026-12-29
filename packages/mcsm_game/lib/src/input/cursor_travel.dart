// The game's cursor set to a place, and the way of the mouse for a camera or
// an aim that the mouse turns. The cursor goes back to the middle of the view
// in each frame, as the reticles of both seasons do it, and the host then
// holds the pointer. A route records the way as it records the cursor.
import 'package:prismarine_snap/prismarine_snap.dart';

import '../session/session.dart';

extension SessionCursor on GameSession {
  /// Cursor::SetPos: the place is stored now (CursorGetPos sees it at once).
  /// The host moves its pointer there.
  void moveCursor(double x, double y) {
    final c = controls;
    c.cursor = (x: x, y: y);
    // The warp moves the host's pointer too, so the next resample reads it.
    if (c.hostCursor != null) c.hostCursor = (x: x, y: y);
    onCursorSet?.call(x, y);
  }

  /// Moves the cursor to (trunc(w·0.5), trunc(h·0.5)) of the render rect.
  void centreCursor() {
    final w = display.renderWidth, h = display.renderHeight;
    moveCursor((w * 0.5).truncate() / w, (h * 0.5).truncate() / h);
  }
}

/// The way of the mouse in each frame while something turns by it.
final class CursorTravel {
  /// The way since the last frame in widths of the view, to the right and
  /// down.
  double right = 0, down = 0;

  int _frame = -2;
  bool _hid = false;

  /// Takes the way of this frame and moves the cursor back to the middle. Call
  /// it at the input step of each frame. The first frame after a pause has no
  /// way.
  void take(GameSession s) {
    final c = s.controls;
    final goesOn = _frame == s.frame - 1;
    if (_frame < 0) _hid = c.cursorHidden;
    _frame = s.frame;
    c.cursorHidden = true;
    final x = c.cursor.x, y = c.cursor.y;
    s.centreCursor();
    if (!goesOn) {
      right = down = 0;
      return;
    }
    right = x - c.cursor.x;
    down = (y - c.cursor.y) * s.display.renderHeight / s.display.renderWidth;
  }

  /// Gives the cursor back to the game as it was before the first [take].
  void release(GameSession s) {
    if (_frame < 0) return;
    _frame = -2;
    right = down = 0;
    s.controls.cursorHidden = _hid;
  }

  void snapWrite(SnapWriter w) => w
    ..int_(_frame)
    ..boolean(_hid);

  void snapRead(SnapReader r) {
    _frame = r.int_();
    _hid = r.boolean();
  }
}
