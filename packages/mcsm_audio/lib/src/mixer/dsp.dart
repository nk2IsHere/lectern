import 'dart:typed_data';
import '../engine/libm.dart' as libm;

/// The mixer rate.
const mixRate = 48000;

/// An FMOD built-in DSP, rebuilt from the FMOD oracle's measurements of the
/// game's FMOD 1.06.02 (see formats/telltale/fmod-runtime.md, "Built-in DSPs").
/// Parameters use FMOD's indices; buffers are stereo, interleaved, processed in
/// place.
abstract class Dsp {
  Dsp(List<double> defaults) : params = [...defaults];

  final List<double> params;

  void set(int index, double value) {
    if (index < 0 || index >= params.length) return;
    if (params[index] == value) return;
    params[index] = value;
    changed(index);
  }

  double get(int index) => params[index];

  /// A parameter changed: recompute coefficients.
  void changed(int index) {}

  /// [frames] of silence went by unprocessed (a skipped strip): advance
  /// envelopes and phases as silence would.
  void idle(int frames) {}

  /// Sound still held inside (a delay line) that silence in would bring
  /// out: the strip must keep processing.
  bool get ringing => false;

  /// Processes [frames] frames of [buf]. [mono]: the signal is mono, held
  /// dual-mono (L = R). Returns whether the output is still mono.
  bool process(Float32List buf, int frames, {bool mono = false});
}

/// dB → amplitude; −80 dB and below is silence.
double dbGain(double db) => db <= -80 ? 0 : libm.dpow(10, db / 20);

/// A one-pole smoothing coefficient for time constant [ms].
double onePole(double ms) =>
    ms <= 0 ? 1 : 1 - libm.exp(-1 / (ms * 1e-3 * mixRate));
