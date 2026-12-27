import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:mcsm_audio/mcsm_audio.dart';
import 'package:mcsm_paths/mcsm_paths.dart' show SliceSeed;
import 'package:prismarine_audio_out/prismarine_audio_out.dart';

import 'packed_audio.dart';
import 'slice_render.dart';

/// Real-time output: a [RenderIsolate] kept [lead] seconds ahead of a
/// [PcmPushStream] (f32 48 kHz stereo into the chosen output device; a
/// stall that drains it plays silence until 50 ms are queued again).
///
/// The game doesn't follow the audio: GameApp.exe steps its frames on the
/// wall clock and FMOD plays on its own thread. A command is heard [ring]
/// frames after the audio position it was issued at: FMOD 1.06's default
/// ring of 4 × 1024 frames at 48 kHz (see formats/telltale/sound-runtime.md,
/// "Latency"). The render-ahead stays inside that ring, so commands land
/// sample-exact. With the native mixer ([start]'s `native`) the mix renders
/// in the output device's own callback, outside the Dart heap: no isolate
/// stall can starve it.
class AudioOutput implements AudioSink {
  AudioOutput._(
    this._push,
    this._renderer,
    this.lead,
    this.block,
    this.owner,
    this._note,
  ) : _native = null;

  AudioOutput._native(
    NativeAudioEngine e,
    this._log,
    String? trace,
    this.owner,
    this._note,
  ) : _push = null,
      _renderer = null,
      _native = e,
      lead = 0,
      block = 0 {
    _trace = trace == null
        ? null
        : (File(
            trace,
          )..parent.createSync(recursive: true)).openSync(mode: FileMode.write);
    _poll = Timer.periodic(
      const Duration(milliseconds: 50),
      (_) => _pollNative(),
    );
  }

  /// FMOD 1.06's default DSP buffer: 1024 frames × 4 (O, the game's fmod.dll).
  static const ring = 4096;

  /// The render-ahead: lead + a block + the device buffer = the ring.
  static const defaultBlock = 960;
  static const defaultLead = (ring - 1024 - defaultBlock) / 48000;

  /// The frame a command issued at audio position [at] (seconds) applies at.
  static int commandFrame(double at) => (at * 48000).round() + ring;

  /// Starts the output over [slice]'s banks and [extraBanks]
  /// ([SliceAudio.load]) for [owner]. [note] gets a line when the output
  /// opens and when it closes, with [owner] and the count of open outputs.
  /// Throws when no output device opens.
  static Future<AudioOutput> start(
    String slice, {
    List<String> extraBanks = const [],
    double lead = defaultLead,
    int block = defaultBlock,
    void Function(String)? log,
    String? trace,
    bool cached = false,
    bool muted = false,
    bool native = false,
    String owner = 'an output',
    void Function(String)? note,
  }) async {
    mapSliceAudio(slice);
    mapBankAudio(SliceAudio.borrowedBanks(slice).keys);
    mapBankAudio(extraBanks);
    if (native) {
      final (blob, problems) = await _nativeModel(slice, extraBanks);
      final e = NativeAudioEngine.fromBlob(
        blob.materialize().asUint8List(),
        soundDir: sliceVoiceDir(slice),
        realtime: true,
        rules: telltaleRules,
        problems: problems,
      );
      e.muted = muted;
      final err = e.startDevice();
      if (err == 0) {
        problems.forEach(log ?? (_) {});
        return AudioOutput._native(e, log, trace, owner, note).._opened();
      }
      // The Dart mixer opens the same device, which then fails again.
      e.dispose();
      throw StateError('the native mixer opened no output device (error $err)');
    }
    // Throws when no device opens (the caller plays on silent).
    final push = PcmPushStream.start();
    // Muted: everything renders and paces as usual, and plays silence.
    push.muted = muted;
    try {
      // The render isolate keeps the stream [lead] ahead by itself (3f: a
      // UI-isolate hitch longer than the lead no longer underruns it).
      final r = await SliceRenderIsolate.spawn(
        slice,
        extraBanks: extraBanks,
        stream: push.address,
        lead: lead,
        block: block,
        trace: trace,
        cached: cached,
      );
      if (log != null) r.problems.listen(log);
      return AudioOutput._(push, r, lead, block, owner, note).._opened();
    } catch (_) {
      push.dispose();
      rethrow;
    }
  }

  /// The device that the last output opened and its format, or null before
  /// the first.
  static String? _openedDevice() {
    final o = AudioDevices.opened();
    if (o == null) return null;
    final fallback = o.missing ? ', the chosen device is missing' : '';
    return '${o.name}, ${o.format}$fallback';
  }

  /// The outputs of this process that are open now. Each holds a stream of
  /// the output device.
  static int get openCount => _openCount;
  static int _openCount = 0;

  /// The user of this output, as the log lines of its open and close give
  /// it, such as `the main menu`.
  final String owner;
  final void Function(String)? _note;
  bool _closed = false;

  void _opened() {
    _openCount++;
    final device = _openedDevice();
    _note?.call(
      'audio output opened for $owner, $_openCount open'
      '${device == null ? '' : ': $device'}',
    );
  }

  /// The model, parsed and written off this isolate (a function of its own:
  /// the closure sent must not capture [start]'s context).
  static Future<(TransferableTypedData, Set<String>)> _nativeModel(
    String slice,
    List<String> extraBanks,
  ) {
    final seed = SliceSeed.of(slice);
    return Isolate.run(() {
      final audio = SliceAudio.load(seed.adopt(), extraBanks: extraBanks);
      return (
        TransferableTypedData.fromList([audio.blob()]),
        audio.mixer().problems,
      );
    });
  }

