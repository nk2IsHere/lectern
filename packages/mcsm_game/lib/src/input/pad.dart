// The game pad as the exe reads it (docs/formats/engine-api.md "Game
// pads"): the host's pad state in the shape of DirectInput's DIJOYSTATE2
// for an Xbox 360 pad (the device the exe's enumeration 0x576f20 takes),
// and the poll 0x576370 that turns its changes into engine input events at
// the start of each input dispatch. How the host reads the pad (a
// cross-platform library in the player) is not the exe's; what the engine
// does with the state is.
import 'package:mcsm_lua/mcsm_lua.dart' show f32;
import 'package:mcsm_snap/mcsm_snap.dart';

import '../session/session.dart';
import 'input.dart';

/// One pad state, as DirectInput reports an Xbox 360 pad ("XBOX 360 For
/// Windows", the XUSB driver's DirectInput view).
class PadState {
  const PadState({
    this.buttons = 0,
    this.pov = povCentred,
    this.lx = axisCentre,
    this.ly = axisCentre,
    this.rx = axisCentre,
    this.ry = axisCentre,
    this.z = axisCentre,
    this.xbox = true,
  });

  /// Bit n: DirectInput button n pressed (`rgbButtons[n] & 0x80`). The
  /// XUSB order: 0 A, 1 B, 2 X, 3 Y, 4 LB, 5 RB, 6 Back, 7 Start, 8 left
  /// stick press, 9 right stick press.
  final int buttons;

  /// The hat (`rgdwPOV[0]`): hundredths of a degree clockwise from up, or
  /// [povCentred].
  final int pov;

  /// The axes, 0–65535 with 32767 at rest: the sticks (`lX`, `lY`, `lRx`,
  /// `lRy`; y grows downwards) and both triggers on one axis (`lZ`: the
  /// left trigger pushes it up, the right one down).
  final int lx, ly, rx, ry, z;

  /// The device's name marks it an Xbox pad (`IsJoystickXbox`).
  final bool xbox;

  static const povCentred = 0xFFFFFFFF;
  static const axisCentre = 32767;

  static const buttonA = 0,
      buttonB = 1,
      buttonX = 2,
      buttonY = 3,
      buttonLB = 4,
      buttonRB = 5,
      buttonBack = 6,
      buttonStart = 7,
      buttonL3 = 8,
      buttonR3 = 9;

  /// A pad with nothing pressed and the sticks at rest.
  static const idle = PadState();

  bool pressed(int n) => (buttons >> n) & 1 != 0;

  /// The hat value for a d-pad held as [up], [down], [left], [right] (an
  /// XUSB pad's hat: opposite directions cancel, two neighbours make a
  /// diagonal).
  static int povOf({
    bool up = false,
    bool down = false,
    bool left = false,
    bool right = false,
  }) {
    final y = (up ? 1 : 0) - (down ? 1 : 0);
    final x = (right ? 1 : 0) - (left ? 1 : 0);
    return switch ((x, y)) {
      (0, 1) => 0,
      (1, 1) => 4500,
      (1, 0) => 9000,
      (1, -1) => 13500,
      (0, -1) => 18000,
      (-1, -1) => 22500,
      (-1, 0) => 27000,
      (-1, 1) => 31500,
      _ => povCentred,
    };
  }

  /// A stick or trigger value in −1…1 as its DirectInput axis: 0–65535,
  /// 0 at [axisCentre] (y flipped by the caller).
  static int axisOf(double v) {
    final c = v.isNaN ? 0.0 : v.clamp(-1.0, 1.0);
    return ((c + 1) * 32767.5 - 0.5).round().clamp(0, 65535);
  }

  /// The state of a pad with the sticks [left] and [right] (x right, y up,
  /// −1…1), the triggers [lt] and [rt] (0…1), the buttons and the d-pad.
  factory PadState.of({
    int buttons = 0,
    bool up = false,
    bool down = false,
    bool left = false,
    bool right = false,
    (double, double) leftStick = (0, 0),
    (double, double) rightStick = (0, 0),
    double lt = 0,
    double rt = 0,
    bool xbox = true,
  }) => PadState(
    buttons: buttons,
    pov: povOf(up: up, down: down, left: left, right: right),
    lx: axisOf(leftStick.$1),
    ly: axisOf(-leftStick.$2),
    rx: axisOf(rightStick.$1),
    ry: axisOf(-rightStick.$2),
    // One axis for both: the left trigger up, the right one down.
    z: axisOf(lt.clamp(0.0, 1.0) - rt.clamp(0.0, 1.0)),
    xbox: xbox,
  );

  /// The route's form: `[buttons, pov, lx, ly, rx, ry, z]`, plus a 0 when
  /// the pad isn't an Xbox pad.
  List<int> toJson() => [
    buttons,
    pov == povCentred ? -1 : pov,
    lx,
    ly,
    rx,
    ry,
    z,
    if (!xbox) 0,
  ];

