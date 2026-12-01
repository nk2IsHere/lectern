// The output pass of one renderer: the uniform block of
// shaders/frame/Frame/output.frag, with the peak eased to the display's.
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_look_scene/mcsm_look_scene.dart';
import 'package:prismarine_render/prismarine_render.dart' show PresentProgram;

import 'hdr_display.dart';

/// The output pass of one renderer for [HdrDisplay].
class HdrRenderer extends FrameOutputRenderer {
  HdrRenderer(this._display, {required bool displayValues}) {
    _values[1] = displayValues ? 1 : 0;
  }

  final HdrDisplay _display;

  /// The block `FrameOutput`: the brightness's exponent, the back buffer's
  /// kind, the peak over paper white, the switch that leaves out the curve
  /// and the black level.
  final _values = Float32List(8);
  late final _program = PresentProgram(
    vertex: 'Frame/output.vert',
    pixel: 'Frame/output.frag',
    block: 'FrameOutput',
    values: _values.buffer.asUint8List(),
  );

  /// The peak in use, which eases to a new value over half a second.
  double _peak = -1;
  final _clock = Stopwatch();

  @override
  PresentProgram? next(double brightness) {
    final target = _display.peak;
    final dt = _clock.elapsedMicroseconds / 1e6;
    _clock
      ..reset()
      ..start();
    _peak = _peak < 0 || _display.capturePeak != null
        ? target
        : _peak + (target - _peak) * math.min(1, dt / 0.5);
    _values
      ..[0] = brightness
      ..[2] = _peak
      ..[3] = _peak <= 0 ? 1 : 0
      ..[4] = _display.capturePeak != null ? 0 : _display.black;
    return _program;
  }
}
