import 'dart:math' as math;
import 'dart:typed_data';

import 'package:prismarine_audio/prismarine_audio.dart';

import '../events/instance.dart';
import '../events/model.dart';
import '../events/player.dart';
import '../mixer/graph.dart';
import '../mixer/snapshot.dart';

/// What the runtime asks of the audio (sendable to a render isolate).
sealed class AudioCommand {
  const AudioCommand(this.id);

  /// The instance (event or snapshot) the command addresses.
  final int id;
}

/// Starts event [path] [seek] seconds in; [voice] names the programmer sound
/// (a voice file the engine's voice loader resolves). With [resync] (Telltale's
/// tolerance, 0.5 s), [seek] is the desired position and is only used when it
/// is past the tolerance and 0.1 s and the event is longer than the
/// tolerance; a position past the event's end doesn't play (see
/// formats/telltale/sound-runtime.md, "The start position").
/// A voice's length is its sound's (EventDialogChannel).
class StartEvent extends AudioCommand {
  const StartEvent(
    super.id,
    this.path, {
    this.seek = 0,
    this.voice,
    this.resync,
  });
  final String path;
  final double seek;
  final String? voice;
  final double? resync;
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

/// Telltale's `StopChannel` (see formats/telltale/sound-runtime.md, "Chore end
/// or kill"): a one-shot with less than 0.5 s left rings out; else `Stop
/// Trigger` = 1 when the event has it (no stop); else stop with fade-out.
/// [immediate] stops it at once instead, never through `Stop Trigger`, as
/// Minecraft2.exe does (formats/s2/sound-frame.md "Stops and start
/// positions").
class StopChannel extends AudioCommand {
  const StopChannel(super.id, {this.immediate = false});
  final bool immediate;
}

/// FMOD's `EventInstance::setPaused`: a paused event is silent and doesn't
/// advance; resuming continues in place (the bridge pauses a chore's
/// channels while its scene time scale is below 0.01).
class SetPaused extends AudioCommand {
  const SetPaused(super.id, this.paused);
  final bool paused;
}

class StopEvent extends AudioCommand {
  const StopEvent(super.id, {this.fade = true});
  final bool fade;
}

/// FMOD Studio's 3D attributes, as the event's position relative to the
/// listener: [azimuth] degrees (0 ahead, +90 right) and [distance], and
/// the event cone angle [cone] (degrees between the event's forward and
/// the listener; the bridge computes them from Telltale's positions).
class SetSpatial extends AudioCommand {
  const SetSpatial(super.id, this.azimuth, this.distance, [this.cone = 0]);
  final double azimuth, distance, cone;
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

/// What renders a session's audio: the Dart [AudioEngine] or the native
/// mixer (mcsm_audio_out `NativeAudioEngine`), which render the same bits.
abstract interface class AudioRenderer {
  /// Frames rendered so far (the render head). Setting it moves the head
  /// without rendering (a capture's fast-forward: audio.wav starts where
  /// it stops); commands scheduled at or before it apply at the next frame.
  int get position;
  set position(int frames);

  /// Applies [c] when the render head reaches frame [at] (now, if it has).
  void schedule(AudioCommand c, {required int at});

  /// Applies [c] before the next frame.
  void apply(AudioCommand c);

  /// [frames] of the master (stereo), applying scheduled commands at their
  /// frames.
  Float32List render(int frames);

  Set<String> get problems;
}

/// The audio of one session: an [EventPlayer] into a [MixerGraph], driven by
/// [AudioCommand]s applied at exact frames. Rendering is deterministic.
class AudioEngine implements AudioRenderer {
  AudioEngine(
    List<EventBank> banks,
    this.mixer,
    SampleLoader samples, {
    this.voices,
    int seed = 0,
    void Function(String)? log,
  }) : player = EventPlayer(banks, samples, seed: seed, log: log) {
    player.startSnapshot = mixer.startSnapshotDef;
  }

  final EventPlayer player;
  final MixerGraph mixer;
  final VoiceLoader? voices;

  /// Frames rendered so far (the render head).
  @override
  int position = 0;

  final _events = <int, EventInstance>{};
  final _snapshots = <int, SnapshotInstance>{};
  final _queue = <(int, int, AudioCommand)>[];
  int _seq = 0;
  final _problems = <String>{};

  @override
  Set<String> get problems => {
    ..._problems,
    ...player.problems,
    ...mixer.problems,
  };

  EventInstance? instance(int id) => _events[id];

  @override
  void schedule(AudioCommand c, {required int at}) {
    _queue.add((at, _seq++, c));
    _queue.sort((a, b) {
      final k = a.$1.compareTo(b.$1);
      return k != 0 ? k : a.$2.compareTo(b.$2);
    });
  }

