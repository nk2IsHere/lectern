// The device that the menus show their glyphs for, which is the one the
// player touched last, and the style of the pad in use.
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:mcsm_ui/mcsm_ui.dart';
import 'package:prismarine_pad/prismarine_pad.dart';

/// Sets [UiActiveInput] from the pad's readings and from the keyboard's
/// and the mouse's events. A pad counts once a button is pressed or a stick
/// or trigger passes [push]. It counts again only after all of them are
/// back under [rest]. The mouse counts after [travel] logical pixels of moves.
final class ActiveInputWatch {
  ActiveInputWatch._();

  /// The watch of the app.
  static final shared = ActiveInputWatch._();

  static const push = 0.5, rest = 0.3, travel = 24.0;

  /// A single move longer than this, in logical pixels, is the cursor put
  /// in place by the player and not a hand on the mouse.
  static const _jump = 200.0;

  bool _started = false, _held = false;
  double _moved = 0;
  String _name = '';

  /// Starts to watch the keyboard and the mouse.
  void start() {
    if (_started) return;
    _started = true;
    HardwareKeyboard.instance.addHandler(_key);
    GestureBinding.instance.pointerRouter.addGlobalRoute(_pointer);
  }

  void stop() {
    if (!_started) return;
    _started = false;
    HardwareKeyboard.instance.removeHandler(_key);
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_pointer);
  }

  /// Takes a reading [r] of the pad in use from [pads].
  void pad(PadReading r, HostPads pads) {
    if (!r.connected) {
      _held = false;
      return;
    }
    if (r.name != _name) _styleOf(r.name, pads);
    final (lx, ly) = r.leftStick;
    final (rx, ry) = r.rightStick;
    final level = math.max(
      math.max(math.max(lx.abs(), ly.abs()), math.max(rx.abs(), ry.abs())),
      math.max(r.leftTrigger, r.rightTrigger),
    );
    final held = r.buttons != 0 || level > (_held ? rest : push);
    if (held && !_held) {
      _moved = 0;
      if (!UiActiveInput.pad) UiActiveInput.use(pad: true);
    }
    _held = held;
  }

  // alloc-cold: once each time the pad in use changes.
  void _styleOf(String name, HostPads pads) {
    _name = name;
    var vendor = 0;
    for (final d in pads.devices()) {
      if (d.name == name) vendor = padVendor(d.uuid);
    }
    UiActiveInput.padType = uiPadStyleOf(name, vendor);
    UiActiveInput.use(pad: UiActiveInput.pad);
  }

  bool _key(KeyEvent e) {
    if (e is KeyDownEvent) _keys();
    return false;
  }

  void _pointer(PointerEvent e) {
    if (e.synthesized || e.kind == PointerDeviceKind.touch) return;
    switch (e) {
      case PointerDownEvent() || PointerScrollEvent():
        _keys();
      case PointerHoverEvent() || PointerMoveEvent():
        final d = e.delta.distance;
        if (d > _jump) return;
        _moved += d;
        if (_moved > travel) _keys();
      default:
    }
  }

  void _keys() {
    _moved = 0;
    if (UiActiveInput.pad) UiActiveInput.use(pad: false);
  }
}

/// The USB vendor id in an SDL GUID of 32 hex digits. A USB or Bluetooth
/// device's GUID holds the vendor in its bytes 4 and 5 with bytes 6 and 7
/// zero, and a GUID of another form gives 0.
int padVendor(String uuid) {
  if (uuid.length != 32 || uuid.substring(12, 16) != '0000') return 0;
  return int.tryParse(
        uuid.substring(10, 12) + uuid.substring(8, 10),
        radix: 16,
      ) ??
      0;
}
