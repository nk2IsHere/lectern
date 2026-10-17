import 'dart:math' as math;
import 'dart:typed_data';

import 'biquad.dart';
import 'dsp.dart';
import '../libm.dart' as libm;

/// FMOD_DSP_TYPE_HIGHPASS (5): cutoff Hz (0), resonance (1). One RBJ
/// high-pass biquad with Q = resonance (O: an impulse matches to 16-bit at
/// 500 Hz/1 and 2 kHz/3).
class Highpass extends Dsp {
  Highpass() : super([5000, 1]) {
    _update();
  }
  final _s = Biquad();

  @override
  void changed(int index) => _update();

  void _update() => _s.highpass(params[0], math.max(params[1], 0.01));

  @override
  bool process(Float32List buf, int frames, {bool mono = false}) {
    for (var i = 0; i < frames * 2; i++) {
      buf[i] = _s.tick(i & 1, buf[i]);
    }
    return mono;
  }
}

/// FMOD_DSP_TYPE_PARAMEQ (12): centre Hz (0), bandwidth (1), gain dB (2).
/// One RBJ peaking biquad with A = 10^(gain/20) and Q = 1/bandwidth (O: the
/// impulse responses at 1 kHz/1/+6 and 300 Hz/2.5/−12 match to 16-bit; the
/// centre moves by twice the gain).
class ParamEq extends Dsp {
  ParamEq() : super([8000, 1, 0]) {
    _update();
  }
  final _s = Biquad();

  @override
  void changed(int index) => _update();

  void _update() => _s.peaking(params[0], params[1], params[2]);

  @override
  bool process(Float32List buf, int frames, {bool mono = false}) {
    if (params[2] == 0) return mono;
    for (var i = 0; i < frames * 2; i++) {
      buf[i] = _s.tick(i & 1, buf[i]);
    }
    return mono;
  }
}

/// FMOD_DSP_TYPE_DISTORTION (9), also Studio's "FMOD Distortion": level (0).
/// y = (1 + k)·x / (1 + k·|x|), k = 2·level / (1 − level) (O: a −1..1 ramp
/// matches to 16-bit at levels 0, 0.225 and 0.5).
class Distortion extends Dsp {
  Distortion() : super([0.5]);

  @override
  bool process(Float32List buf, int frames, {bool mono = false}) {
    final l = params[0].clamp(0.0, 0.9999);
    if (l == 0) return mono;
    final k = 2 * l / (1 - l);
    for (var i = 0; i < frames * 2; i++) {
      final x = buf[i];
      buf[i] = (1 + k) * x / (1 + k * x.abs());
    }
    return mono;
  }
}

/// A stereo delay line, sized on demand.
class _Line {
  Float32List _b = Float32List(2);
  int _w = 0;

  void size(int frames) {
    if (_b.length >= (frames + 2) * 2) return;
    _b = Float32List((frames + 2) * 2);
    _w = 0;
  }

  int get frames => _b.length ~/ 2;

  void write(int ch, double v) => _b[_w * 2 + ch] = v;

  /// The sample written [d] frames ago (0 = this frame's write).
  double read(int ch, int d) {
    var i = _w - d;
    if (i < 0) i += frames;
    return _b[i * 2 + ch];
  }

  void advance() {
    if (++_w == frames) _w = 0;
  }

  void clear() => _b.fillRange(0, _b.length, 0);
}

/// FMOD_DSP_TYPE_ECHO (6): delay ms (0), feedback % (1), dry dB (2), wet dB
/// (3). out = dry·x + wet·line, line[n] = x[n − D] + feedback·line[n − D],
/// D = delay·48 samples (O: impulse taps at exactly 460 ms × 48, each
/// feedback × the last; dry and wet in dB, −80 = off).
class Echo extends Dsp {
  Echo() : super([500, 50, 0, 0]) {
    _update();
  }
  final _line = _Line();
  int _d = 1;

  /// Frames since the line last took in sound.
  int _quiet = 1 << 30;

  @override
  void changed(int index) {
    if (index == 0) _update();
  }

  void _update() {
    _d = math.max(1, (params[0] * mixRate / 1000).round());
    _line.size(_d);
  }

  @override
  bool get ringing => _quiet < _d;

  @override
  void idle(int frames) => _quiet += frames;

  @override
  bool process(Float32List buf, int frames, {bool mono = false}) {
    final fb = params[1].clamp(0, 100) / 100;
    final dry = dbGain(params[2]), wet = dbGain(params[3]);
    for (var i = 0; i < frames; i++) {
      var loud = false;
      for (var ch = 0; ch < 2; ch++) {
        final x = buf[i * 2 + ch];
        // The line holds x + feedback·(its own output), D frames back.
        final out = _line.read(ch, _d);
        final w = x + fb * out;
        _line.write(ch, w);
        if (w.abs() > 1e-9) loud = true;
        buf[i * 2 + ch] = dry * x + wet * out;
      }
      _line.advance();
      _quiet = loud ? 0 : _quiet + 1;
    }
    return mono;
  }
}

/// FMOD_DSP_TYPE_FLANGE (8): mix % (0), depth (1), rate Hz (2). out =
/// (1 − mix)·x + mix·x[n − d], d = 480·(1 − cos 2πφ) samples (0–20 ms),
/// read with linear interpolation; φ is a float32 phase that starts at 0,
/// steps by rate/48000 per sample and wraps at 1. Depth changes nothing in
/// 1.06.02 (O: impulse trains at 0.1 and 0.25 Hz match the delay to 0.1
/// sample over 10 s with the float32 phase; depth 1, 0.4 and 0.05 render
/// identically).
class Flange extends Dsp {
  Flange() : super([50, 1, 0.1]) {
    _line.size(_max + 2);
  }
  static const _max = 960;
  final _line = _Line();
  double _phase = 0;
  int _quiet = 1 << 30;

  @override
  bool get ringing => _quiet < _max + 2;

  @override
  void idle(int frames) {
    _quiet += frames;
    _advance(frames);
  }

  void _advance(int frames) {
    final inc = _f32(params[2] / mixRate);
    var p = _phase;
    for (var i = 0; i < frames; i++) {
      p = _f32(p + inc);
      if (p >= 1) p = _f32(p - 1);
    }
    _phase = p;
  }

  static final _bits = Float32List(1);
  static double _f32(double v) {
    _bits[0] = v;
    return _bits[0];
  }

  @override
  bool process(Float32List buf, int frames, {bool mono = false}) {
    final mix = params[0].clamp(0, 100) / 100;
    final inc = _f32(params[2] / mixRate);
    var p = _phase;
    for (var i = 0; i < frames; i++) {
      final d = _max / 2 * (1 - libm.cos(2 * math.pi * p));
      final k = d.floor();
      final fr = d - k;
      var loud = false;
      for (var ch = 0; ch < 2; ch++) {
        final x = buf[i * 2 + ch];
        _line.write(ch, x);
        if (x.abs() > 1e-9) loud = true;
        final a = _line.read(ch, k), b = _line.read(ch, k + 1);
        buf[i * 2 + ch] = (1 - mix) * x + mix * (a + (b - a) * fr);
      }
      _line.advance();
      _quiet = loud ? 0 : _quiet + 1;
      p = _f32(p + inc);
      if (p >= 1) p = _f32(p - 1);
    }
    _phase = p;
    return mono;
  }
}