  @override
  void apply(AudioCommand c) {
    switch (c) {
      case StartEvent(:final id, :final path, :final voice, :final resync):
        PcmSource? prog;
        if (voice != null) {
          prog = voices?.call(voice);
          if (prog == null) _problem('no voice $voice');
        }
        var seek = c.seek;
        if (resync != null) {
          // The channel's length: an EventChannel's is its event's
          // timeline; an EventDialogChannel's (a voice) is its sound's,
          // Sound::getLength in whole ms × 0.001. `Character 2D`'s timeline
          // is 0 long.
          final double len;
          if (prog != null) {
            len = (prog.frames * 1000 ~/ prog.sampleRate) / 1000;
          } else {
            len = (player.event(path)?.timeline.length ?? 0) / timelineRate;
          }
          // A desired position past the tolerance that is also past the
          // channel's end doesn't play (see formats/telltale/sound-runtime.md,
          // "The start position") (a block entered after its sound is over,
          // e.g. a master cut's next clip starting inside a line); else it is
          // the offset when the channel is longer than the tolerance and it is
          // past 0.1 s.
          final past = seek > 0 && seek > resync ? seek : -1.0;
          if (len > 0 && past > len) return;
          seek = resync >= len || 0.1 >= seek ? 0 : math.max(past, 0);
        }
        // An offset seeks the event's timeline (setTimelinePosition). A
        // voice's programmer instrument sits on a parameter sheet, so it
        // still plays from its start [ORACLE fmod].
        final i = player.start(path, seek: seek, programmer: prog);
        if (i != null) {
          _events[id] = i;
        } else if (player.has(path)) {
          // Refused by its polyphony: it plays nothing, quietly.
          _ended.add(id);
        }
      case SetParameter(:final id, :final name, :final value):
        _event(id)?.setParameter(name, value);
      case SetVolume(:final id, :final volume):
        final i = _event(id);
        if (i == null) return;
        // A zero volume (|v| ≤ 1e-6) for a one-shot with less than the
        // tolerance left is dropped, so a line whose contribution ends under
        // 0.5 s before its sound does rings out (see
        // formats/telltale/sound-runtime.md, "A zero volume near the end is
        // dropped"). A volume sent before the instance has played is the one it
        // starts with, so a channel that starts muted (a
        // Dialog_TransitionToTime clone) never sounds (see "A channel starts
        // with its volume").
        if (volume.abs() <= 1e-6 &&
            i.def.isOneshot &&
            i.hasPlayed &&
            _left(i) < 0.5) {
          return;
        }
        i.volume = volume;
      case StopChannel(:final id, :final immediate):
        final i = _events[id];
        if (i == null || i.isDone) return;
        if (i.def.isOneshot && _left(i) < 0.5) return;
        if (immediate) {
          i.stop(fade: false);
        } else if (!i.setParameter('Stop Trigger', 1)) {
          i.stop();
        }
      case SetSpatial(:final id, :final azimuth, :final distance, :final cone):
        _event(id)?.setSpatial(azimuth, distance, cone);
      case SetPaused(:final id, :final paused):
        _event(id)?.paused = paused;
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

  /// A channel's length minus its position as FMOD reports it (for StopChannel
  /// and the volume message): a voice's are its sound's. FMOD's position trails
  /// the game's start by about one 1024-frame mix block, so that much more is
  /// left (see formats/telltale/sound-runtime.md, "A zero volume near the end
  /// is dropped").
  double _left(EventInstance i) =>
      (i.programmerLeft ?? (i.def.timeline.length - i.cursor) / timelineRate) +
      fmodStartLag;

  /// The FMOD position lag [_left] adds (one mix block at 48 kHz).
  static const fmodStartLag = 1024 / 48000;

  /// Instances that ran out: later commands to them are dropped quietly.
  final _ended = <int>{};

  EventInstance? _event(int id) {
    final i = _events[id];
    if (i == null && !_ended.contains(id)) _problem('no event instance $id');
    return i;
  }

  SnapshotInstance? _snapshot(int id) {
    final s = _snapshots[id];
    if (s == null) _problem('no snapshot instance $id');
    return s;
  }

  void _problem(String m) => _problems.add(m);

  @override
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
      final block = mixer.render(
        player.render(n),
        n,
        inputs51: player.outputs51,
      );
      out.setRange(done * 2, (done + n) * 2, block);
      done += n;
      position += n;
      _events.removeWhere((id, i) {
        if (!i.isDone) return false;
        _ended.add(id);
        return true;
      });
    }
    return out;
  }
}
