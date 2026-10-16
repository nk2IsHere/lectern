import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter_soloud/flutter_soloud.dart';
import 'package:mcsm_audio/mcsm_audio.dart';

import 'decode/cache.dart';
import 'mixer/native_engine.dart';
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
///
/// With the native mixer ([start]'s `native`, spec 2026-10-16-native-mixer-
/// design.md) the mix renders in the output device's own callback, outside
/// the Dart heap: no isolate stall can starve it, and commands still land
/// [ring] frames after the audio position they were issued at.
class AudioOutput implements AudioSink {
  AudioOutput._(this._so, this._src, this._renderer, this.lead, this.block)
    : _native = null;

  AudioOutput._native(NativeAudioEngine e, this._log, String? trace)
    : _so = null,
      _src = null,
      _renderer = null,
      _native = e,
      lead = 0,
      block = 0 {
    _trace = trace == null
        ? null
        : (File(trace)..parent.createSync(recursive: true)).openSync(mode: FileMode.write);
    _poll = Timer.periodic(const Duration(milliseconds: 50), (_) => _pollNative());
  }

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
    bool native = false,
  }) async {
    if (native) {
      final (blob, problems) = await _nativeModel(slice);
      final e = NativeAudioEngine.fromBlob(
        blob.materialize().asUint8List(),
        slice: slice,
        realtime: true,
        problems: problems,
      );
      e.muted = muted;
      final err = e.startDevice();
      if (err == 0) {
        problems.forEach(log ?? (_) {});
        return AudioOutput._native(e, log, trace);
      }
      log?.call('native mixer: no output device (error $err); the Dart mixer plays');
      e.dispose();
    }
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

  /// The model, parsed and written off this isolate (a function of its own:
  /// the closure sent must not capture [start]'s context).
  static Future<(TransferableTypedData, Set<String>)> _nativeModel(String slice) =>
      Isolate.run(() {
        final audio = SliceAudio.load(slice);
        return (
          TransferableTypedData.fromList([nativeModelBlob(audio)]),
          audio.mixer().problems,
        );
      });

  final SoLoud? _so;
  final AudioSource? _src;
  final RenderIsolate? _renderer;
  final NativeAudioEngine? _native;
  final double lead;
  final int block;
  SoundHandle? _handle;

  // The native mixer's problems and timing records (polled).
  void Function(String)? _log;
  Timer? _poll;
  RandomAccessFile? _trace;
  final _traceBuf = StringBuffer();
  int _polls = 0;
  final _epoch = DateTime.now().microsecondsSinceEpoch;

  /// Native callbacks so far, and those that took longer than the audio
  /// they rendered (each would be heard as a dropout).
  int callbacks = 0, lateCallbacks = 0;

  void _pollNative() {
    final e = _native!;
    final log = _log;
    for (final p in e.takeProblems()) {
      log?.call(p);
    }
    final lost = e.takeMissing();
    if (lost > 0) log?.call('audio stream underrun: $lost frames not decoded in time');
    for (final (wall, frames, us, gap) in e.takeStats()) {
      callbacks++;
      final late = us > frames * 1e6 / 48000;
      if (late) {
        lateCallbacks++;
        log?.call('audio render: a $frames-frame callback took ${(us / 1000).toStringAsFixed(1)} ms');
      }
      if (_trace != null) {
        _traceBuf.writeln(
          jsonEncode({
            'w': _epoch + wall,
            'c': (e.consumedFrames / 48000 * 1000).round() / 1000,
            'k': 'cb',
            'f': frames,
            'ms': (us / 10).round() / 100,
            'gap': (gap / 10).round() / 100,
          }),
        );
      }
    }
    if (_trace != null && ++_polls % 20 == 0) {
      final (live, overflow) = e.arena;
      _traceBuf.writeln(
        jsonEncode({
          'w': DateTime.now().microsecondsSinceEpoch,
          'k': 'cache',
          ...PcmCache.stats().toJson(),
          'arena': live,
          'overflow': overflow,
          'late': lateCallbacks,
          'callbacks': callbacks,
        }),
      );
    }
    if (_traceBuf.isNotEmpty) {
      _trace?.writeStringSync(_traceBuf.toString());
      _traceBuf.clear();
    }
  }

  /// The device's output buffer (1024 frames) after consumption.
  static const latency = 1024 / 48000;

  late final clock = AudioClock(consumed: consumed, latency: latency);

  double consumed() => switch (_native) {
    final e? => e.consumedFrames / 48000,
    null => _so!.getStreamTimeConsumed(_src!).inMicroseconds / 1e6,
  };

  /// Applies [c] [ring] frames after the audio position now: the runtime
  /// time [at] only orders commands (FMOD queues them for its next update).
  @override
  void command(AudioCommand c, {double? at}) => switch (_native) {
    final e? => e.port.post(c, commandFrame(consumed())),
    null => _renderer!.command(c, at: commandFrame(consumed())),
  };

  /// A sink for another isolate (the sim's audio bridge, perf plan C2):
  /// commands go straight to the render isolate, timed as [command] times
  /// them.
  RemoteAudioSink get remote => switch (_native) {
    final e? => RemoteAudioSink.native(e.port),
    null => RemoteAudioSink(_renderer!.commandPort, _src!.soundHash.hash),
  };

  /// A scene change (the sim's audio preload, [RenderIsolate.sceneChanged]).
  void sceneChanged() => switch (_native) {
    final e? => e.port.sceneChanged(),
    null => _renderer!.sceneChanged(),
  };

  /// Pauses or resumes the stream (the debug pause; the fill loop idles
  /// while nothing is consumed).
  void setPaused(bool paused) {
    if (_native case final e?) e.paused = paused;
    if (_handle case final h?) _so!.setPause(h, paused);
  }

  /// Stops the isolate's fill loop first, so nothing is pushed after the
  /// stream stops.
  Future<void> dispose() async {
    if (_native case final e?) {
      _poll?.cancel();
      _pollNative();
      _trace?.closeSync();
      _trace = null;
      e.dispose();
      return;
    }
    await _renderer!.dispose();
    if (_handle case final h?) await _so!.stop(h);
  }
}

