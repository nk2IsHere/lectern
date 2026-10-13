import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';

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

/// The exe's frame dt (0x5ab110): 0 for a gap above 5 s, at most 0.1.
double frameDt(double wall) => wall > 5 ? 0 : (wall > 0.1 ? 0.1 : wall);

/// The real-time step with audio: toward the audible time less [skew] (audio
/// time − game time), at most the exe's 0.1 s; a lag beyond that is dropped
/// into the skew as the exe drops it (0x5ab110), never caught up by running
/// fast. Returns (dt, the new skew).
(double, double) audioPace({
  required double audible,
  required double runtime,
  required double skew,
}) {
  final lag = audible - skew - runtime;
  if (lag <= 0) return (0, skew);
  if (lag <= 0.1) return (lag, skew);
  return (0.1, skew + lag - 0.1);
}
