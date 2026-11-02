import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:mcsm_game/mcsm_game.dart' show PadState;
import 'package:mcsm_pad/mcsm_pad.dart';

/// A Flutter key as the Windows virtual-key code the exe posts (REPORT-input
/// Q2: the engine code is the VK): letters and digits as ASCII upper case,
/// arrows 0x25–0x28, Enter, Esc, Space, Shift (either), Tab, F1–F12, '.';
/// null for keys S1's maps don't use.
int? vkOf(LogicalKeyboardKey k) {
  final id = k.keyId;
  // Letters a–z and digits 0–9 are their ASCII codes in Flutter's key ids.
  if (id >= 0x61 && id <= 0x7a) return id - 0x20;
  if (id >= 0x30 && id <= 0x39) return id;
  if (k == LogicalKeyboardKey.shiftLeft || k == LogicalKeyboardKey.shiftRight) {
    return 0x10;
  }
  const f = [
    LogicalKeyboardKey.f1,
    LogicalKeyboardKey.f2,
    LogicalKeyboardKey.f3,
    LogicalKeyboardKey.f4,
    LogicalKeyboardKey.f5,
    LogicalKeyboardKey.f6,
    LogicalKeyboardKey.f7,
    LogicalKeyboardKey.f8,
    LogicalKeyboardKey.f9,
    LogicalKeyboardKey.f10,
    LogicalKeyboardKey.f11,
    LogicalKeyboardKey.f12,
  ];
  final fi = f.indexOf(k);
  if (fi >= 0) return 0x70 + fi;
  return switch (k) {
    LogicalKeyboardKey.arrowLeft => 0x25,
    LogicalKeyboardKey.arrowUp => 0x26,
    LogicalKeyboardKey.arrowRight => 0x27,
    LogicalKeyboardKey.arrowDown => 0x28,
    LogicalKeyboardKey.enter => 0x0d,
    LogicalKeyboardKey.escape => 0x1b,
    LogicalKeyboardKey.space => 0x20,
    LogicalKeyboardKey.tab => 0x09,
    LogicalKeyboardKey.period => 0xbe,
    _ => null,
  };
}

/// [p] in normalized render-area coordinates (top-left origin), or null in
/// the bars around the 16:9 area.
(double, double)? renderAreaPoint(Offset p, Rect area) {
  if (!area.contains(p)) return null;
  return ((p.dx - area.left) / area.width, (p.dy - area.top) / area.height);
}

/// A render-area point (normalized) in the view: where a Lua cursor warp
/// puts the host pointer.
Offset viewPoint(double x, double y, Rect area) =>
    Offset(area.left + x * area.width, area.top + y * area.height);

/// Whether a Lua cursor warp moves the OS pointer: only while the game holds
/// it. With the window unfocused or the F1 panel open the pointer stays free
/// (the drawn cursor follows it with an offset instead), so it can reach the
/// panel and other windows.
bool warpsPointer({required bool windowFocused, required bool panelOpen}) =>
    windowFocused && !panelOpen;

/// The drawn cursor's offset from the pointer this event. Without warps
/// (the panel open, the window unfocused) the game's re-centring is kept as
/// an offset only while it hides its cursor (mouse-look: the reticle); a
/// visible cursor (menus, choices) sits under the pointer, as the exe's
/// warped pointer would be.
(double, double) cursorOffset(
  (double, double) offset, {
  required bool warping,
  required bool cursorHidden,
}) => warping || cursorHidden ? offset : (0.0, 0.0);

/// The drawn cursor's offset when the pointer comes back into the render
/// area (from the panel, another window, the letterbox bars). Hidden
/// (mouse-look) the game's cursor keeps its place — the way back is not
/// look input, as the exe's captured pointer never travels; visible it goes
/// under the pointer.
(double, double) reentryOffset({
  required (double, double) gameCursor,
  required (double, double) entry,
  required bool cursorHidden,
}) => cursorHidden
    ? (gameCursor.$1 - entry.$1, gameCursor.$2 - entry.$2)
    : (0.0, 0.0);

