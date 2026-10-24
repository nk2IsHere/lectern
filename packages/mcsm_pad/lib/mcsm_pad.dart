/// The host's game pads (desktop): gilrs through a small Rust library, read
/// once a frame. The player turns a reading into the engine's pad state;
/// what the game does with it is `mcsm_game`'s pad poll.
library;

import 'dart:convert';
import 'dart:ffi';

import 'src/native.dart';

/// A pad's buttons in [PadReading.buttons]' bit order.
enum PadButton {
  a,
  b,
  x,
  y,
  leftShoulder,
  rightShoulder,
  back,
  start,
  leftStick,
  rightStick,
  dpadUp,
  dpadDown,
  dpadLeft,
  dpadRight,
}

/// One reading of the pad in use: the standard (Xbox) layout, sticks −1…1
/// with y up, triggers 0…1.
class PadReading {
  const PadReading({
    required this.connected,
    this.xbox = false,
    this.buttons = 0,
    this.leftStick = (0, 0),
    this.rightStick = (0, 0),
    this.leftTrigger = 0,
    this.rightTrigger = 0,
    this.name = '',
  });

  /// No pad connected (or no pad support on this machine).
  static const none = PadReading(connected: false);

  final bool connected;

  /// A Microsoft (Xbox) pad, by its USB vendor.
  final bool xbox;
  final int buttons;
  final (double, double) leftStick, rightStick;
  final double leftTrigger, rightTrigger;
  final String name;

  bool pressed(PadButton b) => (buttons >> b.index) & 1 != 0;
}

/// The host's pads. The first [read] starts gilrs.
class HostPads {
  bool _unavailable = false;

  /// gilrs could not start: pads are never read.
  bool get unavailable => _unavailable;

  /// The pad in use now: the last one a button or stick moved on, else the
  /// first connected one.
  PadReading read() {
    if (_unavailable) return PadReading.none;
    final NativePadReading r;
    try {
      r = padRead();
    } on Object {
      // The library failed to load: no pads.
      _unavailable = true;
      return PadReading.none;
    }
    if (r.unavailable != 0) {
      _unavailable = true;
      return PadReading.none;
    }
    if (r.connected == 0) return PadReading.none;
    final name = <int>[];
    for (var i = 0; i < 64 && r.name[i] != 0; i++) {
      name.add(r.name[i]);
    }
    return PadReading(
      connected: true,
      xbox: r.xbox != 0,
      buttons: r.buttons,
      leftStick: (r.leftX, r.leftY),
      rightStick: (r.rightX, r.rightY),
      leftTrigger: r.leftTrigger,
      rightTrigger: r.rightTrigger,
      name: utf8.decode(name, allowMalformed: true),
    );
  }
}
