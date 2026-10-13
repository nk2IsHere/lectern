import 'dart:async';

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
    );
    if (log != null) r.problems.listen(log);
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