/// The button presses and releases between two button states, as the
/// WndProc posts them: left 0x1080, right 0x1081 (platform codes the engine
/// remaps), middle 0x302; type 0 press, 1 release.
List<({int code, int type})> buttonChanges({
  required int before,
  required int after,
}) => [
  for (final (mask, code) in const [
    (kPrimaryButton, 0x1080),
    (kSecondaryButton, 0x1081),
    (kMiddleMouseButton, 0x302),
  ])
    if ((before & mask) != (after & mask))
      (code: code, type: after & mask != 0 ? 0 : 1),
];

/// The pointer's buttons across events: every event updates it, so a
/// release over the letterbox bars still counts.
class ButtonTracker {
  int _buttons = 0;

  /// The changes from the last state to [buttons]; [buttons] is kept.
  List<({int code, int type})> update(int buttons) {
    final c = buttonChanges(before: _buttons, after: buttons);
    _buttons = buttons;
    return c;
  }
}

/// The VK a button code stands for (0x838a20's inverse): VK_LBUTTON 1,
/// VK_RBUTTON 2, VK_MBUTTON 4 — what `InputPCIsVKeyPressed` reads.
int vkOfButton(int code) => switch (code) {
  0x1080 => 1,
  0x1081 => 2,
  0x302 => 4,
  _ => 0,
};

/// The wheel's code for a scroll of [dy] (negative is up): 0x321 up, 0x322
/// down, posted with type 1 only; null for no scroll.
int? wheelCode(double dy) => dy < 0
    ? 0x321
    : dy > 0
    ? 0x322
    : null;

/// A trackpad's (or Magic Mouse's) scroll as wheel notches. macOS hands
/// Flutter those gestures as pan/zoom events, never as PointerScrollEvent,
/// so a two-finger scroll posted nothing: Ep108's arena inventory ("Use the
/// scroll wheel or arrow keys to select an item") didn't move (run
/// 20261101-195923 dump 6; no route of any run holds a 0x321/0x322). The
/// exe only knows WM_MOUSEWHEEL, one code per message; here every [step]
/// logical pixels of scroll travel (the pan's negated delta, so a scroll the
/// OS reads as "up" is up) post one wheel code.
class TrackpadWheel {
  TrackpadWheel({this.step = 40});

  /// Scroll travel per notch, logical pixels.
  final double step;
  double _travel = 0;

  /// A gesture starts or ends: no travel carries over.
  void reset() => _travel = 0;

  /// The wheel codes for a pan update of [panDy] (finger travel).
  List<int> update(double panDy) {
    _travel -= panDy;
    final codes = <int>[];
    while (_travel.abs() >= step) {
      final dy = _travel.sign * step;
      codes.add(wheelCode(dy)!);
      _travel -= dy;
    }
    return codes;
  }
}

/// The exe's frame dt (0x5ab110): 0 for a gap above 5 s, at most 0.1.
double frameDt(double wall) => wall > 5 ? 0 : (wall > 0.1 ? 0.1 : wall);

/// A host pad reading as the engine's pad (docs/formats/engine-api.md "Game
/// pads"): every pad SDL supports (Xbox, PlayStation, Switch, generic)
/// by button position onto the game's Xbox layout — the bottom face button
/// is A, the right one B, the left X, the top Y. The reading's first ten
/// buttons are in that order already. The pad always counts as an Xbox pad
/// (`IsJoystickXbox`): the PC game ships only Xbox button art, and the
/// other path ("Button - Texture Other") has none.
PadState padStateOf(PadReading r) => PadState.of(
  buttons: r.buttons & 0x3ff,
  up: r.pressed(PadButton.dpadUp),
  down: r.pressed(PadButton.dpadDown),
  left: r.pressed(PadButton.dpadLeft),
  right: r.pressed(PadButton.dpadRight),
  leftStick: r.leftStick,
  rightStick: r.rightStick,
  lt: r.leftTrigger,
  rt: r.rightTrigger,
);

/// What the player hands the game from each frame's pad reading: a new pad
/// state when it changed, the idle pad once when the pad went away (its
/// held buttons let go), nothing before the first pad.
class PadFeed {
  PadState? _last;

  /// The pad's name when it last connected (for the log).
  String? name;

  /// The state to send for [r], or null for no change.
  PadState? update(PadReading r) {
    if (!r.connected) {
      if (_last == null || _last == PadState.idle) return null;
      name = null;
      return _last = PadState.idle;
    }
    name ??= r.name;
    final p = padStateOf(r);
    if (p == _last) return null;
    return _last = p;
  }
}
