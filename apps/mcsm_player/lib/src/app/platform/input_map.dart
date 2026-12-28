import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:mcsm_game/mcsm_game.dart' show PadState;
import 'package:mcsm_paths/mcsm_paths.dart' show PlayerMods;
import 'package:mcsm_ui/mcsm_ui.dart' show UiInput, UiInputKind, UiPadButtons;
import 'package:prismarine_pad/prismarine_pad.dart' hide PadState;

import 'bindings.dart';

/// A Flutter key as the Windows virtual-key code the exe posts (the engine
/// code is the VK): letters and digits as ASCII upper case,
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

/// Whether the game's cursor is the pointer's own place. A screen that shows
/// the platform's pointer is clicked where that pointer is, whatever the
/// game's cursor did before. A visible cursor without warps sits under the
/// pointer, as the exe's warped pointer would be.
bool cursorUnderPointer({
  required bool hidden,
  required bool platformPointer,
  required bool warps,
}) => platformPointer || (!hidden && !warps);

/// Whether a hidden cursor keeps its place when the pointer comes back into
/// the render area. It does while the game re-centres it every frame, as
/// the exe's mouse-look keeps the pointer in the window. A cursor that the
/// game hides and leaves alone, as in a cutscene, is the pointer's place in
/// the exe (GetCursorPos) and goes under the pointer.
bool keepsCursorOnReentry({
  required bool hidden,
  required bool recentred,
  required bool platformPointer,
}) => hidden && recentred && !platformPointer;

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

  /// The changes of the mouse's five buttons from the last state to
  /// [buttons], each a [UiInput.mouse] of its Flutter mask. Keeps
  /// [buttons].
  List<({UiInput input, bool down})> updateButtons(int buttons) {
    final before = _buttons;
    _buttons = buttons;
    return [
      for (var mask = 1; mask <= 16; mask <<= 1)
        if ((before & mask) != (buttons & mask))
          (input: UiInput.mouse(mask), down: buttons & mask != 0),
    ];
  }
}

/// A game input as the player posts it, the VK that the host's key state
/// holds and the input code, a mouse button's code with [mouse]. Null for
/// an input that the game does not receive.
({int vk, int code, bool mouse})? postedOf(UiInput game) {
  switch (game.kind) {
    case UiInputKind.key:
      final k = LogicalKeyboardKey.findKeyByKeyId(game.code);
      final vk = k == null ? null : vkOf(k);
      return vk == null ? null : (vk: vk, code: vk, mouse: false);
    case UiInputKind.mouse:
      final code = switch (game.code) {
        kPrimaryButton => 0x1080,
        kSecondaryButton => 0x1081,
        kMiddleMouseButton => 0x302,
        _ => null,
      };
      return code == null
          ? null
          : (vk: vkOfButton(code), code: code, mouse: true);
    case UiInputKind.pad:
      return null;
  }
}

/// The VK a button code stands for (see formats/telltale/engine-api/input.md,
/// "Input codes"): VK_LBUTTON 1,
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
/// so a two-finger scroll would post nothing (Ep108's arena inventory
/// scrolls by wheel or arrow keys). The exe only knows WM_MOUSEWHEEL, one code per message; here every [step]
/// logical pixels of scroll travel (the pan's negated delta, so a scroll the
/// OS reads as "up" is up) post one wheel code.
class TrackpadWheel {
  TrackpadWheel({this.step = 40, double? further}) : further = further ?? step;

  /// The wheel for the episode [slice], a calm one with the mod Original Game
  /// Fixes.
  TrackpadWheel.of(String slice)
    : this(further: PlayerMods.fixesOn(slice) ? calm : null);

  /// The travel of a stroke for each notch after its first one with the mod
  /// Original Game Fixes. The lists of the game move by one item with each
  /// code, and a stroke of the fingers is 200 to 700 pixels long.
  static const calm = 160.0;

  /// Scroll travel per notch, logical pixels.
  final double step;

  /// The travel of the notches after the first one in the same direction.
  final double further;
  double _travel = 0, _way = 0;

