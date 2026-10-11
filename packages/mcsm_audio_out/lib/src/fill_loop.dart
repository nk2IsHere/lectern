import 'dart:async';
import 'dart:typed_data';

/// Keeps rendered − consumed ≥ [lead] seconds (48 kHz) by rendering
/// [block]-frame blocks into [push], polled every [period] on the isolate
/// that owns it — the render isolate, so UI-isolate hitches can't starve the
/// stream.
class FillLoop {
  FillLoop({
    required double Function() consumed,
    required Float32List Function(int frames) render,
    required void Function(Float32List block) push,
    required this.lead,
    required this.block,
    this.period = const Duration(milliseconds: 5),
  }) : _consumed = consumed,
       _render = render,
       _push = push;

  final double Function() _consumed;
  final Float32List Function(int frames) _render;
  final void Function(Float32List block) _push;
  final double lead;
  final int block;
  final Duration period;

  Timer? _timer;
  var _stopped = false;
  var _requested = 0;

  /// Frames rendered and pushed so far.
  int get requestedFrames => _requested;

  /// One poll: render until the lead is met.
  void fill() {
    if (_stopped) return;
    while (_requested / 48000 - _consumed() < lead) {
      _push(_render(block));
      _requested += block;
    }
  }

  /// Fills now and every [period].
  void start() {
    fill();
    _timer ??= Timer.periodic(period, (_) => fill());
  }

  /// Stops for good: [fill] does nothing afterwards.
  void stop() {
    _stopped = true;
    _timer?.cancel();
    _timer = null;
  }
}
