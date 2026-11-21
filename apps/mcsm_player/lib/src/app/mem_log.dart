import 'dart:io';

import 'package:mcsm_audio_out/mcsm_audio_out.dart' show PcmCache;

/// `MCSM_MEM_LOG=<seconds>`: each isolate's memory census line that often
/// (what its caches hold by count), with the wall clock in ms so the
/// isolates' lines line up (diagnostics).
final class MemLog {
  MemLog(this.who);

  final String who;
  static final _period = int.tryParse(
    Platform.environment['MCSM_MEM_LOG'] ?? '',
  );
  final _clock = Stopwatch()..start();
  int _next = 0;

  /// Whether a line is due now.
  bool get due {
    final p = _period;
    if (p == null) return false;
    final ms = _clock.elapsedMilliseconds;
    if (ms < _next) return false;
    _next = ms + p * 1000;
    return true;
  }

  /// The process's resident set and the decoded-audio cache (native).
  // alloc-cold: a diagnostics line now and then.
  static String get process =>
      'rss ${ProcessInfo.currentRss >> 20} MB, pcm '
      '${PcmCache.stats().bytes >> 20} MB';

  /// The census line for [census].
  // alloc-cold: a diagnostics line now and then.
  String line(String census) =>
      'mem $who ${DateTime.now().millisecondsSinceEpoch} $census';
}
