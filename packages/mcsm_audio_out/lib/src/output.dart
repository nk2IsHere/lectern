import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_soloud/flutter_soloud.dart';
import 'package:mcsm_audio/mcsm_audio.dart';

import 'render_isolate.dart';

/// Real-time output: a [RenderIsolate] kept [lead] seconds ahead of a
/// flutter_soloud buffer stream (f32 48 kHz stereo; P0 spike: ~7 ms start,
/// recovers from stalls). The clock is the audible time.
class AudioOutput implements AudioSink {
  AudioOutput._(this._so, this._src, this._renderer, this.lead, this.block);

  static Future<AudioOutput> start(
    String slice, {
    double lead = 0.08,
    int block = 960,
    void Function(String)? log,
  }) async {
    final so = SoLoud.instance;
    if (!so.isInitialized) {
      await so.init(sampleRate: 48000, bufferSize: 1024, channels: Channels.stereo);
    }
    final src = so.setBufferStream(
      maxBufferSizeDuration: const Duration(minutes: 10),
      bufferingType: BufferingType.released,
      bufferingTimeNeeds: 0.05,
      sampleRate: 48000,
      channels: Channels.stereo,
      format: BufferType.f32le,
      onBuffering: (buffering, handle, time) {
        if (buffering) log?.call('audio underrun at ${time.toStringAsFixed(3)} s');
      },
    );
    final r = await RenderIsolate.spawn(slice);
    if (log != null) r.problems.listen(log);
    final out = AudioOutput._(so, src, r, lead, block);
    r.blocks.listen(out._push);
    out._fill();
    out._handle = so.play(src);
    out._timer = Timer.periodic(const Duration(milliseconds: 5), (_) => out._fill());
    return out;
  }

  final SoLoud _so;
  final AudioSource _src;
  final RenderIsolate _renderer;
  final double lead;
  final int block;
  SoundHandle? _handle;
  Timer? _timer;
  int _requested = 0;

  /// The device's output buffer (1024 frames) after consumption.
  static const latency = 1024 / 48000;

  late final clock = AudioClock(consumed: consumed, latency: latency);

  double consumed() => _so.getStreamTimeConsumed(_src).inMicroseconds / 1e6;

  /// Applies [c] at runtime time [at] (seconds; at the render head when null
  /// or already rendered).
  @override
  void command(AudioCommand c, {double? at}) =>
      _renderer.command(c, at: at == null ? null : (at * 48000).round());

  void _fill() {
    while (_requested / 48000 - consumed() < lead) {
      _renderer.render(block);
      _requested += block;
    }
  }

  void _push(Float32List b) => _so.addAudioDataStream(_src, b.buffer.asUint8List(b.offsetInBytes, b.lengthInBytes));

  Future<void> dispose() async {
    _timer?.cancel();
    if (_handle case final h?) await _so.stop(h);
    _renderer.dispose();
  }
}
