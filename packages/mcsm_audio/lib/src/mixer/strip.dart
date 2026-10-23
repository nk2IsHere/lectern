import 'dart:math' as math;
import 'dart:typed_data';

import '../events/model.dart';
import 'dsp.dart';
import 'dsp_dynamics.dart';
import 'dsp_effects.dart';
import 'dsp_filters.dart';
import 'dsp_reverb.dart';

/// A property's current value on a mixer object (a bus's volume, a send's
/// level, an effect's parameter 1000 + n), or null for its stored value.
typedef PropertyValue = double? Function(String owner, int index);

/// Where a strip's sends and sidechain taps deliver this block.
abstract class StripSink {
  /// [buf] (stereo; [mono] when dual-mono) × the send level, into the return
  /// bus [returnBus] (its path, when known, is [returnPath]).
  void send(String returnBus, String? returnPath, Float32List buf, bool mono);

  /// A sidechain tap feeding the compressors [targets] (effect GUIDs).
  void sidechain(List<String> targets, Float32List buf);
}

/// FMOD's default mono → stereo upmix (and the matching downmix) per side
/// (O on a low-level channel; INFERRED for bus connections).
const upmixGain = math.sqrt1_2;

/// A bus: input sum, effect chain (pre-fader effects, the fader, post-fader
/// effects; sends and sidechain taps where they sit), output. Buffers are
/// stereo; a mono bus (inputChannelLayout 2) holds its signal dual-mono.
class BusStrip {
  BusStrip(this.def, {void Function(String)? problem})
    : mono = def.inputChannelLayout == 2 {
    final pre = <_Stage>[], post = <_Stage>[];
    for (final fx in def.effects) {
      if (fx['bypass'] == true) continue;
      final stage = _stage(fx, problem);
      if (stage == null) continue;
      (fx['prefader'] == true ? pre : post).add(stage);
    }
    _stages = [...pre, _Fader(), ...post];
  }

  final BusDef def;

  /// The bus's input format is mono.
  final bool mono;
  late final List<_Stage> _stages;
  Float32List input = Float32List(0), output = Float32List(0);

  /// The block's output is mono (dual-mono).
  bool outputMono = false;
  double? _gain;

  /// A gain ramp the owner applies at the fader this block, on top of the
  /// bus volume: an event's master track takes the EventInstance volume
  /// there, so post-fader sends and effects follow it and pre-fader ones
  /// don't [O: FMOD 1.06, `SFX_Waterfall`'s post-fader reverb send at
  /// instance volume 0.04 renders 28.0 dB below volume 1 in total;
  /// `SFX_batSquak_Multi`'s pre-fader send keeps its level].
  double faderFrom = 1, faderTo = 1;

  String get guid => def.guid;

  /// The DSP of effect [guid] here, or null.
  Dsp? effect(String guid) {
    for (final s in _stages) {
      if (s case _Effect(guid: final g, :final dsp) when g == guid) return dsp;
    }
    return null;
  }

  /// The PAN DSPs here (they take the event's 3D position).
  Iterable<Pan> get pans sync* {
    for (final s in _stages) {
      if (s case _Effect(:final Pan dsp)) yield dsp;
    }
  }

  /// Compressors here, by effect GUID (sidechain targets).
  Iterable<(String, Compressor)> get compressors sync* {
    for (final s in _stages) {
      if (s case _Effect(:final guid, :final Compressor dsp)) yield (guid, dsp);
    }
  }

  void begin(int frames) {
    if (input.length != frames * 2) {
      input = Float32List(frames * 2);
      output = Float32List(frames * 2);
    } else {
      input.fillRange(0, input.length, 0);
    }
  }

  /// Adds [buf] (stereo; dual-mono when [srcMono]) into the input, with the
  /// format rule: mono into stereo upmixes, stereo into mono downmixes.
  void add(Float32List buf, int frames, {bool srcMono = false}) {
    if (srcMono == mono) {
      for (var i = 0; i < frames * 2; i++) {
        input[i] += buf[i];
      }
    } else if (srcMono) {
      for (var i = 0; i < frames * 2; i++) {
        input[i] += buf[i] * upmixGain;
      }
    } else {
      for (var i = 0; i < frames; i++) {
        final m = (buf[i * 2] + buf[i * 2 + 1]) * upmixGain;
        input[i * 2] += m;
        input[i * 2 + 1] += m;
      }
    }
  }

  double _lastPeak = 0;

  /// The peak of the last block's final 64 frames.
  double _endPeak = 0;

  /// Nothing sounds here at the end of the last block or is held inside
  /// (effect tails have died away).
  bool get quiet => _endPeak < 1e-7 && !_keyed;

  /// A compressor here has a sidechain key this block (it must track it).
  bool get _keyed {
    for (final (_, c) in compressors) {
      if (c.useSidechain && c.sidechain != null) return true;
    }
    for (final s in _stages) {
      if (s case _Effect(:final dsp) when dsp.ringing) return true;
    }
    return false;
  }