  /// A gesture starts or ends: no travel carries over.
  void reset() => _travel = _way = 0;

  /// The wheel codes for a pan update of [panDy] (finger travel).
  List<int> update(double panDy) {
    _travel -= panDy;
    final codes = <int>[];
    while (_travel != 0) {
      final way = _travel.sign, notch = way == _way ? further : step;
      if (_travel.abs() < notch) break;
      codes.add(wheelCode(way)!);
      _travel -= way * notch;
      _way = way;
    }
    return codes;
  }
}

/// The exe's frame dt: 0 for a gap above 5 s, at most 0.1 (see
/// formats/telltale/engine-api/frame.md, "The frame dt").
double frameDt(double wall) => wall > 5 ? 0 : (wall > 0.1 ? 0.1 : wall);

/// A host pad reading as the engine's pad (see
/// formats/telltale/engine-api/input.md, "Game pads"): every pad SDL supports (Xbox, PlayStation, Switch, generic)
/// by button position onto the game's Xbox layout — the bottom face button
/// is A, the right one B, the left X, the top Y. The reading's first ten
/// buttons are in that order already. The pad always counts as an Xbox pad
/// (`IsJoystickXbox`): the PC game ships only Xbox button art, and the
/// other path ("Button - Texture Other") has none.
/// With [bindings] that move a button, each of the game's buttons and
/// triggers is the physical one bound to it. A trigger bound to a button
/// is full while pressed, a button bound to a trigger is pressed past half
/// way.
PadState padStateOf(PadReading r, [InputBindings? bindings]) {
  if (bindings == null || bindings.padIdentity) {
    return PadState.of(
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
  }
  final raw = padButtonsOf(r);
  final g = bindings.padButtons(raw);
  double trigger(int game) => switch (bindings.pad[game]) {
    UiInput.padLeftTrigger => r.leftTrigger,
    UiInput.padRightTrigger => r.rightTrigger,
    final b => (raw >> b) & 1 != 0 ? 1 : 0,
  };
  return PadState.of(
    buttons: g & 0x3ff,
    up: (g >> 10) & 1 != 0,
    down: (g >> 11) & 1 != 0,
    left: (g >> 12) & 1 != 0,
    right: (g >> 13) & 1 != 0,
    leftStick: r.leftStick,
    rightStick: r.rightStick,
    lt: trigger(UiInput.padLeftTrigger),
    rt: trigger(UiInput.padRightTrigger),
  );
}

/// The buttons of [r], bit n for the pad code n of [UiInput.pad], the
/// triggers pressed past half way.
int padButtonsOf(PadReading r) =>
    (r.buttons & 0x3fff) |
    (r.leftTrigger > 0.5 ? 1 << UiInput.padLeftTrigger : 0) |
    (r.rightTrigger > 0.5 ? 1 << UiInput.padRightTrigger : 0);

/// What the player hands the game from each frame's pad reading: a new pad
/// state when it changed, the idle pad once when the pad went away (its
/// held buttons let go), nothing before the first pad.
class PadFeed {
  PadState? _last;

  /// The player's pad bindings, none for the game's own buttons.
  InputBindings? bindings;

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
    final p = padStateOf(r, bindings);
    if (p == _last) return null;
    return _last = p;
  }
}

/// The menus' buttons of [r]: the d-pad or the left stick past half way to
/// move, A to accept, B to go back and the shoulders for the tabs.
UiPadButtons menuPadButtons(PadReading r) {
  final (x, y) = r.leftStick;
  return UiPadButtons(
    up: r.pressed(PadButton.dpadUp) || y > 0.5,
    down: r.pressed(PadButton.dpadDown) || y < -0.5,
    left: r.pressed(PadButton.dpadLeft) || x < -0.5,
    right: r.pressed(PadButton.dpadRight) || x > 0.5,
    accept: r.pressed(PadButton.a),
    back: r.pressed(PadButton.b),
    tabLeft: r.pressed(PadButton.leftShoulder),
    tabRight: r.pressed(PadButton.rightShoulder),
    raw: padButtonsOf(r),
  );
}
