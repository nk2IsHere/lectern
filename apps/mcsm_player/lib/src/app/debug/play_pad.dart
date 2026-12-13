// MCSM_PLAY_PAD: a pad of the run's own in place of the host's, for
// unattended checks of the pad's prompts and menus. The player reads it as
// it reads a pad that SDL finds, so the glyphs take its maker's style and
// the game receives its buttons. MCSM_PLAY_PRESS presses its buttons.
import 'dart:async';
import 'dart:io';

import 'package:prismarine_pad/prismarine_pad.dart';

/// The pad of `MCSM_PLAY_PAD`, either `playstation`, `xbox` or `nintendo`
/// for a common pad of that maker, or `<guid>:<name>` with the SDL GUID of
/// 32 hex digits.
final class PlayPad extends HostPads {
  PlayPad(this.device);

  /// The pad of the environment, made once, or null without one. Throws a
  /// [FormatException] for a value it does not know.
  static final PlayPad? shared = () {
    final spec = Platform.environment['MCSM_PLAY_PAD'];
    if (spec == null || spec.isEmpty) return null;
    return PlayPad(deviceOf(spec));
  }();

  /// The device of a `MCSM_PLAY_PAD` value.
  static PadDevice deviceOf(String spec) {
    if (_known[spec] case final d?) return d;
    final i = spec.indexOf(':');
    final uuid = i < 0 ? '' : spec.substring(0, i);
    if (!RegExp(r'^[0-9a-fA-F]{32}$').hasMatch(uuid)) {
      throw FormatException(
        'MCSM_PLAY_PAD: no pad $spec. Give playstation, xbox, nintendo or '
        '<guid of 32 hex digits>:<name>.',
      );
    }
    return PadDevice(uuid: uuid, name: spec.substring(i + 1));
  }

  // The USB vendors are Sony's 054c, Microsoft's 045e and Nintendo's 057e,
  // in the GUID's bytes 4 and 5.
  static const _known = {
    'playstation': PadDevice(
      uuid: '030000004c050000e60c000000000000',
      name: 'DualSense Wireless Controller',
    ),
    'xbox': PadDevice(
      uuid: '030000005e040000120b000000000000',
      name: 'Xbox Series X Controller',
    ),
    'nintendo': PadDevice(
      uuid: '030000007e0500000920000000000000',
      name: 'Nintendo Switch Pro Controller',
    ),
  };

  final PadDevice device;

  int _buttons = 0;
  (double, double) _left = (0, 0), _right = (0, 0);
  double _lt = 0, _rt = 0;

  @override
  bool get unavailable => false;

  @override
  List<PadDevice> devices() => [device];

  @override
  PadReading read() => PadReading(
    connected: true,
    xbox: device.uuid.substring(8, 12) == '5e04',
    buttons: _buttons,
    leftStick: _left,
    rightStick: _right,
    leftTrigger: _lt,
    rightTrigger: _rt,
    name: device.name,
  );

  @override
  void readInto(PadState s) {
    final r = read();
    s
      ..connected = true
      ..buttons = r.buttons
      ..leftX = _left.$1
      ..leftY = _left.$2
      ..rightX = _right.$1
      ..rightY = _right.$2
      ..leftTrigger = _lt
      ..rightTrigger = _rt;
  }

  /// Holds [input] for [seconds] of wall time: a button of [PadButton] by
  /// name, `lt` or `rt` for a trigger, or `lstick` or `rstick` pushed to
  /// ([x], [y]) with y up.
  void press(String input, double seconds, {double x = 0, double y = 0}) {
    void set(bool on) {
      switch (input) {
        case 'lt':
          _lt = on ? 1 : 0;
        case 'rt':
          _rt = on ? 1 : 0;
        case 'lstick':
          _left = on ? (x, y) : (0, 0);
        case 'rstick':
          _right = on ? (x, y) : (0, 0);
        default:
          final bit = 1 << buttonOf(input).index;
          _buttons = on ? _buttons | bit : _buttons & ~bit;
      }
    }

    set(true);
    Timer(Duration(microseconds: (seconds * 1e6).round()), () => set(false));
  }

  /// The button of [name]: `a`, `b`, `x`, `y`, `lb`, `rb`, `back`, `start`,
  /// `ls`, `rs`, `up`, `down`, `left` or `right`. Throws a
  /// [FormatException] for another.
  static PadButton buttonOf(String name) => switch (name) {
    'a' => PadButton.a,
    'b' => PadButton.b,
    'x' => PadButton.x,
    'y' => PadButton.y,
    'lb' => PadButton.leftShoulder,
    'rb' => PadButton.rightShoulder,
    'back' => PadButton.back,
    'start' => PadButton.start,
    'ls' => PadButton.leftStick,
    'rs' => PadButton.rightStick,
    'up' => PadButton.dpadUp,
    'down' => PadButton.dpadDown,
    'left' => PadButton.dpadLeft,
    'right' => PadButton.dpadRight,
    _ => throw FormatException('MCSM_PLAY_PRESS: no pad button $name'),
  };

  /// The inputs that [press] takes besides the buttons.
  static const axes = {'lt', 'rt', 'lstick', 'rstick'};
}