  /// Runs the chain over this block's input into [output]. A silent input
  /// whose last output had died away (< 1e-7, so tails finish) skips it.
  void process(int frames, PropertyValue prop, StripSink sink) {
    var inPeak = 0.0;
    for (var i = 0; i < frames * 2; i++) {
      final a = input[i].abs();
      if (a > inPeak) inPeak = a;
    }
    if (inPeak == 0 && _lastPeak < 1e-7 && !_keyed) {
      for (final st in _stages) {
        switch (st) {
          // The fader keeps following its target while skipped, so a change
          // made in silence holds when sound resumes (no stale ramp).
          case _Fader():
            _gain = dbGain(prop(guid, 0) ?? def.volume);
          case _Effect(:final dsp):
            dsp.idle(frames);
          case _Send() || _Tap():
        }
      }
      output.fillRange(0, frames * 2, 0);
      outputMono = mono;
      _endPeak = 0;
      return;
    }
    output.setRange(0, frames * 2, input);
    var m = mono;
    for (final s in _stages) {
      switch (s) {
        case _Fader():
          final g = dbGain(prop(guid, 0) ?? def.volume);
          final g0 = _gain ?? g;
          _gain = g;
          final e0 = faderFrom, e1 = faderTo;
          for (var i = 0; i < frames; i++) {
            final k =
                (g0 + (g - g0) * (i / frames)) *
                (e0 + (e1 - e0) * (i / frames));
            output[i * 2] *= k;
            output[i * 2 + 1] *= k;
          }
        case _Effect(:final guid, :final dsp):
          for (var i = 0; i < dsp.params.length; i++) {
            if (prop(guid, 1000 + i) case final v?) dsp.set(i, v);
          }
          m = dsp.process(output, frames, mono: m);
        case _Send(
          :final guid,
          :final returnBus,
          :final returnPath,
          :final level,
        ):
          final g = dbGain(prop(guid, 0) ?? level);
          if (g == 0) break;
          final b = Float32List(frames * 2);
          for (var i = 0; i < frames * 2; i++) {
            b[i] = output[i] * g;
          }
          sink.send(returnBus, returnPath, b, m);
        case _Tap(:final targets):
          sink.sidechain(
            targets,
            Float32List.fromList(output.sublist(0, frames * 2)),
          );
      }
    }
    outputMono = m;
    var outPeak = 0.0, endPeak = 0.0;
    final end = math.max(0, frames - 64) * 2;
    for (var i = 0; i < frames * 2; i++) {
      final a = output[i].abs();
      if (a > outPeak) outPeak = a;
      if (i >= end && a > endPeak) endPeak = a;
    }
    _lastPeak = outPeak;
    _endPeak = endPeak;
  }

  static _Stage? _stage(
    Map<String, Object?> fx,
    void Function(String)? problem,
  ) {
    final guid = fx['guid'] as String;
    switch (fx['kind']) {
      case 'send':
        return _Send(
          guid,
          fx['returnBus'] as String,
          fx['returnPath'] as String?,
          ((fx['level'] as num?) ?? -80).toDouble(),
        );
      case 'sidechain':
        if (fx['active'] == false) return null;
        return _Tap([...(fx['targets'] as List? ?? const []).cast<String>()]);
      case 'builtin' || 'plugin':
        final dsp = createDsp(fx);
        if (dsp == null) {
          problem?.call(
            'unsupported effect ${fx['dspType'] ?? fx['plugin'] ?? fx['name']}',
          );
          return null;
        }
        return _Effect(guid, dsp);
    }
    return null;
  }
}

/// A DSP for an effect record, with its stored parameters applied.
Dsp? createDsp(Map<String, Object?> fx) {
  final Dsp? dsp = switch (fx['kind']) {
    'builtin' => switch (fx['dspType']) {
      3 => Lowpass(),
      5 => Highpass(),
      6 => Echo(),
      8 => Flange(),
      14 => Chorus(),
      9 => Distortion(),
      12 => ParamEq(),
      11 => Limiter(),
      18 => Compressor(),
      19 => SfxReverb(),
      22 => Tremolo(),
      27 => Pan(),
      28 => ThreeEq(),
      _ => null,
    },
    'plugin' when '${fx['plugin']} ${fx['name']}'.contains('Tremolo') =>
      Tremolo(),
    'plugin' when '${fx['plugin']} ${fx['name']}'.contains('Distortion') =>
      Distortion(),
    _ => null,
  };
  if (dsp == null) return null;
  for (final (i, p)
      in (fx['parameters'] as List? ?? const []).cast<Map>().indexed) {
    switch (p['type']) {
      case 0 || 1:
        dsp.set(i, (p['value'] as num).toDouble());
      case 2:
        dsp.set(i, p['value'] == true ? 1 : 0);
      case 3:
        // The compressor's sidechain blob: int enable.
        if (dsp is Compressor && i == 5) {
          dsp.useSidechain = '${p['data']}'.startsWith('01');
        }
    }
  }
  return dsp;
}

sealed class _Stage {}

class _Fader extends _Stage {}

class _Effect extends _Stage {
  _Effect(this.guid, this.dsp);
  final String guid;
  final Dsp dsp;
}

class _Send extends _Stage {
  _Send(this.guid, this.returnBus, this.returnPath, this.level);
  final String guid, returnBus;
  final String? returnPath;
  final double level;
}

class _Tap extends _Stage {
  _Tap(this.targets);
  final List<String> targets;
}
