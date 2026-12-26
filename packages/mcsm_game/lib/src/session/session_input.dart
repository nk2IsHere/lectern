part of 'session.dart';

/// The session's input state: the input gate, cursor 0 and its prop, the
/// rollover, the host's held keys and its game pad.
class SessionInput {
  /// The input gate: closed until the host has focus; while closed nothing
  /// is queued and dispatch drops the queue (see formats/telltale/
  /// engine-api/input.md, "The gate").
  bool focused = false;

  /// Called when a run ahead asks the dialog menu for an answer (the input
  /// recorder).
  void Function()? onAnswer;

  /// Cursor 0, normalized render-area coordinates (top-left origin).
  ({double x, double y}) cursor = (x: 0, y: 0);

  /// The host's cursor position, resampled into [cursor] at dispatch.
  ({double x, double y})? hostCursor;

  /// `CursorHide`: the cursor isn't drawn (it still moves and picks).
  bool cursorHidden = false;

  /// Cursor 0's prop, as `CursorSet` named it (null: none set yet).
  PropSet? cursorProps;

  /// How cursor 0 draws: its prop's "Cursor
  /// Texture" (51c25e409538692a, the texture's stem), Size, Offset X/Y and
  /// Color, read live (the parents are cursor.prop and module_cursor.prop).
  /// Null without a prop or texture.
  CursorLook? get cursorLook {
    final p = cursorProps;
    if (p == null) return null;
    final tex = p.get(0x51c25e409538692a)?.value;
    final file = tex is Map ? tex['file'] : null;
    if (file is! String || file.isEmpty) return null;
    double value(String key, double d) =>
        switch (p.get(symbolOfLua(key))?.value) {
          final num n => n.toDouble(),
          _ => d,
        };
    final color = p.get(symbolOfLua('Cursor Color'))?.value;
    return CursorLook(
      texture: file.toLowerCase().endsWith('.d3dtx')
          ? file.substring(0, file.length - 6)
          : file,
      size: value('Cursor Size', 32),
      offsetX: value('Cursor Offset X', 0),
      offsetY: value('Cursor Offset Y', 0),
      color: color is List
          ? [for (final c in color) (c as num).toDouble()]
          : const [1.0, 1.0, 1.0, 1.0],
    );
  }

  /// The rollover agent (see formats/telltale/engine-api/input.md,
  /// "Cursor").
  GameAgent? rollover;

  /// The host's held keys, by Windows VK (`InputPCIsVKeyPressed`).
  final keysDown = <int>{};

  /// The host's game pad as the exe's poll reads it; null while the host
  /// has never reported one (the exe found none at boot). A pad the host
  /// lost stays as [PadState.idle].
  PadState? get pad => _pad;
  set pad(PadState? p) {
    _pad = p;
    if (p != null) {
      padPoll
        ..found = true
        ..xbox = p.xbox;
    }
  }

  PadState? _pad;

  /// The pad poll's state and the engine's joystick settings.
  final padPoll = PadPoll();
}