  static PadState fromJson(List<Object?> j) {
    int at(int i, int d) => i < j.length ? (j[i] as num).toInt() : d;
    final pov = at(1, -1);
    return PadState(
      buttons: at(0, 0),
      pov: pov < 0 ? povCentred : pov,
      lx: at(2, axisCentre),
      ly: at(3, axisCentre),
      rx: at(4, axisCentre),
      ry: at(5, axisCentre),
      z: at(6, axisCentre),
      xbox: at(7, 1) != 0,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is PadState &&
      other.buttons == buttons &&
      other.pov == pov &&
      other.lx == lx &&
      other.ly == ly &&
      other.rx == rx &&
      other.ry == ry &&
      other.z == z &&
      other.xbox == xbox;

  @override
  int get hashCode => Object.hash(buttons, pov, lx, ly, rx, ry, z, xbox);

  @override
  String toString() => 'PadState(${toJson()})';
}

/// The poll's own state (the exe's statics around 0xdf8ea8–0xdf8fc4 and
/// 0xd99170–0xd9918c) and the engine's joystick settings.
class PadPoll {
  /// A snapshot of the poll's state.
  void snapWrite(SnapWriter w) {
    w
      ..boolean(enabled)
      ..boolean(found)
      ..boolean(xbox)
      ..list(_buttons, w.boolean)
      ..int_(_pov);
    for (final d in [
      _trigger,
      _lx,
      _ly,
      _rx,
      _ry,
      _lastA,
      cursorX,
      cursorY,
      minX,
      minY,
      maxX,
      maxY,
      _postedX,
      _postedY,
    ]) {
      w.f64(d);
    }
  }

  void snapRead(SnapReader r) {
    enabled = r.boolean();
    found = r.boolean();
    xbox = r.boolean();
    final b = r.list(r.boolean);
    for (var i = 0; i < _buttons.length; i++) {
      _buttons[i] = b[i];
    }
    _pov = r.int_();
    _trigger = r.f64();
    _lx = r.f64();
    _ly = r.f64();
    _rx = r.f64();
    _ry = r.f64();
    _lastA = r.f64();
    cursorX = r.f64();
    cursorY = r.f64();
    minX = r.f64();
    minY = r.f64();
    maxX = r.f64();
    maxY = r.f64();
    _postedX = r.f64();
    _postedY = r.f64();
  }

  /// "Joystick enabled" `[0xd99178]` (initially 1): the left stick posts
  /// 0x400; off, it drives a virtual cursor instead (`InputEnableJoystick`).
  bool enabled = true;

  /// The dead zones `[0xd9917c]`, `[0xd99180]`: 9000/32767 (data). Their
  /// setter 0x576140 has no caller and `InputSetJoystickDeadzone` does
  /// nothing, so they never change.
  static final deadZoneLeft = f32(0.27466657757759094);
  static final deadZoneRight = f32(0.27466657757759094);

  /// A pad was found (`[0xdf8fa2]`): `InputHasJoystick`, the pad codes of
  /// `InputPlatformSupportsEvent`. The exe finds its pad once, at boot; here
  /// it is set when the host first reports one and stays set.
  bool found = false;

  /// The found pad is an Xbox pad (`[0xdf8fa0]`): `IsJoystickXbox`.
  bool xbox = false;

  // The previous poll's values.
  final _buttons = List<bool>.filled(0x42, false); // [0xdf8eb8 + n]
  int _pov = 0; // [0xdf8ea8]: 0 in the BSS, so a first poll releases "up"
  double _trigger = 0; // [0xdf8fb4]
  double _lx = 0, _ly = 0, _rx = 0, _ry = 0; // [0xdf8fa4] … [0xdf8fb0]
  double _lastA = -1; // [0xd9918c]

  // The virtual cursor of a disabled joystick (pixels) and its limits
  // (`InputSetCursorLimits` 0x6fa6e0 → 0x5760e0).
  double cursorX = 640, cursorY = 480; // [0xd99170], [0xd99174]
  double minX = 0, minY = 0, maxX = 1280, maxY = 960;
  double _postedX = 0, _postedY = 0; // [0xdf8fc0], [0xdf8fc4]

  static final _inv255 = f32(0.003921568859368563); // [0xc64e60]
  static final _doubleTime = f32(0.35); // [0xc414d8]

  /// An axis as the poll reads it (0x5764bc): the top byte, × 1/255 − 0.5,
  /// × [scale] (2, or −2 for the trigger), in float32.
  static double axis(int raw, double scale) =>
      f32(f32(f32((raw >> 8) * _inv255) - 0.5) * scale);

  /// The per-axis dead zone (0x5765c8): outside ±dz rescaled to reach ±1 at
  /// the end, inside 0.
  static double dead(double v, double dz) {
    if (v > dz) return f32(f32(v - dz) / f32(1 - dz));
    if (-dz > v) return f32(f32(dz + v) / f32(1 - dz));
    return 0;
  }

  /// The poll 0x576370 over [pad]: the events it posts, in its order, into
  /// [s] (through the platform remap and the gate, as the exe's enqueue).
  void poll(GameSession s, PadState pad) {
    final lx = dead(axis(pad.lx, 2), deadZoneLeft);
    final ly = dead(axis(pad.ly, 2), deadZoneLeft);
    final rx = dead(axis(pad.rx, 2), deadZoneRight);
    final ry = dead(axis(pad.ry, 2), deadZoneRight);
    // The Xbox layout's trigger axis (−2: the left trigger is negative);
    // posted whether or not the joystick is enabled.
    final trigger = axis(pad.z, -2);
    if (trigger != _trigger) {
      s.postEngine(InputEvent(0x402, 0, x: trigger));
      _trigger = trigger;
    }
    if (enabled) {
      if (lx != _lx || ly != _ly) {
        s.postEngine(InputEvent(0x400, 0, x: lx, y: -ly));
        _lx = lx;
        _ly = ly;
      }
      if (rx != _rx || ry != _ry) {
        s.postEngine(InputEvent(0x401, 0, x: rx, y: -ry));
        _rx = rx;
        _ry = ry;
      }
    } else {
      // The left stick moves a cursor of its own and posts it as a mouse
      // move in pixels (y as the stick's, downwards).
      var x = f32(f32(lx * 8) + cursorX), y = f32(f32(ly * 8) + cursorY);
      if (minX > x) x = minX;
      if (minY > y) y = minY;
      if (x > maxX) x = maxX;
      if (y > maxY) y = maxY;
      cursorX = x;
      cursorY = y;
      if (_postedX != x || _postedY != y) {
        _postedX = x;
        _postedY = y;
        s.postEngine(InputEvent(0x310, 0, x: x, y: y));
      }
    }
    // The buttons, in the XUSB order the poll walks (0x576a36).
    for (final (n, code) in _xboxButtons) {
      _button(s, n, code, n < 32 && pad.pressed(n));
    }
    // The hat (0x576b14): each direction a button of its own.
    if (pad.pov != _pov) {
      bool up(int p) => p == 0 || p == 4500 || p == 31500;
      bool down(int p) => p == 18000 || p == 13500 || p == 22500;
      bool right(int p) => p == 9000 || p == 4500 || p == 13500;
      bool left(int p) => p == 27000 || p == 22500 || p == 31500;
      for (final (test, code) in [
        (up, 0x110e),
        (down, 0x110f),
        (right, 0x110d),
        (left, 0x110c),
      ]) {
        final now = test(pad.pov);
        if (now != test(_pov)) _post(s, code, now ? 0 : 1);
      }
      _pov = pad.pov;
    }
  }

  /// The XUSB layout's buttons → platform codes (Back and Start swap their
  /// order against the codes; 0x40/0x41 are the trigger buttons an XUSB pad
  /// never reports).
  static const _xboxButtons = [
    (0, 0x1100),
    (1, 0x1101),
    (2, 0x1102),
    (3, 0x1103),
    (4, 0x1104),
    (5, 0x1105),
    (6, 0x1109),
    (7, 0x1108),
    (8, 0x110a),
    (9, 0x110b),
    (0x40, 0x1106),
    (0x41, 0x1107),
  ];

  /// One button (0x5761b0): a change posts its code, Begin when pressed and
  /// End when released, at cursor 0 with the agent under it. A press of A
  /// within 0.35 s of the last one posts "mouse double left" (0x304, End)
  /// instead.
  void _button(GameSession s, int n, int code, bool down) {
    if (_buttons[n] == down) return;
    _buttons[n] = down;
    if (code == 0x1100 && down) {
      final now = f32(s.clock);
      // 0x57621e: `comiss` against 0.35 ([0xc414d8]).
      if (f32(now - _lastA) <= _doubleTime) {
        _lastA = -1;
        _post(s, 0x304, 1);
        return;
      }
      _lastA = now;
    }
    _post(s, code, down ? 0 : 1);
  }

  void _post(GameSession s, int code, int type) {
    final (x, y) = (s.controls.cursor.x, s.controls.cursor.y);
    s.postEngine(InputEvent(code, type, x: x, y: y, agent: s.pick(x, y)));
  }

  /// The pad was let go of (the host lost it): every held button and
  /// direction released, the sticks and trigger back at rest, as the next
  /// poll of an idle pad posts them.
  static const released = PadState.idle;
}
