import 'dart:typed_data';

import '../pcm_source.dart';
import 'instance.dart';
import 'model.dart';
import 'rng.dart';

/// Loads a waveform's samples (decoding is the host's: `mcsm_audio_out`);
/// null when it can't.
typedef SampleLoader = PcmSource? Function(EventBank bank, WaveformDef w);

/// Plays FMOD Studio events from the slice's converted banks, deterministically
/// at 48 kHz (plan 3d Task 4). Each instance renders into its input bus's
/// mixer bus; the mixer graph (Task 5) takes it from there.
class EventPlayer {
  EventPlayer(
    List<EventBank> banks,
    this.loadSample, {
    this.seed = 0,
    this.log,
  }) {
    for (final b in banks) {
      for (final MapEntry(:key, :value) in b.byPath.entries) {
        _events.putIfAbsent(key, () => (b, value));
      }
    }
  }

  final SampleLoader loadSample;
  final int seed;
  final void Function(String message)? log;
  final _events = <String, (EventBank, EventDef)>{};
  final _samples = <String, PcmSource?>{};
  int _started = 0;

  /// Live instances, in start order.
  final instances = <EventInstance>[];

  /// Each problem once: unknown events, missing samples, unsupported content.
  final problems = <String>{};

  void problem(String message) {
    if (problems.add(message)) log?.call(message);
  }

  bool has(String path) => _events.containsKey(path);
  EventDef? event(String path) => _events[path]?.$2;

  /// Starts [path] [seek] seconds into its timeline; [programmer] is the
  /// sound its programmer instruments play. Null (and a problem) for an
  /// unknown event.
  EventInstance? start(String path, {double seek = 0, PcmSource? programmer}) {
    final hit = _events[path];
    if (hit == null) {
      problem('unknown event $path');
      return null;
    }
    final i = EventInstance(
      this,
      hit.$1,
      hit.$2,
      Rng(seed * 0x9e3779b1 + ++_started),
      programmer: programmer,
      seek: seek,
    );
    instances.add(i);
    return i;
  }

  /// [w]'s samples, loaded once.
  PcmSource? sample(EventBank bank, WaveformDef w) {
    final key =
        '${bank.name}/${w.file ?? w.name}${w.streamed ? '#stream' : ''}';
    return _samples.putIfAbsent(key, () {
      final s = loadSample(bank, w);
      if (s == null) problem('no sample ${w.file ?? w.name} (${bank.name})');
      return s;
    });
  }

  /// Forgets the loaded samples (a scene change in real time: the host's
  /// cache keeps what is still wanted; playing instances keep their own).
  void forgetSamples() => _samples.clear();

  /// Renders [frames] of every live instance, summed per output bus path
  /// (stereo, interleaved); finished instances are dropped.
  Map<String, Float32List> render(int frames) {
    final out = <String, Float32List>{};
    for (final i in [...instances]) {
      final buf = out.putIfAbsent(i.outputPath, () => Float32List(frames * 2));
      i.render(buf, frames);
      for (final MapEntry(:key, :value) in i.sendOutputs.entries) {
        final o = out.putIfAbsent(key, () => Float32List(frames * 2));
        for (var k = 0; k < value.length; k++) {
          o[k] += value[k];
        }
      }
      if (i.isDone) instances.remove(i);
    }
    return out;
  }
}
