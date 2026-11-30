import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_look/mcsm_look.dart';

/// The game's cursor for a frame source, as both exes draw it over their
/// frames (an engine overlay): the replica's mouse with its cursor look.
/// Null while the game hides it or has no look, and while the UI mod draws
/// scenes in the renderer's place. The cursor then draws over the UI's
/// screens (`Session.drawCursorOverUi`).
GameCursor? gameCursorOf(GameView view) => switch (view.cursorLook) {
  final look? when !view.cursorHidden && view.ui.replaced.isEmpty => GameCursor(
    x: view.cursor.x,
    y: view.cursor.y,
    texture: look.texture,
    size: look.size,
    offsetX: look.offsetX,
    offsetY: look.offsetY,
    color: look.color,
  ),
  _ => null,
};