  final PcmPushStream? _push;
  final RenderIsolate? _renderer;
  final NativeAudioEngine? _native;
  final double lead;
  final int block;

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
    if (lost > 0) {
      log?.call('audio stream underrun: $lost frames not decoded in time');
    }
    for (final (wall, frames, us, gap) in e.takeStats()) {
      callbacks++;
      final late = us > frames * 1e6 / 48000;
      if (late) {
        lateCallbacks++;
        log?.call(
          'audio render: a $frames-frame callback took ${(us / 1000).toStringAsFixed(1)} ms',
        );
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
      _traceBuf.writeln(
        jsonEncode({
          'w': DateTime.now().microsecondsSinceEpoch,
          'k': 'cache',
          ...PcmCache.stats().toJson(),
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
    null => _push!.consumed,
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
    null => RemoteAudioSink(_renderer!.port, _push!.address),
  };

  /// A scene change (the sim's audio preload, [SliceRenderCommands.sceneChanged]).
  void sceneChanged() => switch (_native) {
    final e? => e.port.sceneChanged(),
    null => _renderer!.sceneChanged(),
  };

  /// Pauses or resumes the stream (the debug pause; the fill loop idles
  /// while nothing is consumed).
  void setPaused(bool paused) {
    if (_native case final e?) e.paused = paused;
    _push?.paused = paused;
  }

  /// Stops the isolate's fill loop first, so nothing is pushed after the
  /// stream stops.
  Future<void> dispose() async {
    if (_closed) return;
    _closed = true;
    if (_native case final e?) {
      _poll?.cancel();
      _pollNative();
      _trace?.closeSync();
      _trace = null;
      e.dispose();
    } else {
      await _renderer!.dispose();
      _push!.dispose();
    }
    _openCount--;
    _note?.call('audio output closed for $owner, $_openCount open');
  }
}

/// [AudioOutput]'s commands from another isolate (perf plan C2): the audio
/// position is read from the output's [PcmPushStream] by its address (it
/// is process-wide), each command goes to the render isolate's [port] at the
/// frame [AudioOutput.command] picks, plus [delay].
class RemoteAudioSink implements AudioSink {
  RemoteAudioSink(
    SendPort this.port,
    this.stream, {
    double Function()? consumed,
  }) : _consumed = consumed,
       native = null;

  /// Into the native mixer's command ring (its audio position read from it).
  RemoteAudioSink.native(NativeMixerPort this.native)
    : port = null,
      stream = 0,
      _consumed = null;

  /// The render isolate's command port and the output stream's address
  /// ([PcmPushStream.address]).
  final SendPort? port;
  final int stream;
  final double Function()? _consumed;
  final NativeMixerPort? native;

  /// Seconds between the frame the sim is on and its presentation (the
  /// pipelined sim runs a frame ahead): commands land that much later, so
  /// they're heard against the picture as in one isolate.
  double delay = 0;

  /// The stream's consumed time, as [AudioOutput.consumed] reads it.
  double consumed() {
    if (_consumed case final f?) return f();
    if (native case final n?) return n.consumedFrames / 48000;
    return PcmPushStream.at(stream).consumed;
  }

  int _last = 0;

  /// A scene change (the sim's audio preload, [SliceRenderCommands.sceneChanged]).
  void sceneChanged() =>
      native == null ? port!.send(('scene',)) : native!.sceneChanged();

  /// Commands keep their order: a frame's shorter [delay] never schedules a
  /// command before one already sent (the output's position only grows).
  /// Where slow posts are reported (the sim's warnings); null: silent.
  void Function(String message)? log;

  final _post = Stopwatch();

  /// `MCSM_AUDIO_SESSION_FILE=<file>` (dev): every command with the frame
  /// it was posted for, as a capture's `audio_session.jsonl` (mcsm_audio
  /// tool/session_levels.dart replays it), from a real-time run.
  static final RandomAccessFile? _session =
      switch (Platform.environment['MCSM_AUDIO_SESSION_FILE']) {
        final String p => File(p).openSync(mode: FileMode.write),
        null => null,
      };

  @override
  void command(AudioCommand c, {double? at}) {
    final f = AudioOutput.commandFrame(consumed() + delay);
    if (f > _last) _last = f;
    _session?.writeStringSync(
      '${jsonEncode({'f': _last, 't': ?at, 'c': commandToJson(c)})}\n',
    );
    if (native case final n?) {
      _post
        ..reset()
        ..start();
      n.post(c, _last);
      // A start posts after its voice line is decoded (a programmer sound
      // never starts half-loaded): a decode not done yet blocks this thread,
      // and a post that ends after its frame plays late.
      final ms = _post.elapsedMicroseconds / 1000;
      if (log != null && ms >= 4) {
        final late = (n.consumedFrames + 1024 - _last) / 48;
        final what = c is StartEvent ? (c.sound ?? c.path) : '${c.runtimeType}';
        log!(
          'audio: posting $what took ${ms.toStringAsFixed(1)} ms'
          '${late > 0 ? ', ${late.toStringAsFixed(0)} ms late' : ''}',
        );
      }
    } else {
      port!.send(('cmd', c, _last));
    }
  }
}
