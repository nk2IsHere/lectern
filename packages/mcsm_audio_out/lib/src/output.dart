import 'dart:async';
import 'dart:isolate';

import 'package:flutter_soloud/flutter_soloud.dart';
import 'package:mcsm_audio/mcsm_audio.dart';

import 'render_isolate.dart';

/// Real-time output: a [RenderIsolate] kept [lead] seconds ahead of a
/// flutter_soloud buffer stream (f32 48 kHz stereo; P0 spike: ~7 ms start,
/// recovers from stalls).
///
/// The game doesn't follow the audio: GameApp.exe steps its frames on the
/// wall clock (0x5ab110) and FMOD plays on its own thread
/// (REPORT-engine). A command is heard [ring] frames after the audio
/// position it was issued at: the exe never sets FMOD's DSP buffer, so
/// 1.06's default ring of 4 × 1024 frames at 48 kHz sits between a command
/// and the ear (O). The render-ahead stays inside that ring, so commands land
/// sample-exact.
class AudioOutput implements AudioSink {
  AudioOutput._(this._so, this._src, this._renderer, this.lead, this.block);

  /// FMOD 1.06's default DSP buffer: 1024 frames × 4 (O, the game's fmod.dll).
  static const ring = 4096;

  /// The render-ahead: lead + a block + the device buffer = the ring.
  static const defaultBlock = 960;
  static const defaultLead = (ring - 1024 - defaultBlock) / 48000;

  /// The frame a command issued at audio position [at] (seconds) applies at.
  static int commandFrame(double at) => (at * 48000).round() + ring;

  static Future<AudioOutput> start(
    String slice, {
    double lead = defaultLead,
    int block = defaultBlock,
    void Function(String)? log,
    String? trace,
    bool cached = false,
    bool muted = false,
  }) async {
    final so = SoLoud.instance;
    if (!so.isInitialized) {
      await so.init(
        sampleRate: 48000,
        bufferSize: 1024,
        channels: Channels.stereo,
      );
    }
    final src = so.setBufferStream(
      maxBufferSizeDuration: const Duration(minutes: 10),
      bufferingType: BufferingType.released,
      bufferingTimeNeeds: 0.05,
      sampleRate: 48000,
      channels: Channels.stereo,
      format: BufferType.f32le,
      onBuffering: (buffering, handle, time) {
        if (buffering) {
          log?.call('audio underrun at ${time.toStringAsFixed(3)} s');
        }
      },
    );
    // The render isolate keeps the stream [lead] ahead by itself (3f: a
    // UI-isolate hitch longer than the lead no longer underruns it).
    final r = await RenderIsolate.spawn(
      slice,
      stream: src.soundHash,
      lead: lead,
      block: block,
      trace: trace,
      cached: cached,
    );
    if (log != null) r.problems.listen(log);
    // Muted: everything renders and paces as usual, at volume 0.
    if (muted) so.setGlobalVolume(0);
    final out = AudioOutput._(so, src, r, lead, block);
    out._handle = so.play(src);
    return out;
  }

  final SoLoud _so;
  final AudioSource _src;
  final RenderIsolate _renderer;
  final double lead;
  final int block;
  SoundHandle? _handle;

  /// The device's output buffer (1024 frames) after consumption.
  static const latency = 1024 / 48000;

  late final clock = AudioClock(consumed: consumed, latency: latency);

  double consumed() => _so.getStreamTimeConsumed(_src).inMicroseconds / 1e6;

  /// Applies [c] [ring] frames after the audio position now: the runtime
  /// time [at] only orders commands (FMOD queues them for its next update).
  @override
  void command(AudioCommand c, {double? at}) =>
      _renderer.command(c, at: commandFrame(consumed()));

  /// A sink for another isolate (the sim's audio bridge, perf plan C2):
  /// commands go straight to the render isolate, timed as [command] times
  /// them.
  RemoteAudioSink get remote =>
      RemoteAudioSink(_renderer.commandPort, _src.soundHash.hash);

  /// A scene change (the sim's audio preload, [RenderIsolate.sceneChanged]).
  void sceneChanged() => _renderer.sceneChanged();

  /// Pauses or resumes the stream (the debug pause; the fill loop idles
  /// while nothing is consumed).
  void setPaused(bool paused) {
    if (_handle case final h?) _so.setPause(h, paused);
  }

  /// Stops the isolate's fill loop first, so nothing is pushed after the
  /// stream stops.
  Future<void> dispose() async {
    await _renderer.dispose();
    if (_handle case final h?) await _so.stop(h);
  }
}

/// [AudioOutput]'s commands from another isolate (perf plan C2): the audio
/// position is read through flutter_soloud's isolate bindings (its engine is
/// process-wide), each command goes to the render isolate's [port] at the
/// frame [AudioOutput.command] picks, plus [delay].
class RemoteAudioSink implements AudioSink {
  RemoteAudioSink(this.port, this.stream, {double Function()? consumed})
    : _consumed = consumed;

  /// The render isolate's command port and the output stream's sound hash.
  final SendPort port;
  final int stream;
  final double Function()? _consumed;

  /// Seconds between the frame the sim is on and its presentation (the
  /// pipelined sim runs a frame ahead): commands land that much later, so
  /// they're heard against the picture as in one isolate.
  double delay = 0;

  /// The stream's consumed time, as [AudioOutput.consumed] reads it (whole
  /// microseconds).
  double consumed() {
    if (_consumed case final f?) return f();
    // flutter_soloud 5.2.0 (pinned) marks SoLoudIsolate experimental.
    // ignore: experimental_member_use
    final v = SoLoudIsolate.instance.bindings
        .getStreamTimeConsumed(SoundHash(stream))
        .value;
    return (v * Duration.microsecondsPerSecond).round() / 1e6;
  }

  int _last = 0;

  /// A scene change (the sim's audio preload, [RenderIsolate.sceneChanged]).
  void sceneChanged() => port.send(('scene',));

  /// Commands keep their order: a frame's shorter [delay] never schedules a
  /// command before one already sent (the output's position only grows).
  @override
  void command(AudioCommand c, {double? at}) {
    final f = AudioOutput.commandFrame(consumed() + delay);
    if (f > _last) _last = f;
    port.send(('cmd', c, _last));
  }
}
