import 'dart:typed_data';

import 'events/instance.dart';
import 'events/model.dart';
import 'events/player.dart';
import 'mixer/graph.dart';
import 'mixer/snapshot.dart';
import 'pcm_source.dart';

/// What the runtime asks of the audio (sendable to a render isolate).
sealed class AudioCommand {
  const AudioCommand(this.id);

  /// The instance (event or snapshot) the command addresses.
  final int id;
}

/// Starts event [path] [seek] seconds in; [voice] names the programmer sound
/// (a voice file the engine's voice loader resolves).
class StartEvent extends AudioCommand {
  const StartEvent(super.id, this.path, {this.seek = 0, this.voice});
  final String path;
  final double seek;
  final String? voice;
}

class SetParameter extends AudioCommand {
  const SetParameter(super.id, this.name, this.value);
  final String name;
  final double value;
}

/// EventInstance volume (linear).
class SetVolume extends AudioCommand {
  const SetVolume(super.id, this.volume);
  final double volume;
}

class StopEvent extends AudioCommand {
  const StopEvent(super.id, {this.fade = true});
  final bool fade;
}

class StartSnapshot extends AudioCommand {
  const StartSnapshot(super.id, this.path);
  final String path;
}

class SetSnapshotParameter extends AudioCommand {
  const SetSnapshotParameter(super.id, this.name, this.value);
  final String name;
  final double value;
}

class StopSnapshot extends AudioCommand {
  const StopSnapshot(super.id);
}

/// Where the bridge sends audio commands: lockstep (capture) or real time.
abstract interface class AudioSink {
  /// Applies [c] at runtime time [at] (seconds), or as soon as possible.
  void command(AudioCommand c, {double? at});
}

/// A voice file → its decoded samples (the host decodes).
typedef VoiceLoader = PcmSource? Function(String file);

/// The audio of one session: an [EventPlayer] into a [MixerGraph], driven by
/// [AudioCommand]s applied at exact frames. Rendering is deterministic.
class AudioEngine {
  AudioEngine(
    List<EventBank> banks,
    this.mixer,
    SampleLoader samples, {
    this.voices,
    int seed = 0,
    void Function(String)? log,
  }) : player = EventPlayer(banks, samples, seed: seed, log: log);

  final EventPlayer player;
  final MixerGraph mixer;
  final VoiceLoader? voices;

  /// Frames rendered so far (the render head).
  int position = 0;

  final _events = <int, EventInstance>{};
  final _snapshots = <int, SnapshotInstance>{};
  final _queue = <(int, int, AudioCommand)>[];
  int _seq = 0;
  final _problems = <String>{};

  Set<String> get problems => {
    ..._problems,
    ...player.problems,
    ...mixer.problems,
  };

  EventInstance? instance(int id) => _events[id];

  /// Applies [c] when the render head reaches frame [at] (now, if it has).
  void schedule(AudioCommand c, {required int at}) {
    _queue.add((at, _seq++, c));
    _queue.sort((a, b) {
      final k = a.$1.compareTo(b.$1);
      return k != 0 ? k : a.$2.compareTo(b.$2);
    });
  }

  void apply(AudioCommand c) {
    switch (c) {
      case StartEvent(:final id, :final path, :final seek, :final voice):
        PcmSource? prog;
        if (voice != null) {
          prog = voices?.call(voice);
          if (prog == null) _problem('no voice $voice');
        }
        final i = player.start(path, seek: seek, programmer: prog);
        if (i != null) _events[id] = i;
      case SetParameter(:final id, :final name, :final value):
        _event(id)?.setParameter(name, value);
      case SetVolume(:final id, :final volume):
        _event(id)?.volume = volume;
      case StopEvent(:final id, :final fade):
        _event(id)?.stop(fade: fade);
      case StartSnapshot(:final id, :final path):
        final s = mixer.startSnapshot(path);
        if (s != null) _snapshots[id] = s;
      case SetSnapshotParameter(:final id, :final name, :final value):
        _snapshot(id)?.setParameter(name, value);
      case StopSnapshot(:final id):
        _snapshot(id)?.stop();
        _snapshots.remove(id);
    }
  }

  EventInstance? _event(int id) {
    final i = _events[id];
    if (i == null) _problem('no event instance $id');
    return i;
  }

  SnapshotInstance? _snapshot(int id) {
    final s = _snapshots[id];
    if (s == null) _problem('no snapshot instance $id');
    return s;
  }

  void _problem(String m) => _problems.add(m);

  /// [frames] of the master (stereo), applying scheduled commands at their
  /// frames.
  Float32List render(int frames) {
    final out = Float32List(frames * 2);
    var done = 0;
    while (done < frames) {
      while (_queue.isNotEmpty && _queue.first.$1 <= position) {
        apply(_queue.removeAt(0).$3);
      }
      var n = frames - done;
      if (_queue.isNotEmpty) {
        final next = _queue.first.$1 - position;
        if (next < n) n = next;
      }
      final block = mixer.render(player.render(n), n);
      out.setRange(done * 2, (done + n) * 2, block);
      done += n;
      position += n;
      _events.removeWhere((_, i) => i.isDone);
    }
    return out;
  }
}