/// [AudioOutput]'s commands from another isolate (perf plan C2): the audio
/// position is read through flutter_soloud's isolate bindings (its engine is
/// process-wide), each command goes to the render isolate's [port] at the
/// frame [AudioOutput.command] picks, plus [delay].
class RemoteAudioSink implements AudioSink {
  RemoteAudioSink(SendPort this.port, this.stream, {double Function()? consumed})
    : _consumed = consumed,
      native = null;

  /// Into the native mixer's command ring (its audio position read from it).
  RemoteAudioSink.native(NativeMixerPort this.native)
    : port = null,
      stream = 0,
      _consumed = null;

  /// The render isolate's command port and the output stream's sound hash.
  final SendPort? port;
  final int stream;
  final double Function()? _consumed;
  final NativeMixerPort? native;

  /// Seconds between the frame the sim is on and its presentation (the
  /// pipelined sim runs a frame ahead): commands land that much later, so
  /// they're heard against the picture as in one isolate.
  double delay = 0;

  /// The stream's consumed time, as [AudioOutput.consumed] reads it (whole
  /// microseconds).
  double consumed() {
    if (_consumed case final f?) return f();
    if (native case final n?) return n.consumedFrames / 48000;
    // flutter_soloud 5.2.0 (pinned) marks SoLoudIsolate experimental.
    // ignore: experimental_member_use
    final v = SoLoudIsolate.instance.bindings
        .getStreamTimeConsumed(SoundHash(stream))
        .value;
    return (v * Duration.microsecondsPerSecond).round() / 1e6;
  }

  int _last = 0;

  /// A scene change (the sim's audio preload, [RenderIsolate.sceneChanged]).
  void sceneChanged() =>
      native == null ? port!.send(('scene',)) : native!.sceneChanged();

  /// Commands keep their order: a frame's shorter [delay] never schedules a
  /// command before one already sent (the output's position only grows).
  @override
  void command(AudioCommand c, {double? at}) {
    final f = AudioOutput.commandFrame(consumed() + delay);
    if (f > _last) _last = f;
    if (native case final n?) {
      n.post(c, _last);
    } else {
      port!.send(('cmd', c, _last));
    }
  }
}
