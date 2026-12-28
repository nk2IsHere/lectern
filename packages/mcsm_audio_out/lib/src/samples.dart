import 'package:mcsm_audio/mcsm_audio.dart';
import 'package:prismarine_audio_out/prismarine_audio_out.dart';

import 'packed_audio.dart';

/// A slice's decoded audio, cached: bank waveforms (`<bank dir>/<file>`) and
/// voice lines (`<[sliceVoiceDir]>/<file>`). A file that won't decode is
/// null (the player names it as a problem). [extraBanks] are the bank
/// folders of other overlays that the waveforms come from as well.
class SliceSamples {
  SliceSamples(this.slice, {Iterable<String> extraBanks = const []}) {
    mapSliceAudio(slice);
    mapBankAudio(SliceAudio.borrowedBanks(slice).keys);
    mapBankAudio(extraBanks);
  }
  final String slice;
  late final String _voiceDir = sliceVoiceDir(slice);
  final _cache = <String, PcmSource?>{};

  PcmSource? waveform(WaveformDef w) {
    final path = w.path;
    if (path == null) return null;
    final f = fmodWaveformFile(w);
    // FMOD streams it: decoded incrementally off the render thread.
    if (w.streamed && streaming && f.toLowerCase().endsWith('.ogg')) {
      return _cache.putIfAbsent('$path#stream', () {
        try {
          final sw = Stopwatch()..start();
          final src = streams[path] = StreamingPcmSource.open(
            path,
            channels: w.channels,
            sampleRate: w.rate,
            frames: w.frames,
          );
          _timed('stream open', path, sw);
          trace?.call({
            'k': 'stream',
            'file': f,
            'ms': sw.elapsedMicroseconds / 1000,
          });
          return src;
        } on FormatException {
          return null;
        }
      });
    }
    // From the decoded-audio cache: preloaded ahead by the sim, else
    // decoded now on its threads; the instrument starts once its data is
    // there (FMOD 1.06's late start for data not loaded).
    if (streaming && cached) {
      return _cache.putIfAbsent(path, () {
        final sw = Stopwatch()..start();
        if (!soundExists(path)) return null;
        final src = CachedPcmSource.acquire(
          path,
          channels: w.channels,
          sampleRate: w.rate,
          frames: w.frames,
        );
        if (trace case final t?) {
          t({
            'k': 'wave',
            'file': f,
            'ms': sw.elapsedMicroseconds / 1000,
            'hit': src.wasPreloaded,
          });
          if (!src.wasPreloaded) {
            src.onReady = (wait) =>
                t({'k': 'ready', 'file': f, 'wait': wait, 'copy': 0});
          }
        }
        return src;
      });
    }
    // In real time the decode runs on the worker thread; the instrument
    // starts once its data is there.
    if (streaming) {
      return _cache.putIfAbsent(path, () {
        final sw = Stopwatch()..start();
        if (!soundExists(path)) return null;
        final src = AsyncPcmSource.start(
          path,
          channels: w.channels,
          sampleRate: w.rate,
          frames: w.frames,
        );
        if (trace case final t?) {
          t({'k': 'wave', 'file': f, 'ms': sw.elapsedMicroseconds / 1000});
          src.onReady = (wait, copy) => t({
            'k': 'ready',
            'file': f,
            'wait': wait,
            'copy': copy,
            'mb': w.frames * w.channels * 4 / 1e6,
          });
        }
        return src;
      });
    }
    return _load(path);
  }

  /// Stream streamed waveforms (real time); capture decodes them whole so
  /// its output stays exact.
  bool streaming = false;

  /// The streamed sources opened, by path.
  final streams = <String, StreamingPcmSource>{};

  /// Frames streams read as silence since the last call (the feeder fell
  /// behind).
  int takeMissing() {
    var m = 0;
    for (final s in streams.values) {
      m += s.takeMissing();
    }
    return m;
  }

  PcmSource? voice(String file) {
    final path = '$_voiceDir/$file';
    if (!(streaming && cached)) return _load(path);
    // A voice line never starts half-loaded (the exe's programmer sound
    // waits on NOTREADY; see formats/telltale/sound-runtime.md, "Voice"):
    // preloaded it is there; else it decodes
    // now, as the uncached path does.
    return _cache.putIfAbsent(path, () {
      final sw = Stopwatch()..start();
      if (!soundExists(path)) return null;
      final src = CachedPcmSource.acquire(path);
      final hit = src.wasPreloaded;
      if (!src.wait()) return null;
      _timed('voice', path, sw);
      trace?.call({
        'k': 'voice',
        'file': file,
        'ms': sw.elapsedMicroseconds / 1000,
        'hit': hit,
      });
      return src;
    });
  }

  /// Bank waveforms and voice lines come from the decoded-audio cache
  /// ([PcmCache], real time only): native memory, preloaded by the sim.
  bool cached = false;

  /// A scene change: forgets the cached sources (playing ones stay with
  /// their instances; the native cache keeps what is still wanted).
  void forgetCached() => _cache.removeWhere((_, s) => s is CachedPcmSource);

  /// The render isolate's audio trace (`--profile`): each load, as a map.
  void Function(Map<String, Object?>)? trace;

  /// Loads slower than 5 ms on the render thread (path, ms), for the
  /// render isolate to report.
  final slowLoads = <(String, String, double)>[];

  void _timed(String what, String path, Stopwatch sw) {
    final ms = sw.elapsedMicroseconds / 1000;
    if (ms > 5) slowLoads.add((what, path.split('/').last, ms));
  }

  PcmSource? _load(String path) => _cache.putIfAbsent(path, () {
    try {
      final sw = Stopwatch()..start();
      final src = decodeAudioFile(path);
      _timed('decode', path, sw);
      trace?.call({
        'k': 'decode',
        'file': path.split('/').last,
        'ms': sw.elapsedMicroseconds / 1000,
        'mb': src.samples.lengthInBytes / 1e6,
      });
      return src;
    } on FormatException {
      return null;
    }
  });
}
